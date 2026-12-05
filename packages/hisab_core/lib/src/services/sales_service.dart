import 'package:governance/governance.dart';

import '../db/app_transaction.dart';
import '../models/inventory_movement.dart';
import '../models/invoice.dart';
import '../models/product.dart';
import 'service_exceptions.dart';

/// مسودة سطر فاتورة — يمرّرها الوكلاء/الواجهة إلى [SalesService.createInvoice].
class InvoiceLineDraft {
  const InvoiceLineDraft({required this.productId, required this.qty});

  final int productId;
  final int qty;
}

/// **خدمة البيع** — إنشاء فواتير بمبيعات صحيحة عبر الحوكمة.
///
/// ترتيب التنفيذ في كل عملية (عقد ثابت):
/// 1. `RbacGuard.require` — الصلاحية أولاً.
/// 2. فحوصات العمل (فترة مالية، صنف نشط، مخزون كافٍ، أرقام سليمة).
/// 3. الكتابة (فاتورة + سطور **بلقطة تكلفة لحظة البيع** + مخزون +
///    حركات صادر إلحاقية موثقة — قرار T5).
/// 4. `AuditLog.record` **داخل نفس المعاملة** — إن فشل أي شيء سابقاً
///    تُلغى المعاملة كلها ولا يبقى أثر جزئي.
class SalesService {
  const SalesService();

  /// إنشاء فاتورة بيع. الكاشير والمدير يملكان [Permission.createSale].
  Future<Invoice> createInvoice(
    UserSession session, {
    required DateTime dateUtc,
    required String currencyCode,
    required List<InvoiceLineDraft> lines,
    required AppTransactionProvider db,
  }) {
    return db.transaction<Invoice>((txn) async {
      // 1) الصلاحية — في طبقة الخدمة لا الواجهة.
      RbacGuard.require(
        session,
        Permission.createSale,
        operation: 'SalesService.createInvoice',
      );

      // 2) الفترة المالية — الفحص قبل أي كتابة.
      PeriodLockingService.assertEditable(
        date: dateUtc,
        periods: await txn.fiscalPeriods(),
        session: session,
        operation: 'createInvoice',
      );

      if (lines.isEmpty) {
        throw ArgumentError('الفاتورة بلا سطور مرفوضة.');
      }

      // 3) فحوصات السطور: صنف نشط + كميات وأسعار سليمة + مخزون كافٍ،
      //    مع لقطة تكلفة لحظة البيع لكل سطر (قرار T5).
      final resolved = <InvoiceLine>[];
      final soldPerProduct = <int, int>{}; // productId → الكمية التراكمية المبيعة
      var total = 0;
      for (final draft in lines) {
        final product = await txn.getProduct(draft.productId);
        if (product == null) {
          throw ProductNotFoundException(draft.productId);
        }
        SoftDeleteGuard.requireActive<Product>(
          product,
          operation: 'addToInvoice',
        );
        IntAudit.requireNonNegative(draft.qty, field: 'quantity');
        final unitPrice = IntAudit.requireNonNegative(
          product.priceMinor,
          field: 'unitPrice',
        );
        // فحص المخزون على **التراكمي** داخل الفاتورة — سطران لنفس
        // الصنف يُفحصان معاً لا منفردَين (إغلاق ثغرة الخريطة القديمة
        // stockUpdates التي كانت تسمح لسطرين بتجاوز الرصيد معاً).
        final soldCumulative = IntAudit.add(
          soldPerProduct[product.id] ?? 0,
          draft.qty,
          op: 'soldCumulative',
        );
        if (soldCumulative > product.stockQty) {
          throw InsufficientStockException(
            product.id,
            soldCumulative,
            product.stockQty,
          );
        }
        soldPerProduct[product.id] = soldCumulative;
        final lineTotal = IntAudit.multiply(
          draft.qty,
          unitPrice,
          op: 'invoiceLineTotal',
        );
        total = IntAudit.add(total, lineTotal, op: 'invoiceTotal');
        resolved.add(InvoiceLine(
          productId: product.id,
          productName: product.name,
          qty: draft.qty,
          unitPriceMinor: unitPrice,
          lineTotalMinor: lineTotal,
          // لقطة تكلفة الوحدة لحظة البيع — أساس الأرباح التاريخية
          // مهما تغيّرت تكلفة الصنف بعد ذلك (قرار T5).
          unitCostSnapshotMinor: product.costMinor,
        ));
      }

      // 4) الكتابة + التدقيق في نفس المعاملة.
      final id = await txn.nextInvoiceId();
      final invoice = Invoice(
        id: id,
        dateUtc: dateUtc.toUtc(),
        sellerId: session.userId,
        currencyCode: currencyCode,
        lines: List.of(resolved),
        totalMinor: total,
      );
      await txn.saveInvoice(invoice);
      for (final entry in soldPerProduct.entries) {
        final product = (await txn.getProduct(entry.key))!;
        final newStock = IntAudit.subtract(
          product.stockQty,
          entry.value,
          op: 'stockDeduct',
        );
        await txn.saveProduct(product.withStock(newStock));
        // حركة صادر بيع — إلحاقية موثقة بمستند الفاتورة (قرار T5).
        await txn.appendInventoryMovement(InventoryMovement(
          seq: await txn.nextMovementSeq(),
          atUtc: DateTime.now().toUtc(),
          productId: product.id,
          qtyDelta: -entry.value,
          unitCostMinor: product.costMinor,
          stockAfter: newStock,
          movementType: InventoryMovementType.saleOut,
          docType: 'invoice',
          docId: '$id',
          actorId: session.userId,
        ));
      }
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'createInvoice',
        entityType: 'invoice',
        entityId: id,
        afterState: 'total=$total currency=$currencyCode lines=${lines.length}',
      );
      return invoice;
    });
  }

  /// جلب فاتورة — المحاسب والمدير فقط يرى الفواتير المالية بتفاصيلها.
  Future<Invoice> getInvoice(
    UserSession session, {
    required int invoiceId,
    required AppTransactionProvider db,
  }) {
    return db.transaction<Invoice>((txn) async {
      RbacGuard.require(
        session,
        Permission.viewSales,
        operation: 'SalesService.getInvoice',
      );
      final invoice = await txn.getInvoice(invoiceId);
      if (invoice == null) {
        throw InvoiceNotFoundException(invoiceId);
      }
      return invoice;
    });
  }
}
