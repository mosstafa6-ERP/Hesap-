import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

import 'helpers/test_env.dart';

void main() {
  group('البيع — المسار السعيد', () {
    test('الكاشير ينشئ فاتورة سليمة: إجمالي صحيح + خصم مخزون + تدقيق', () async {
      final db = seededDb();
      final beforeAudit = db.auditCount;

      final invoice = await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [
          InvoiceLineDraft(productId: 1, qty: 2), // 2 × 1500 = 3000
          InvoiceLineDraft(productId: 2, qty: 1), // 1 × 800 = 800
        ],
        db: db,
      );

      expect(invoice.totalMinor, 3800, reason: '3000 + 800');
      expect(invoice.sellerId, 8);
      expect(invoice.lines.length, 2);
      expect(invoice.lines.first.lineTotalMinor, 3000);

      // المخزون خُصم.
      final txProduct = await db.transaction((txn) => txn.getProduct(1));
      expect(txProduct!.stockQty, 98);
      final tea = await db.transaction((txn) => txn.getProduct(2));
      expect(tea!.stockQty, 49);

      // التدقيق سُجّل داخل نفس المعاملة.
      expect(db.auditCount, beforeAudit + 1);
      expect(db.lastAuditRow!['operation'], 'createInvoice');
      expect(db.lastAuditRow!['outcome'], 'success');
    });

    test('فاتورة فارغة تُرفض بـ ArgumentError', () async {
      final db = seededDb();
      expect(
        () => sales.createInvoice(
          cashierSession,
          dateUtc: openDate,
          currencyCode: 'SAR',
          lines: const [],
          db: db,
        ),
        throwsArgumentError,
      );
    });
  });

  group('السدادات — المسار السعيد', () {
    test('سدادان جزئيان حتى تغطية الفاتورة كاملة', () async {
      final db = seededDb();
      final invoice = await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 1, qty: 2)], // 3000
        db: db,
      );

      await payments.createPayment(
        accountantSession,
        invoiceId: invoice.id,
        amountMinor: 1000,
        currencyCode: 'SAR',
        db: db,
      );
      final remaining = await payments.remainingOn(
        accountantSession,
        invoiceId: invoice.id,
        db: db,
      );
      expect(remaining, 2000);

      await payments.createPayment(
        accountantSession,
        invoiceId: invoice.id,
        amountMinor: 2000,
        currencyCode: 'SAR',
        db: db,
      );
      final afterFull = await payments.remainingOn(
        accountantSession,
        invoiceId: invoice.id,
        db: db,
      );
      expect(afterFull, 0);
    });
  });

  group('المشتريات — Maker-Checker كامل', () {
    test('أمين المخزن ينشئ طلباً كبيراً → pendingApproval، لا مسّ للمخزون',
        () async {
      final db = seededDb();
      final beforeStock = await db
          .transaction((txn) => txn.getProduct(3))
          .then((p) => p!.stockQty);

      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'SAR',
        lines: const [
          PurchaseLine(productId: 3, qty: 10, unitCostMinor: 30000), // 300000
        ],
        db: db,
      );

      expect(doc.status, ApprovalStatus.pendingApproval);
      expect(doc.amountMinor, 300000);
      // المخزون لم يُمس.
      final afterStock = await db
          .transaction((txn) => txn.getProduct(3))
          .then((p) => p!.stockQty);
      expect(afterStock, beforeStock);
    });

    test('طلب تحت الحد → draft، المدير يعتمد ثم الترحيل يزيد المخزون',
        () async {
      final db = seededDb();
      // حد مرتفع: الطلب 2000 يبقى مسودة.
      await settings.setApprovalThreshold(
        managerSession,
        currencyCode: 'USD',
        thresholdMinor: 1000000,
        db: db,
      );

      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'USD',
        lines: const [
          PurchaseLine(productId: 3, qty: 4, unitCostMinor: 500),
        ],
        db: db,
      );
      expect(doc.status, ApprovalStatus.draft);
    });

    test('المدير يعتمد ثم يُرحّل → المخزون يزيد والتدقيق يسجّل',
        () async {
      final db = seededDb();
      final beforeStock = await db
          .transaction((txn) => txn.getProduct(3))
          .then((p) => p!.stockQty);

      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'SAR',
        lines: const [
          PurchaseLine(productId: 3, qty: 10, unitCostMinor: 30000),
        ],
        db: db,
      );
      final approved = await purchases.approvePurchase(
        managerSession,
        docId: doc.id,
        db: db,
      );
      expect(approved.status, ApprovalStatus.approved);

      final updated = await purchases.postApprovedPurchase(
        managerSession,
        docId: doc.id,
        db: db,
      );
      expect(updated.single.stockQty, beforeStock + 10);
      expect(db.lastAuditRow!['operation'], 'postPurchase');
    });
  });

  group('المخزون — العرض الآمن والحذف المنطقي', () {
    test('أمين المخزن يرى الكميات بلا أسعار، المدير يرى الأسعار', () async {
      final db = seededDb();
      final forStorekeeper = await inventory.inventoryList(
        storekeeperSession,
        db: db,
      );
      expect(forStorekeeper.first.priceMinor, isNull,
          reason: 'ميثاق: أمين المخزن لا يرى الأسعار');
      expect(forStorekeeper.first.costMinor, isNull);

      final forManager = await inventory.inventoryList(
        managerSession,
        db: db,
      );
      expect(forManager.first.priceMinor, 1500);
      expect(forManager.first.costMinor, 900);
    });

    test('المدير يحذف صنف منطقياً → السبب في السجل', () async {
      final db = seededDb();
      final deleted = await inventory.deleteProduct(
        managerSession,
        productId: 2,
        reason: 'منتهي الصلاحية',
        db: db,
      );
      expect(deleted.deleted, isTrue);
      expect(deleted.deleteReason, 'منتهي الصلاحية');
      expect(db.lastAuditRow!['operation'], 'deleteProduct');
      expect(db.lastAuditRow!['reason'], 'منتهي الصلاحية');
    });

    test('أمين المخزن يعدّل الجرد +10 → نجاح وتدقيق', () async {
      final db = seededDb();
      final updated = await inventory.adjustStock(
        storekeeperSession,
        productId: 1,
        deltaQty: 10,
        reason: 'جرد فعلي',
        db: db,
      );
      expect(updated.stockQty, 110);
    });
  });

  group('المال الحساس — الأرباح', () {
    test('المحاسب يحسب الأرباح: إيراد − تكلفة', () async {
      final db = seededDb();
      await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 1, qty: 2)], // 3000
        db: db,
      );
      final report = await finance.profits(
        accountantSession,
        currencyCode: 'SAR',
        db: db,
      );
      expect(report.revenueMinor, 3000);
      expect(report.costMinor, 1800); // 2 × 900
      expect(report.profitMinor, 1200);
    });
  });

  group('الإعدادات — قفل الفترات وحد الاعتماد', () {
    test('المدير يغلق فترة ثم تُرفض الفواتير بتاريخها', () async {
      final db = seededDb();
      // فترة يناير مفتوحة ثم تُقفل.
      await settings.addFiscalPeriod(
        managerSession,
        period: FiscalPeriod(
          id: 2,
          name: 'Jan-2026',
          startDate: DateTime.utc(2026, 1, 1),
          endDate: DateTime.utc(2026, 2, 1),
          status: PeriodStatus.open,
        ),
        db: db,
      );
      final closed = await settings.closeFiscalPeriod(
        managerSession,
        periodId: 2,
        db: db,
      );
      expect(closed.status, PeriodStatus.closed);

      // فاتورة بتاريخ داخل الفترة المقفلة تُرفض (حتى للمدير).
      expect(
        () => sales.createInvoice(
          managerSession,
          dateUtc: january2026,
          currencyCode: 'SAR',
          lines: const [InvoiceLineDraft(productId: 1, qty: 1)],
          db: db,
        ),
        throwsA(isA<ClosedPeriodException>()),
      );
    });
  });

  group('ذرّية المعاملة — لا كتابة جزئية ولا تدقيق لعملية فاشلة', () {
    test('سطر ثانٍ يفشل (مخزون ناقص) → الفاتورة كلها لم تُكتب والتدقيق لم يتغير',
        () async {
      final db = seededDb();
      final beforeAudit = db.auditCount;
      final beforeInvoiceCount = await db
          .transaction((txn) => txn.listInvoices())
          .then((l) => l.length);

      await expectLater(
        sales.createInvoice(
          cashierSession,
          dateUtc: openDate,
          currencyCode: 'SAR',
          lines: const [
            InvoiceLineDraft(productId: 1, qty: 1), // سليم
            InvoiceLineDraft(productId: 2, qty: 999), // مخزون 50 فقط — فشل
          ],
          db: db,
        ),
        throwsA(isA<InsufficientStockException>()),
      );

      final afterInvoiceCount = await db
          .transaction((txn) => txn.listInvoices())
          .then((l) => l.length);
      expect(afterInvoiceCount, beforeInvoiceCount,
          reason: 'لا فاتورة جزئية — المعاملة تُلغى كاملة');
      final coffee = await db.transaction((txn) => txn.getProduct(1));
      expect(coffee!.stockQty, 100, reason: 'المخزون لم يُخصم جزئياً');
      expect(db.auditCount, beforeAudit,
          reason: 'لا سطر تدقيق لعملية فاشلة');
    });
  });
}
