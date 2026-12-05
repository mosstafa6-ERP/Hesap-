import 'dart:convert';

import 'package:governance/governance.dart';

import '../costing/cost_policy.dart';
import '../db/app_transaction.dart';
import '../models/inventory_movement.dart';
import '../models/product.dart';

/// سطر طلب شراء — يُخزّن في حمولة المستند كـ JSON.
class PurchaseLine {
  const PurchaseLine({
    required this.productId,
    required this.qty,
    required this.unitCostMinor,
  });

  final int productId;
  final int qty;
  final int unitCostMinor;

  Map<String, Object?> toJson() => {
        'productId': productId,
        'qty': qty,
        'unitCostMinor': unitCostMinor,
      };

  static PurchaseLine fromJson(Map<String, Object?> json) => PurchaseLine(
        productId: json['productId']! as int,
        qty: json['qty']! as int,
        unitCostMinor: json['unitCostMinor']! as int,
      );
}

/// **خدمة المشتريات** — Maker-Checker كامل:
///
/// 1. الصانع (أمين المخزن/المحاسب) ينشئ الطلب. إن تجاوز المبلغ حد
///    المدير (أو لم يحدد المدير حداً بعد — افتراض تحفظي) يدخل
///    `pendingApproval`، وإلا يبقى `draft`.
/// 2. **لا مسّ للمخزون** في أي من الحالتين.
/// 3. المدير فقط يعتمد عبر [MakerCheckerService.approve]، ثم
///    [postApprovedPurchase] تُرحّل الطلب للمخزون مع تدقيق.
///
/// ملاحظة تفسيرية موثّقة: نص الميثاق يذكر «الكاشير/أمين المخزن» كصانع،
/// لكن مصفوفة الصلاحيات (الأضيق والآمن) لا تمنح الكاشير
/// [Permission.createPurchase] أصلاً — الصانعون فعلياً أمين المخزن
/// والمحاسب. التضييق موثّق هنا صراحة.
class PurchasesService {
  const PurchasesService();

