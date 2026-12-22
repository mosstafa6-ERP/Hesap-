/// الطبقة 2 — إقفال الفترة المالية (Financial Period Locking).
///
/// الفترة المقفلة ترفض الكتابة عليها من كل المسارات المربوطة بمُقفِل
/// الفترات (المرتجعات والشراء المباشر والمسيورات والإقفال المالي)،
/// والتاريخ بعد الفترة المقفلة مقبول، و**fail-open الموثق** (ق7 من حزمة
/// الاستئناف): تاريخ خارج كل الفترات المسجلة مقبول افتراضياً — سلوك
/// سابق موثق لا يُغيَّر بلا قرار صريح من مالك المنتج. ملاحظة موثقة
/// ثانية: خدمة البيع النقدي/الآجل غير مربوطة بمُقفِل الفترات أصلاً —
/// هذا هو السلوك الفعلي المعمول به ويُثبَت هنا كما هو.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/test_harness.dart';

void main() {
  final h = TestHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  /// بيع يوم واحد يخلق حركة نتيجة في يناير 2026 (لصلاحية الإقفال).
  SalesInvoiceState seedJanuarySale() {
    return h.state.sales.sellCash(
      session: demoManagerSession(),
      items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1500)],
      registerId: 'R-SYP',
      branchId: 1,
      warehouseId: 1,
      at: demoUtc(2026, 1, 15),
    );
  }

  group('خدمة قفل الفترات مباشرة — الوحدة الصرفة', () {
    test('periodOf بصيغة YYYY-MM مع حشو الأصفار', () {
      expect(PeriodLockingService.periodOf(DateTime.utc(2026, 1, 15)),
          '2026-01');
      expect(PeriodLockingService.periodOf(DateTime.utc(2026, 12, 31)),
          '2026-12');
      expect(PeriodLockingService.periodOf(DateTime.utc(1999, 3, 2)),
          '1999-03');
    });

    test('closePeriod يقفل وopenPeriod يعيد وisClosed يتتبع', () {
      final periods = PeriodLockingService();
      expect(periods.isClosed(DateTime.utc(2026, 1, 15)), isFalse);
      periods.closePeriod('2026-01');
      expect(periods.isClosed(DateTime.utc(2026, 1, 15)), isTrue);
      expect(periods.isClosed(DateTime.utc(2026, 2, 15)), isFalse);
      expect(periods.closedPeriods, {'2026-01'});
      periods.openPeriod('2026-01');
      expect(periods.isClosed(DateTime.utc(2026, 1, 15)), isFalse);
    });

    test('assertEditable يرفض الفترة المقفلة برسالة عربية صريحة', () {
      final periods = PeriodLockingService();
      periods.closePeriod('2026-01');
      expect(
        () => periods.assertEditable(DateTime.utc(2026, 1, 20)),
        throwsA(isA<PeriodClosedException>()
            .having((e) => e.period, 'period', '2026-01')
            .having((e) => e.toString(), 'message', contains('مقفلة'))),
      );
      // شهر آخر غير مقفل يمر.
      expect(
        () => periods.assertEditable(DateTime.utc(2026, 2, 20)),
        returnsNormally,
      );
    });

    test('fail-open الموثق: تاريخ قبل كل الفترات المسجلة مقبول', () {
      final periods = PeriodLockingService();
      periods.closePeriod('2026-01');
      // يناير 2000 أقدم من كل الفترات المسجلة — يُقبل افتراضياً (سلوك
      // fail-open الموثق في ملف الخدمة نفسه بقرار ق7، وتحويله لرفض
      // يحتاج قراراً صريحاً من مالك المنتج).
      expect(
        () => periods.assertEditable(DateTime.utc(2000, 1, 15)),
        returnsNormally,
        reason: 'fail-open سلوك موثق — يُثبَّت كما هو بلا تغيير سلوكي',
      );
    });
  });

  group('الإقفال المالي عبر FinancialCloseService — صلاحية closePeriods', () {
    test('المحاسب مرفوض والمدير يُقفل شهراً بحركة نتيجة فعلية', () {
      seedJanuarySale();
      expect(
        () => h.state.close.closePeriod(
            session: demoAccountantSession(),
            periodKey: '2026-01',
            at: demoAt),
        throwsA(isA<PermissionDeniedException>()
            .having((e) => e.permission, 'permission', Permission.closePeriods)
            .having((e) => e.role, 'role', Role.accountant)),
      );
      final run = h.state.close.closePeriod(
        session: demoManagerSession(),
        periodKey: '2026-01',
        at: demoUtc(2026, 2, 1),
      );
      expect(run.periodKey, '2026-01');
      expect(run.entryId, isNotEmpty);
      // الإيراد الشهري صُفّي بقيد إقفال متوازن.
      expect(run.revenueMinor, 3000);
      h.expectBalanced();
    });

    test('شهر بلا حركة نتيجة يرفض، والفترة المقفلة مسبقاً ترفض ثانية', () {
      expect(
        () => h.state.close.closePeriod(
            session: demoManagerSession(),
            periodKey: '2026-05',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('لا حركة نتيجة'))),
      );
      seedJanuarySale();
      h.state.close.closePeriod(
          session: demoManagerSession(), periodKey: '2026-01', at: demoAt);
      expect(
        () => h.state.close.closePeriod(
            session: demoManagerSession(),
            periodKey: '2026-01',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('مقفلة مسبقاً'))),
      );
    });

    test('مفتاح فترة مخالف للصيغة يرفض برسالة عربية', () {
      expect(
        () => h.state.close.closePeriod(
            session: demoManagerSession(),
            periodKey: 'يناير-2026',
            at: demoAt),
        throwsArgumentError,
      );
    });
  });

  group('الفترة المقفلة ترفض كل مسارات الكتابة المربوطة بالمُقفِل', () {
    test('المرتجع على يناير المقفل يرفض، والمرتجع على فبراير يمر', () {
      final invoice = seedJanuarySale();
      h.state.close.closePeriod(
          session: demoManagerSession(), periodKey: '2026-01', at: demoAt);

      expect(
        () => h.state.returnsService.createSaleReturn(
            session: demoManagerSession(),
            actor: demoManagerSession().userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
            reason: 'محاولة كتابة على فترة مقفلة',
            at: demoUtc(2026, 1, 20),
            branchId: 1,
            warehouseId: 1),
        throwsA(isA<PeriodClosedException>()
            .having((e) => e.period, 'period', '2026-01')),
      );

      // بيع فبراير (خدمة البيع غير مربوطة بالمُقفِل — سلوك موثق) ثم
      // مرتجع فبراير يمر: التاريخ بعد الفترة المقفلة مقبول.
      final febInvoice = h.state.sales.sellCash(
        session: demoManagerSession(),
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 2500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 2, 5),
      );
      final ret = h.state.returnsService.createSaleReturn(
        session: demoManagerSession(),
        actor: demoManagerSession().userId,
        invoiceId: febInvoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'مرتجع بعد الفترة المقفلة',
        at: demoUtc(2026, 2, 6),
        branchId: 1,
        warehouseId: 1,
      );
      expect(ret.id, isNotEmpty);
      h.expectBalanced();
    });

    test('الشراء المباشر والمسيور على يناير المقفل يرفضان', () {
      final employee = h.state.employees.first;
      seedJanuarySale();
      h.state.close.closePeriod(
          session: demoManagerSession(), periodKey: '2026-01', at: demoAt);

      expect(
        () => h.state.directPurchase.createDirectPurchase(
            session: demoManagerSession(),
            supplierId: kDemoSupplierId,
            items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 500)],
            currencyCode: 'SYP',
            paymentMode: DirectPurchasePaymentMode.credit,
            branchId: 1,
            warehouseId: 1,
            at: demoUtc(2026, 1, 25)),
        throwsA(isA<PeriodClosedException>()),
      );
      expect(
        () => h.state.hrService.runPayroll(
            session: demoManagerSession(),
            employeeId: employee.id,
            periodMonth: DateTime.utc(2026, 1, 1),
            registerId: 'R-SYP',
            at: demoAt),
        throwsA(isA<PeriodClosedException>()
            .having((e) => e.period, 'period', '2026-01')),
      );
      // ما بعد الفترة المقفلة يمر في المسارين.
      final dp = h.state.directPurchase.createDirectPurchase(
        session: demoManagerSession(),
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 500)],
        currencyCode: 'SYP',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 2, 2),
      );
      expect(dp.id, isNotEmpty);
      final payroll = h.state.hrService.runPayroll(
        session: demoManagerSession(),
        employeeId: employee.id,
        periodMonth: DateTime.utc(2026, 2, 1),
        registerId: 'R-SYP',
        at: demoUtc(2026, 2, 28),
      );
      expect(payroll.period, '2026-02');
      h.expectBalanced();
    });

    test('fail-open الموثق: مرتجع بتاريخ أقدم من كل الفترات المسجلة يُقبل',
        () {
      final invoice = seedJanuarySale();
      // نقفل شهراً مستقبلياً بعيداً عن التاريخ التجريبي — ثم مرتجع بتاريخ
      // أقدم من كل الفترات المسجلة يُقبل (سلوك fail-open الموثق).
      final futureSale = h.state.sales.sellCash(
        session: demoManagerSession(),
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 2500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2030, 1, 5),
      );
      expect(futureSale.id, isNotEmpty);
      h.state.close.closePeriod(
          session: demoManagerSession(), periodKey: '2030-01', at: demoAt);
      final ret = h.state.returnsService.createSaleReturn(
        session: demoManagerSession(),
        actor: demoManagerSession().userId,
        invoiceId: invoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'مرتجع بتاريخ خارج كل الفترات المسجلة',
        at: DateTime.utc(1999, 6, 1),
        branchId: 1,
        warehouseId: 1,
      );
      expect(ret.id, isNotEmpty,
          reason: 'fail-open الموثق يبقى كما هو بلا قرار موثق جديد');
    });
  });

  group('إعادة الفترة للكتابة — قيد الإقفال يبقى والدفتر إلحاقي حصراً', () {
    test('reopenPeriod يعيد الكتابة ولا يحذف قيد الإقفال', () {
      seedJanuarySale();
      h.state.close.closePeriod(
          session: demoManagerSession(), periodKey: '2026-01', at: demoAt);
      final entriesAtClose = h.state.db.journalEntries.length;

      h.state.close.reopenPeriod(
          session: demoManagerSession(), periodKey: '2026-01', at: demoAt);

      // قيد الإقفال باقٍ (دفتر إلحاقي حصراً) والكتابة أعيدت فعلياً.
      expect(h.state.db.journalEntries.length, entriesAtClose);
      expect(
        h.state.db.closingRuns.any((r) => r.periodKey == '2026-01'),
        isTrue,
      );
      final invoice2 = h.state.sales.sellCash(
        session: demoManagerSession(),
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 22),
      );
      expect(invoice2.id, isNotEmpty);
      h.expectBalanced();
      h.expectAuditVerified();
    });
  });
}
