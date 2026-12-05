import 'package:governance/governance.dart';

import '../db/app_transaction.dart';
import '../models/inventory_movement.dart';
import '../models/product.dart';
import '../models/stocktake.dart';
import 'service_exceptions.dart';

/// صف عرض مخزون — الأسعار والتكاليف تُظهر **فقط** لمن يملك
/// [Permission.viewCosts] (مدير/محاسب). أمين المخزن يرى الكميات حصراً.
class InventoryRow {
  const InventoryRow({
    required this.productId,
    required this.name,
    required this.qty,
    required this.deleted,
    this.priceMinor,
    this.costMinor,
  });

  final int productId;
  final String name;
  final int qty;
  final bool deleted;

  /// سعر البيع — null لمن لا يملك صلاحية رؤية الأسعار.
  final int? priceMinor;

  /// التكلفة — null لمن لا يملك [Permission.viewCosts].
  final int? costMinor;
}

/// **خدمة المخزون** — الجرد، الحذف المنطقي، وعرض بدون أسعار لأمين المخزن.
class InventoryService {
  const InventoryService();

  /// تسوية جرد: تعديل الكمية بفارق (موجب/سالب). الناتج لا يقل عن صفر.
  Future<Product> adjustStock(
    UserSession session, {
    required int productId,
    required int deltaQty,
    required String reason,
    required AppTransactionProvider db,
  }) {
    return db.transaction<Product>((txn) async {
      RbacGuard.require(
        session,
        Permission.adjustInventory,
        operation: 'InventoryService.adjustStock',
      );
      final product = await txn.getProduct(productId);
      if (product == null) {
        throw ProductNotFoundException(productId);
      }
      SoftDeleteGuard.requireActive<Product>(
        product,
        operation: 'adjustStock',
      );
      IntAudit.requireNonNegative(deltaQty.abs(), field: 'deltaQty.abs');
      final newQty = deltaQty >= 0
          ? IntAudit.add(product.stockQty, deltaQty, op: 'stockAdjust+')
          : IntAudit.subtract(product.stockQty, -deltaQty, op: 'stockAdjust-');
      if (newQty < 0) {
        throw InsufficientStockException(
          productId,
          -deltaQty,
          product.stockQty,
        );
      }
      final updated = product.withStock(newQty);
      await txn.saveProduct(updated);
      // حركة مخزون إلحاقية موثقة — كل تغيير كمية له حركة (قرار T5).
      if (deltaQty != 0) {
        await txn.appendInventoryMovement(InventoryMovement(
          seq: await txn.nextMovementSeq(),
          atUtc: DateTime.now().toUtc(),
          productId: productId,
          qtyDelta: deltaQty,
          unitCostMinor: product.costMinor,
          stockAfter: newQty,
          movementType: deltaQty > 0
              ? InventoryMovementType.stocktakeSurplus
              : InventoryMovementType.stocktakeShortage,
          docType: 'manualAdjustment',
          docId: 'adj-${DateTime.now().microsecondsSinceEpoch}',
          actorId: session.userId,
        ));
      }
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'adjustStock',
        entityType: 'product',
        entityId: productId,
        beforeState: 'stock=${product.stockQty}',
        afterState: 'stock=$newQty',
        reason: reason,
      );
      return updated;
    });
  }

  /// **الجرد بالفرق — مستند موثق بقيدين متوازنين إلحاقيين (قرار T5).**
  ///
  /// الفارق = المعدود − الدفتري لكل صنف:
  ///  - **زيادة** (فارق موجب): حركة `stocktakeSurplus` + قيد مدينه
  ///    «المخزون» ودائنه «إيراد تسوية الجرد».
  ///  - **نقص** (فارق سالب): حركة `stocktakeShortage` + قيد مدينه
  ///    «مصروف نقص الجرد» ودائنه «المخزون».
  ///
  /// قيمة الفرق تُقيَّم بتكلفة الوحدة الحالية — الجرد يعدّل الكمية
  /// والقيمة ولا يغيّر تكلفة الوحدة (موثق في وثيقة القرار). القيدان
  /// إلحاقيان (لا تعديل ولا حذف) ومدين كل قيد = دائنه بالبناء.
  /// لا فارق → لا حركة ولا قيد لذلك الصنف. المحذوف منطقياً لا يُجرد.
  Future<StocktakeResult> submitStocktake(
    UserSession session, {
    required String reason,
    required List<StocktakeLine> counted,
    required AppTransactionProvider db,
  }) {
    return db.transaction<StocktakeResult>((txn) async {
      RbacGuard.require(
        session,
        Permission.adjustInventory,
        operation: 'InventoryService.submitStocktake',
      );
      if (counted.isEmpty) {
        throw ArgumentError('جرد بلا سطور مرفوض.');
      }
      final docId = 'stk-${DateTime.now().microsecondsSinceEpoch}';
      final surplusLines = <StocktakeEntryLine>[];
      final shortageLines = <StocktakeEntryLine>[];
      final movements = <InventoryMovement>[];
      final updated = <Product>[];
      var surplusTotal = 0;
      var shortageTotal = 0;

      for (final line in counted) {
        final product = await txn.getProduct(line.productId);
        if (product == null) {
          throw ProductNotFoundException(line.productId);
        }
        SoftDeleteGuard.requireActive<Product>(
          product,
          operation: 'submitStocktake',
        );
        IntAudit.requireNonNegative(line.countedQty, field: 'countedQty');
        final delta = IntAudit.subtract(
          line.countedQty,
          product.stockQty,
          op: 'stocktakeDelta',
        );
        // لا فارق → لا حركة ولا قيد لذلك الصنف (موثق).
        if (delta == 0) continue;
        final absQty = delta > 0
            ? delta
            : IntAudit.subtract(0, delta, op: 'stocktakeAbs');
        // التقييم بتكلفة الوحدة الحالية — الجرد لا يغيّر تكلفة الوحدة.
        final value =
            IntAudit.multiply(absQty, product.costMinor, op: 'stocktakeValue');

        final saved = product.withStock(line.countedQty);
        await txn.saveProduct(saved);
        updated.add(saved);

        final movement = InventoryMovement(
          seq: await txn.nextMovementSeq(),
          atUtc: DateTime.now().toUtc(),
          productId: product.id,
          qtyDelta: delta,
          unitCostMinor: product.costMinor,
          stockAfter: line.countedQty,
          movementType: delta > 0
              ? InventoryMovementType.stocktakeSurplus
              : InventoryMovementType.stocktakeShortage,
          docType: 'stocktake',
          docId: docId,
          actorId: session.userId,
        );
        // الإلحاق الفعلي في دفتر الحركات — لا يكفي بناء الكائن.
        await txn.appendInventoryMovement(movement);
        movements.add(movement);

        final entryLine = StocktakeEntryLine(
          productId: product.id,
          qtyDelta: delta,
          unitCostMinor: product.costMinor,
          valueMinor: value,
        );
        if (delta > 0) {
          surplusLines.add(entryLine);
          surplusTotal =
              IntAudit.add(surplusTotal, value, op: 'surplusTotal');
        } else {
          shortageLines.add(entryLine);
          shortageTotal =
              IntAudit.add(shortageTotal, value, op: 'shortageTotal');
        }
      }

      // قيدان متوازنان إلحاقيان — قيد الزيادات وقيد النقص؛ لا قيد
      // بلا أطراف (side فارغ → null).
      final surplusEntry = surplusLines.isEmpty
          ? null
          : StocktakeEntry.surplus(
              id: '$docId-S',
              lines: surplusLines,
              createdAtUtc: DateTime.now().toUtc(),
            );
      final shortageEntry = shortageLines.isEmpty
          ? null
          : StocktakeEntry.shortage(
              id: '$docId-N',
              lines: shortageLines,
              createdAtUtc: DateTime.now().toUtc(),
            );
      if (surplusEntry != null) {
        await txn.appendStocktakeEntry(surplusEntry);
      }
      if (shortageEntry != null) {
        await txn.appendStocktakeEntry(shortageEntry);
      }

      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'submitStocktake',
        entityType: 'stocktake',
        entityId: docId.hashCode,
        beforeState: 'countedLines=${counted.length}',
        afterState: 'surplusLines=${surplusLines.length} '
            'shortageLines=${shortageLines.length} '
            'surplusValue=$surplusTotal shortageValue=$shortageTotal',
        reason: reason,
      );

      return StocktakeResult(
        docId: docId,
        surplusEntry: surplusEntry,
        shortageEntry: shortageEntry,
        movements: movements,
        updatedProducts: updated,
      );
    });
  }

  /// عرض المخزون — **بدون أسعار** لأمين المخزن (ميثاق: لا أسعار).
  Future<List<InventoryRow>> inventoryList(
    UserSession session, {
    required AppTransactionProvider db,
  }) {
    return db.transaction<List<InventoryRow>>((txn) async {
      RbacGuard.require(
        session,
        Permission.viewInventory,
        operation: 'InventoryService.inventoryList',
      );
      final canSeePrices = RbacGuard.sessionCan(session, Permission.viewCosts);
      final rows = <InventoryRow>[];
      for (final p in await txn.listProducts()) {
        rows.add(InventoryRow(
          productId: p.id,
          name: p.name,
          qty: p.stockQty,
          deleted: p.deleted,
          priceMinor: canSeePrices ? p.priceMinor : null,
          costMinor: canSeePrices ? p.costMinor : null,
        ));
      }
      return rows;
    });
  }

  /// حذف صنف — **منطقي حصراً** ([SoftDeletable.markDeleted])، المدير فقط
  /// في المصفوفة، والسبب يُسجّل في audit_log.
  Future<Product> deleteProduct(
    UserSession session, {
    required int productId,
    required String reason,
    required AppTransactionProvider db,
  }) {
    return db.transaction<Product>((txn) async {
      RbacGuard.require(
        session,
        Permission.deleteProduct,
        operation: 'InventoryService.deleteProduct',
      );
      final product = await txn.getProduct(productId);
      if (product == null) {
        throw ProductNotFoundException(productId);
      }
      SoftDeleteGuard.requireActive<Product>(
        product,
        operation: 'deleteProduct',
      );
      final deleted = product.markDeleted(reason);
      await txn.saveProduct(deleted);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'deleteProduct',
        entityType: 'product',
        entityId: productId,
        beforeState: 'deleted=false',
        afterState: 'deleted=true',
        reason: reason,
      );
      return deleted;
    });
  }
}
