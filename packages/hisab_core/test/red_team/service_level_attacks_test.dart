// ===================================================================
// Red Teaming على مستوى الخدمات — محاولات اختراق عبر دوال الخدمة
// مباشرة (تجاوز الواجهة تماماً)، كلها يجب أن تُرفض في طبقة الحوكمة.
// ===================================================================
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

import '../helpers/test_env.dart';

void main() {
  group('هجوم: صلاحيات', () {
    test('أمين المخزن ينشئ فاتورة بيع → AccessDenied', () async {
      final db = seededDb();
      await expectLater(
        sales.createInvoice(
          storekeeperSession,
          dateUtc: openDate,
          currencyCode: 'SAR',
          lines: const [InvoiceLineDraft(productId: 1, qty: 1)],
          db: db,
        ),
        throwsA(isA<AccessDeniedException>()),
        reason: 'أمين المخزن لا يملك createSale — حماية في الخدمة.',
      );
    });

    test('الكاشير يطلب الأرباح برمجياً → AccessDenied', () async {
      final db = seededDb();
      await expectLater(
        finance.profits(cashierSession, currencyCode: 'SAR', db: db),
        throwsA(isA<AccessDeniedException>()),
        reason: 'الكاشير لا يرى الأرباح — حتى بتجاوز الواجهة.',
      );
    });

    test('الكاشير يطلب التكاليف برمجياً → AccessDenied', () async {
      final db = seededDb();
      await expectLater(
        finance.costs(cashierSession, currencyCode: 'SAR', db: db),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('أمين المخزن يطلب الأرباح → AccessDenied', () async {
      final db = seededDb();
      await expectLater(
        finance.profits(storekeeperSession, currencyCode: 'SAR', db: db),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('المحاسب يغلق فترة مالية → AccessDenied', () async {
      final db = seededDb();
      await expectLater(
        settings.closeFiscalPeriod(accountantSession, periodId: 1, db: db),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('المحاسب يعدّل حد الاعتماد → AccessDenied', () async {
      final db = seededDb();
      await expectLater(
        settings.setApprovalThreshold(
          accountantSession,
          currencyCode: 'SAR',
          thresholdMinor: 1,
          db: db,
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('الكاشير ينشئ طلب شراء → AccessDenied (مصفوفة الصلاحيات الأضيق)',
        () async {
      final db = seededDb();
      await expectLater(
        purchases.createPurchase(
          cashierSession,
          currencyCode: 'SAR',
          lines: const [PurchaseLine(productId: 1, qty: 1, unitCostMinor: 100)],
          db: db,
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('أمين المخزن يحاول اعتماد طلبه الخاص → AccessDenied', () async {
      final db = seededDb();
      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'SAR',
        lines: const [
          PurchaseLine(productId: 3, qty: 10, unitCostMinor: 30000),
        ],
        db: db,
      );
      await expectLater(
        purchases.approvePurchase(storekeeperSession, docId: doc.id, db: db),
        throwsA(isA<AccessDeniedException>()),
        reason: 'الصانع لا يعتمد عمله — فصل مهام صارم.',
      );
    });

    test('المحاسب يحاول اعتماد طلب شراء → AccessDenied', () async {
      final db = seededDb();
      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'SAR',
        lines: const [
          PurchaseLine(productId: 3, qty: 10, unitCostMinor: 30000),
        ],
        db: db,
      );
      await expectLater(
        purchases.approvePurchase(accountantSession, docId: doc.id, db: db),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('ترحيل طلب شراء غير معتمد → StateError', () async {
      final db = seededDb();
      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'SAR',
        lines: const [
          PurchaseLine(productId: 3, qty: 10, unitCostMinor: 30000),
        ],
        db: db,
      );
      await expectLater(
        purchases.postApprovedPurchase(managerSession, docId: doc.id, db: db),
        throwsA(isA<StateError>()),
        reason: 'لا ترحيل قبل اعتماد المدير — بوابة assertApproved.',
      );
    });
  });

  group('هجوم: الفترات المالية', () {
    test('الكاشير ينشئ فاتورة بتاريخ في فترة مقفلة → ClosedPeriodException',
        () async {
      final db = seededDb();
      // المدير يغلق الفترة المفتوحة.
      await settings.closeFiscalPeriod(managerSession, periodId: 1, db: db);
      await expectLater(
        sales.createInvoice(
          cashierSession,
          dateUtc: openDate, // داخل الفترة التي قُفلت للتو
          currencyCode: 'SAR',
          lines: const [InvoiceLineDraft(productId: 1, qty: 1)],
          db: db,
        ),
        throwsA(isA<ClosedPeriodException>()),
        reason: 'قفل الفترة قاطع — حتى لكاشير يملك createSale.',
      );
    });
  });

  group('هجوم: الأرقام والمبالغ', () {
    test('فاتورة بكمية سالبة → NegativeAmountException', () async {
      final db = seededDb();
      await expectLater(
        sales.createInvoice(
          cashierSession,
          dateUtc: openDate,
          currencyCode: 'SAR',
          lines: const [InvoiceLineDraft(productId: 1, qty: -5)],
          db: db,
        ),
        throwsA(isA<NegativeAmountException>()),
      );
    });

    test('سداد أكبر من المتبقي → BudgetExceededException', () async {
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
        amountMinor: 2000,
        currencyCode: 'SAR',
        db: db,
      );
      // المتبقي 1000 — محاولة سداد 5000.
      await expectLater(
        payments.createPayment(
          accountantSession,
          invoiceId: invoice.id,
          amountMinor: 5000,
          currencyCode: 'SAR',
          db: db,
        ),
        throwsA(isA<BudgetExceededException>()),
      );
    });

    test('سداد بعملة مخالفة للفاتورة → CurrencyMismatchException', () async {
      final db = seededDb();
      final invoice = await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 1, qty: 1)],
        db: db,
      );
      await expectLater(
        payments.createPayment(
          accountantSession,
          invoiceId: invoice.id,
          amountMinor: 100,
          currencyCode: 'USD',
          db: db,
        ),
        throwsA(isA<CurrencyMismatchException>()),
      );
    });

    test('بيع كمية أكبر من المخزون → InsufficientStockException', () async {
      final db = seededDb();
      await expectLater(
        sales.createInvoice(
          cashierSession,
          dateUtc: openDate,
          currencyCode: 'SAR',
          lines: const [InvoiceLineDraft(productId: 2, qty: 51)], // المخزون 50
          db: db,
        ),
        throwsA(isA<InsufficientStockException>()),
      );
    });
  });

  group('هجوم: الحذف المنطقي', () {
    test('بيع صنف محذوف منطقياً → StateError', () async {
      final db = seededDb();
      await inventory.deleteProduct(
        managerSession,
        productId: 1,
        reason: 'توقف التوريد',
        db: db,
      );
      await expectLater(
        sales.createInvoice(
          cashierSession,
          dateUtc: openDate,
          currencyCode: 'SAR',
          lines: const [InvoiceLineDraft(productId: 1, qty: 1)],
          db: db,
        ),
        throwsA(isA<StateError>()),
        reason: 'لا بيع لصنف محذوف — SoftDeleteGuard في الخدمة.',
      );
    });

    test('سداد فاتورة محذوفة منطقياً → StateError', () async {
      final db = seededDb();
      final invoice = await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 1, qty: 1)],
        db: db,
      );
      // حذف منطقي للفاتورة (مرتجع/إلغاء) — المدير عبر الطبقة المباشرة.
      await db.transaction((txn) async {
        final inv = (await txn.getInvoice(invoice.id))!;
        await txn.saveInvoice(inv.markDeleted('إلغاء العميل'));
        await AuditLog.record(
          txn: txn,
          actorId: 1,
          deviceId: 'dev-mgr',
          operation: 'deleteInvoice',
          entityType: 'invoice',
          entityId: invoice.id,
          afterState: 'deleted=true',
          reason: 'إلغاء العميل',
        );
      });
      await expectLater(
        payments.createPayment(
          accountantSession,
          invoiceId: invoice.id,
          amountMinor: 500,
          currencyCode: 'SAR',
          db: db,
        ),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('هجوم: الفواتير غير الموجودة', () {
    test('سداد فاتورة غير موجودة → InvoiceNotFoundException', () async {
      final db = seededDb();
      await expectLater(
        payments.createPayment(
          accountantSession,
          invoiceId: 999,
          amountMinor: 100,
          currencyCode: 'SAR',
          db: db,
        ),
        throwsA(isA<InvoiceNotFoundException>()),
      );
    });
  });
}
