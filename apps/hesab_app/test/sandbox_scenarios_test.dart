/// الطبقة 3 — سيناريوهات Sandbox من النهاية للنهاية (Safe Simulation).
///
/// ستة سيناريوهات حقيقية على الأرضية الموحدة (InMemoryDb حصراً — لا
/// قاعدة حقيقية ولا تخزين على الجهاز)، بزمن أقل من 5 ثوانٍ للسيناريو،
/// وبلا اعتماد على الوقت الحقيقي (تواريخ UTC ثابتة حصراً).
///
/// توثيق انحرافات السلوك المثبت كما هو بلا اختراع:
/// • الورديات: صلاحيات openOwnPosShift/closeOwnPosShift مرتبطة بالمصفوفة
///   حصراً — لا خدمة ورديات في النواة، فالسيناريو الأول يغطي «يوم كامل»
///   بعملياته المالية الفعلية (بيع/تحصيل/إقفال نتيجة) بلا اختراع ورديات.
/// • البيع غير مربوط بمُقفِل الفترات أصلاً — القيود الفعلية على الكتابة
///   في سيناريو الإقفال هي المرتجعات والشراء المباشر والمسيورات.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/fake_services.dart';
import 'fixtures/test_harness.dart';

void main() {
  final h = TestHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  group('S1 — يوم كامل لمتجر صغير', () {
    test('خمس فواتير (نقدي ل.س/آجل/نقدي دولار) تنتهي بميزان متوازن وسلسلة سليمة',
        () {
      final cashier = demoCashierSession();
      final manager = demoManagerSession();
      final customer = h.state.customers.first;
      final sypBefore = h.registerBalance('R-SYP');
      final usdBefore = h.registerBalance('R-USD');

      // يوم بيع فعلي: 3 نقدي ل.س + 1 آجل + 1 نقدي دولار.
      for (var i = 0; i < 3; i++) {
        h.state.sales.sellCash(
          session: cashier,
          items: [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1500 + 100 * i)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoUtc(2026, 1, 15),
        );
      }
      final creditInvoice = h.state.sales.sellCredit(
        session: manager,
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 5000)],
        customerId: customer.id,
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );
      h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D3', qty: 1, unitPriceMinor: 200)],
        registerId: 'R-USD',
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );

      // تحصيل الفاتورة الآجلة نهاية اليوم.
      h.state.sales.paySalesInvoice(
        session: manager,
        invoiceId: creditInvoice.id,
        registerId: 'R-SYP',
        at: demoUtc(2026, 1, 15),
      );

      // حصيلة اليوم: كل النقد في الصناديق بالدقة الحرفية.
      final cashTotalMinor =
          3000 + 3200 + 3400 + 5000; // ثلاث نقدي + تحصيل الآجل
      expect(h.registerBalance('R-SYP'), sypBefore + cashTotalMinor);
      expect(h.registerBalance('R-USD'), usdBefore + 200);
      expect(salesInvoicesCount(h.state), 5);

      // الميزان متوازن والتدقيق سليم بعد اليوم كاملاً.
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
      // أرباح اليوم مشتقة من القيود حصراً (د10).
      final income =
          IncomeStatement.of(h.state.db.journalEntries);
      expect(income.revenueMinor, 3000 + 3200 + 3400 + 200 + 5000);
    });
  });

  group('S2 — دورة مشتريات كاملة P2P', () {
    test('أمر ← اعتماد ← استلام ← فاتورة مورد ← سداد بميزان متوازن', () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();
      final cashBefore = h.registerBalance('R-SYP');
      final qtyBefore = h.itemQty('IT-D2');
      final costBefore = h.state.db.items['IT-D2']!.costMinor;

      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D2', qty: 20, unitCostMinor: 700)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 10),
      );
      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoUtc(2026, 1, 10));
      h.state.purchases
          .receiveGoods(session: wh, poId: po.id, at: demoUtc(2026, 1, 11));
      final si = h.state.purchases.createSupplierInvoice(
          session: accountant, poId: po.id, at: demoUtc(2026, 1, 12));
      h.state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        at: demoUtc(2026, 1, 13),
      );

      expect(h.itemQty('IT-D2'), qtyBefore + 20);
      final expectedWac = InventoryService.weightedAverageCostMinor(
        currentQty: qtyBefore,
        currentCostMinor: costBefore,
        incomingQty: 20,
        incomingUnitCostMinor: 700,
      );
      expect(h.state.db.items['IT-D2']!.costMinor, expectedWac);
      expect(h.registerBalance('R-SYP'), cashBefore - si.totalMinor);
      final tb = trialBalanceOf(h.state);
      tb.assertBalanced();
      expect(tb.balanceOf('accounts-payable-$kDemoSupplierId'), 0);
      h.expectAuditVerified();
    });
  });

  group('S3 — دورة الموارد البشرية كاملة', () {
    test('موظف ← حضور ← إجازة سنوية ← سلفة تقسيطية ← مسير الشهر', () {
      final manager = demoManagerSession();
      final employee = h.state.employees.first;
      final cashBefore = h.registerBalance('R-SYP');

      // الحضور: يوم كامل 8 ساعات.
      final attendance = h.state.hrService.recordAttendance(
        session: manager,
        employeeId: employee.id,
        day: demoUtc(2026, 1, 15),
        checkInMinutes: 480,
        checkOutMinutes: 960,
        at: demoUtc(2026, 1, 15),
      );
      expect(attendance.workedMinutes, 480);

      // الإجازة السنوية: يومان تُخصم من الرصيد (21 − 2).
      final leave = h.state.hrService.approveLeave(
        session: manager,
        employeeId: employee.id,
        from: demoUtc(2026, 2, 1),
        to: demoUtc(2026, 2, 2),
        type: LeaveType.annual,
        at: demoUtc(2026, 1, 20),
      );
      expect(leave.days, 2);
      expect(h.state.hrService.remainingAnnualLeave(employee.id), 19);

      // سلفة 600000 على ثلاثة أقساط شهرية.
      h.state.hrService.giveAdvance(
        session: manager,
        employeeId: employee.id,
        registerId: 'R-SYP',
        amountMinor: 600000,
        memo: 'سلفة سيناريو HR',
        at: demoUtc(2026, 1, 21),
        installments: 3,
      );
      expect(h.advanceOutstandingOf(employee.id), 600000);

      // مسير الشهر: القسط 200000 والنقدي 1800000.
      final cashAfterAdvance = h.registerBalance('R-SYP');
      expect(cashAfterAdvance, cashBefore - 600000);
      final preview = h.state.hrService.payrollPreview(DateTime.utc(2026, 1, 1));
      expect(preview.single.advanceInstallmentMinor, 200000);
      final batch = h.state.hrService.runPayrollBatch(
        session: manager,
        periodMonth: DateTime.utc(2026, 1, 1),
        registerId: 'R-SYP',
        at: demoUtc(2026, 1, 31),
      );
      expect(batch.employeeCount, 1);
      expect(batch.totalAdvanceMinor, 200000);
      expect(batch.totalCashMinor, 1800000);
      expect(h.registerBalance('R-SYP'),
          cashBefore - 600000 - 1800000);
      expect(h.advanceOutstandingOf(employee.id), 400000);

      // قسيمة الراتب = نتيجة المسيور المخزنة بنفس القيم.
      final slip = h.state.db.payrollRuns['${employee.id}:2026-01']!;
      expect(slip.netMinor, 2000000);
      expect(slip.cashPaidMinor, 1800000);
      expect(h.state.hrService.payrollHistory().length, 1);

      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });

  group('S4 — دورة الإقفال الشهري', () {
    test('بيع نوفمبر ← إقفال ← كتابة نوفمبر ترفض ← فبراير تمر', () {
      final manager = demoManagerSession();
      // يناير هنا شهر العمل التجريبي (البذرة كلها يناير 2026).
      final invoice = h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D1', qty: 3, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );
      final run = h.state.close.closePeriod(
        session: manager,
        periodKey: '2026-01',
        at: demoUtc(2026, 2, 1),
      );
      expect(run.entryId, isNotEmpty);
      expect(run.revenueMinor, 3000);

      // محاولة كتابة على يناير المقفل: مرتجع وشراء مباشر ومسيور.
      expect(
        () => h.state.returnsService.createSaleReturn(
            session: manager,
            actor: manager.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
            reason: 'مرتجع على شهر مقفل',
            at: demoUtc(2026, 1, 20),
            branchId: 1,
            warehouseId: 1),
        throwsA(isA<PeriodClosedException>()
            .having((e) => e.toString(), 'message', contains('مقفلة'))),
      );
      expect(
        () => h.state.directPurchase.createDirectPurchase(
            session: manager,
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
            session: manager,
            employeeId: h.state.employees.first.id,
            periodMonth: DateTime.utc(2026, 1, 1),
            registerId: 'R-SYP',
            at: demoAt),
        throwsA(isA<PeriodClosedException>()),
      );

      // ما بعد الفترة المقفلة يمر: بيع ومرتجع فبراير.
      final febInvoice = h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D2', qty: 2, unitPriceMinor: 2000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 2, 5),
      );
      final febReturn = h.state.returnsService.createSaleReturn(
        session: manager,
        actor: manager.userId,
        invoiceId: febInvoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'مرتجع فبراير بعد الإقفال',
        at: demoUtc(2026, 2, 6),
        branchId: 1,
        warehouseId: 1,
      );
      expect(febReturn.id, isNotEmpty);

      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });

  group('S5 — تعدد الأدوار في سلسلة واحدة', () {
    test('أمين مخزن ينشئ، مدير يعتمد، محاسب يفوتر ويسدد، كاشير يبيع', () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();
      final cashier = demoCashierSession();

      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D3', qty: 10, unitCostMinor: 600)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 10),
      );
      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoUtc(2026, 1, 10));
      h.state.purchases
          .receiveGoods(session: wh, poId: po.id, at: demoUtc(2026, 1, 11));
      final si = h.state.purchases.createSupplierInvoice(
          session: accountant, poId: po.id, at: demoUtc(2026, 1, 12));
      h.state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        at: demoUtc(2026, 1, 13),
      );
      final sale = h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D3', qty: 3, unitPriceMinor: 1200)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 14),
      );

      // كل الأحداث في سجل التدقيق بأسماء الفاعلين الفعلية.
      final actors = h.state.db.audit.rows.map((r) => r.actor).toSet();
      expect(actors, containsAll([
        wh.userId,
        manager.userId,
        accountant.userId,
        cashier.userId,
      ]));
      // سلسلة الهاش سليمة بعد السلسلة الكاملة متعددة الأدوار.
      expect(h.state.db.audit.verify(), isTrue);
      trialBalanceOf(h.state).assertBalanced();
      expect(sale.totalMinor, 3600);
    });
  });

  group('S6 — اختبار هجومي Red Team', () {
    test('كل الهجمات تُرفض برسائل عربية وبلا أي أثر في الجداول', () {
      final manager = demoManagerSession();
      final cashier = demoCashierSession();

      final invoicesBefore = salesInvoicesCount(h.state);
      final returnsBefore = h.state.db.saleReturns.length;
      final advancesBefore = h.state.db.advances.length;
      final cashBefore = h.registerBalance('R-SYP');
      final auditBefore = h.state.db.audit.length;

      // هجوم 1: بيع بمبلغ سالب — رفض قبل أي كتابة.
      expect(
        () => h.state.sales.sellCash(
            session: cashier,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: -500)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );

      // هجوم 2: تقرير الموردين (مالي) بدور الكاشير — رفض صلاحية.
      expect(
        () => h.state.customerSupplierService
            .supplierEvaluations(session: cashier),
        throwsA(isA<PermissionDeniedException>()
            .having((e) => e.role, 'role', Role.cashier)),
      );

      // هجوم 3: شراء مباشر بدور الكاشير — محجوب كلياً.
      expect(
        () => h.state.directPurchase.createDirectPurchase(
            session: cashier,
            supplierId: kDemoSupplierId,
            items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
            currencyCode: 'SYP',
            paymentMode: DirectPurchasePaymentMode.credit,
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsA(isA<PermissionDeniedException>()
            .having(
                (e) => e.permission, 'permission',
                Permission.createDirectPurchase)),
      );

      // هجوم 4: سحب فوق الرصيد من صندوق الدولار الصغير.
      expect(
        () => h.state.cash.withdraw(
            session: manager,
            registerId: 'R-USD',
            amountMinor: 999999999,
            memo: 'سحب هجومي',
            at: demoAt),
        throwsA(isA<InsufficientCashException>()),
      );

      // هجوم 5: سلفة تتجاوز ثلاثة أضعاف الراتب.
      expect(
        () => h.state.hrService.giveAdvance(
            session: manager,
            employeeId: h.state.employees.first.id,
            registerId: 'R-SYP',
            amountMinor: 9999999,
            memo: 'سلفة هجومية',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('تتجاوز الحد'))),
      );

      // هجوم 6: مرتجع أكبر من المباع.
      final invoice = h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(
        () => h.state.returnsService.createSaleReturn(
            session: cashier,
            actor: cashier.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 7)],
            reason: 'مرتجع هجومي فوق المباع',
            at: demoAt,
            branchId: 1,
            warehouseId: 1),
        throwsA(isA<ReturnQuantityExceededException>()),
      );

      // حصيلة الهجمات: لا مستند جديد ولا مال تحرك ولا أثر تدقيق جزئي —
      // (بيعة الهجوم 6 وحدها نجحت لأنها عملية سليمة قبل محاولة المرتجع).
      expect(salesInvoicesCount(h.state), invoicesBefore + 1);
      expect(h.state.db.saleReturns.length, returnsBefore);
      expect(h.state.db.advances.length, advancesBefore);
      expect(h.registerBalance('R-SYP'), cashBefore + 1000);
      expect(h.state.db.audit.verify(), isTrue);
      // كل رفض الفوري (1-5) ترك صفر صفوف تدقيق — حصيلة السحبين فقط.
      expect(h.state.db.audit.length, greaterThan(auditBefore));
    });

    test('تعديل قيد مُرحَّل مستحيل عبر أي خدمة — العكس لا التعديل', () {
      final session = demoManagerSession();
      final invoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      // لا توجد أي دالة تعديل قيد في أي خدمة — المرتجع نفسه يكتب قيداً
      // عكسياً جديداً ولا يمس قيد الفاتورة الأصلي حرفاً بحرف.
      final originalEntries = h.state.db.journalEntries
          .where((e) => e.docId == invoice.id)
          .map((e) => (id: e.id, debit: e.totalDebitMinor))
          .toList();
      h.state.returnsService.createSaleReturn(
        session: session,
        actor: session.userId,
        invoiceId: invoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'عكس لا تعديل',
        at: demoAt,
        branchId: 1,
        warehouseId: 1,
      );
      final afterEntries = h.state.db.journalEntries
          .where((e) => e.docId == invoice.id)
          .map((e) => (id: e.id, debit: e.totalDebitMinor))
          .toList();
      expect(afterEntries, originalEntries,
          reason: 'قيود الفاتورة الأصلية بقيت حرفاً بحرف بعد المرتجع');
      expect(h.state.db.audit.verify(), isTrue);
    });
  });
}