  Future<PendingApproval> createPurchase(
    UserSession session, {
    required String currencyCode,
    required List<PurchaseLine> lines,
    required AppTransactionProvider db,
  }) {
    return db.transaction<PendingApproval>((txn) async {
      RbacGuard.require(
        session,
        Permission.createPurchase,
        operation: 'PurchasesService.createPurchase',
      );

      if (lines.isEmpty) {
        throw ArgumentError('طلب شراء بلا سطور مرفوض.');
      }
      var amount = 0;
      for (final line in lines) {
        IntAudit.requireNonNegative(line.qty, field: 'qty');
        IntAudit.requireNonNegative(line.unitCostMinor, field: 'unitCost');
        amount = IntAudit.add(
          amount,
          IntAudit.multiply(line.qty, line.unitCostMinor,
              op: 'purchaseLineTotal'),
          op: 'purchaseTotal',
        );
      }

      // حد الاعتماد: غير محدد → كل الطلبات تتطلب اعتماداً (تحفّظ).
      final threshold = await txn.approvalThresholdMinor(currencyCode);
      final needsApproval =
          threshold == null || amount >= threshold;

      final doc = PendingApproval(
        id: 'pur-$amount-${DateTime.now().microsecondsSinceEpoch}',
        documentType: 'purchase',
        makerId: session.userId,
        amountMinor: amount,
        currencyCode: currencyCode,
        status:
            needsApproval ? ApprovalStatus.pendingApproval : ApprovalStatus.draft,
        createdAt: DateTime.now().toUtc(),
        payloadJson: jsonEncode(lines.map((l) => l.toJson()).toList()),
      );
      await txn.saveApprovalDoc(doc);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'createPurchase',
        entityType: 'purchase',
        entityId: doc.id.hashCode,
        afterState: 'amount=$amount status=${doc.status.name}',
      );
      return doc;
    });
  }

  /// اعتماد مستند — المدير فقط (يرمي [AccessDeniedException] لغيره).
  Future<PendingApproval> approvePurchase(
    UserSession session, {
    required String docId,
    required AppTransactionProvider db,
  }) {
    return db.transaction<PendingApproval>((txn) async {
      final doc = await txn.approvalDoc(docId);
      if (doc == null) {
        throw StateError('مستند الاعتماد $docId غير موجود.');
      }
      const checker = MakerCheckerService(
        thresholdMinor: 0,
        thresholdCurrency: 'SAR',
      );
      final approved =
          await checker.approve(doc: doc, approver: session, txn: txn);
      await txn.saveApprovalDoc(approved);
      return approved;
    });
  }

  /// رفض مستند — المدير فقط، مع سبب موثّق.
  Future<PendingApproval> rejectPurchase(
    UserSession session, {
    required String docId,
    required String reason,
    required AppTransactionProvider db,
  }) {
    return db.transaction<PendingApproval>((txn) async {
      final doc = await txn.approvalDoc(docId);
      if (doc == null) {
        throw StateError('مستند الاعتماد $docId غير موجود.');
      }
      const checker = MakerCheckerService(
        thresholdMinor: 0,
        thresholdCurrency: 'SAR',
      );
      final rejected = await checker.reject(
        doc: doc,
        approver: session,
        txn: txn,
        reason: reason,
      );
      await txn.saveApprovalDoc(rejected);
      return rejected;
    });
  }

  /// ترحيل طلب شراء **معتمد** للمخزون — قرار T5 الموثق:
  ///
  ///  1. زيادة الكميات وتحديث `costMinor` **فوراً** بالمتوسط المرجح
  ///     المتحرك ([CostPolicy]) — الكمية والتكلفة تُحفظان ذرياً معاً
  ///     في نفس المعاملة، فلا فجوة بين الرصيد وتكلفته.
  ///  2. حركة مخزون إلحاقية `purchaseIn` موثقة بمستند الشراء لكل سطر.
  ///  3. منع الترحيل على صنف محذوف منطقياً (حارس الحذف المنطقي).
  ///
  /// أي محاولة ترحيل غير معتمد تُرفض بـ [StateError] عبر
  /// [MakerCheckerService.assertApproved].
  Future<List<Product>> postApprovedPurchase(
    UserSession session, {
    required String docId,
    required AppTransactionProvider db,
  }) {
    return db.transaction<List<Product>>((txn) async {
      RbacGuard.require(
        session,
        Permission.createPurchase,
        operation: 'PurchasesService.postApprovedPurchase',
      );
      final doc = await txn.approvalDoc(docId);
      if (doc == null) {
        throw StateError('مستند الاعتماد $docId غير موجود.');
      }
      // بوابة الترحيل — الاعتماد شرط قاطع.
      MakerCheckerService.assertApproved(doc);

      final payload = (jsonDecode(doc.payloadJson ?? '[]') as List)
          .cast<Map<String, Object?>>()
          .map(PurchaseLine.fromJson)
          .toList();

      final updated = <Product>[];
      final costNotes = <String>[];
      for (final line in payload) {
        final product = await txn.getProduct(line.productId);
        if (product == null) {
          throw StateError('الصنف #${line.productId} في الطلب غير موجود.');
        }
        // لا ترحيل على صنف محذوف منطقياً — حارس الميثاق.
        SoftDeleteGuard.requireActive<Product>(
          product,
          operation: 'postApprovedPurchase',
        );
        IntAudit.requireNonNegative(line.qty, field: 'qty');
        final newQty = IntAudit.add(
          product.stockQty,
          line.qty,
          op: 'stockReceive',
        );
        // تحديث التكلفة فور الترحيل — المتوسط المرجح المتحرك (قرار T5):
        // الرصيد والتكلفة الجديدة تُحفظان ذرياً في نسخة واحدة.
        final newUnitCost = CostPolicy.nextUnitCost(
          currentQty: product.stockQty,
          currentUnitCost: product.costMinor,
          incomingQty: line.qty,
          incomingUnitCost: line.unitCostMinor,
        );
        final received = product.withStockAndCost(newQty, newUnitCost);
        await txn.saveProduct(received);
        updated.add(received);
        if (line.qty > 0) {
          // حركة مخزون إلحاقية موثقة بمستند الشراء (قرار T5).
          await txn.appendInventoryMovement(InventoryMovement(
            seq: await txn.nextMovementSeq(),
            atUtc: DateTime.now().toUtc(),
            productId: product.id,
            qtyDelta: line.qty,
            unitCostMinor: newUnitCost,
            stockAfter: newQty,
            movementType: InventoryMovementType.purchaseIn,
            docType: 'purchase',
            docId: doc.id,
            actorId: session.userId,
          ));
        }
        if (newUnitCost != product.costMinor) {
          costNotes.add('p#${product.id} cost ${product.costMinor}→$newUnitCost');
        }
      }
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'postPurchase',
        entityType: 'purchase',
        entityId: doc.id.hashCode,
        afterState: 'amount=${doc.amountMinor} lines=${payload.length}'
            '${costNotes.isEmpty ? '' : ' costs: ${costNotes.join('; ')}'}',
      );
      return updated;
    });
  }
}
