/// سيناريوهات Sandbox المقبولية S1–S8 — 7.3.0+77 (بلا واجهة، فوق النواة).
///
/// ثمانية سيناريوهات حقيقية على الأرضية الموحدة (InMemoryDb حصراً — لا
/// قاعدة حقيقية ولا تخزين على الجهاز — القاعدة 2)، بتواريخ UTC ثابتة
/// وبلا اعتماد على الوقت الحقيقي. الاختبارات القائمة (S1–S6 الموثقة في
/// sandbox_scenarios_test.dart) باقية حرفاً بحرف — هذا الملف يوثق
/// معايير القبول بصيغتها الحرفية مع السلوكيات الجديدة 7.3.0+77.
///
/// توثيق دقة السلوك كما هو بلا اختراع:
/// • «شبكة/بطاقة» في نقطة البيع تسجل على مسار الصندوق نفسه (نمط النقدي
///   موثق في شاشة البيع) — فالسيناريو S1 يحصيها ضمن فواتير الصندوق.
/// • الشراء المباشر بالدولار يسجل WAC الصنف بعملة الفاتورة (USD) مع
///   ختم آخر شراء أجنبي وسعر الصرف استرشادياً للعرض.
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

  group('S1 — يوم كامل لمتجر: 5 فواتير (نقدي/آجل/شبكة)', () {
    test('ميزان متوازن + سجل تدقيق كامل بفاعلين حقيقيين', () {
      final cashier = demoCashierSession();
      final manager = demoManagerSession();
      final customer = h.state.customers.first;
      final sypBefore = h.registerBalance('R-SYP');
      final usdBefore = h.registerBalance('R-USD');

      // نقدي ×2 + شبكة/بطاقة ×1 (مسار الصندوق الموثق نفسه).
      h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );
      h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 2500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );
      h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1800)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );
      // آجل لعميل ثم تحصيله نهاية اليوم.
      final credit = h.state.sales.sellCredit(
        session: manager,
        items: const [(itemId: 'IT-D3', qty: 2, unitPriceMinor: 2000)],
        customerId: customer.id,
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );
      h.state.sales.paySalesInvoice(
        session: manager,
        invoiceId: credit.id,
        registerId: 'R-SYP',
        at: demoUtc(2026, 1, 15),
      );
      // نقدي دولار.
      h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D3', qty: 1, unitPriceMinor: 300)],
        registerId: 'R-USD',
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 15),
      );

      expect(salesInvoicesCount(h.state), 5,
          reason: 'خمس فواتير بالضبط: 3 نقدي/شبكة + آجل + نقدي دولار');
      expect(h.registerBalance('R-SYP'),
          sypBefore + 3000 + 2500 + 1800 + 4000,
          reason: 'النقدي + الشبكة + تحصيل الآجل في صندوق الليرة');
      expect(h.registerBalance('R-USD'), usdBefore + 300);
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
      // سجل التدقيق الكامل: فاعل حقيقي لكل صف (لا مالك-النظام).
      final actors = h.state.db.audit.rows.map((r) => r.actor).toSet();
      expect(actors, containsAll([cashier.userId, manager.userId]));
      // أرباح اليوم مشتقة من القيود حصراً (د10).
      final income = IncomeStatement.of(h.state.db.journalEntries);
      expect(income.revenueMinor, 3000 + 2500 + 1800 + 4000 + 300);
    });
  });

  group('S2 — دورة مشتريات P2P كاملة', () {
    test('أمر ← اعتماد ← استلام ← فاتورة مورد ← سداد: توازن + تحديث WAC',
        () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();
      final cashBefore = h.registerBalance('R-SYP');
      final qtyBefore = h.itemQty('IT-D1');
      final costBefore = h.state.db.items['IT-D1']!.costMinor;

      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 15, unitCostMinor: 800)],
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

      expect(h.itemQty('IT-D1'), qtyBefore + 15);
      final expectedWac = InventoryService.weightedAverageCostMinor(
        currentQty: qtyBefore,
        currentCostMinor: costBefore,
        incomingQty: 15,
        incomingUnitCostMinor: 800,
      );
      expect(h.state.db.items['IT-D1']!.costMinor, expectedWac,
          reason: 'WAC تحدّث فوراً بنسخة واحدة (د3)');
      expect(h.registerBalance('R-SYP'), cashBefore - si.totalMinor);
      final tb = trialBalanceOf(h.state);
      tb.assertBalanced();
      expect(tb.balanceOf('accounts-payable-$kDemoSupplierId'), 0);
      h.expectAuditVerified();
    });
  });

  group('S3 — شراء مباشر نقدية بـ USD بسعر 15000', () {
    test('الصندوق ينقص + المخزون يزيد + WAC بعملة الفاتورة + قيد متوازن',
        () {
      final manager = demoManagerSession();
      final wh = demoStorekeeperSession();

      // صنف بعقد دولار — بلا مخزون افتتاحي.
      h.state.inventory.defineItem(
        session: wh,
        itemId: 'IT-USD-DP',
        name: 'صنف الشراء الدولاري',
        currency: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
        unit: 'قطعة',
        minQty: 5,
        retailPriceMinor: 30000,
        docRef: 's3-item',
      );
      // تعبير الصندوق الدولاري أولاً — لا سحب فوق الرصيد أبداً.
      h.state.cash.deposit(
        session: manager,
        registerId: 'R-USD',
        amountMinor: 200000, // 2,000.00$
        memo: 'تعبئة صندوق الدولار لسيناريو الشراء',
        at: demoAt,
      );
      // السعر المعتمد 15000 ل.س/دولار.
      h.state.cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 15000 * 1000000,
        at: demoAt,
      );
      final usdBefore = h.registerBalance('R-USD');

      final dp = h.state.directPurchase.createDirectPurchase(
        session: manager,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-USD-DP', qty: 10, unitCostMinor: 100)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.cash,
        registerId: 'R-USD',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(dp.totalMinor, 1000,
          reason: '10 وحدات × 1.00\$ = 10.00\$ بالوحدة المصغرة');

      // الصندوق نقص بالدقة الحرفية: 10.00\$ خرجت من صندوق الدولار.
      expect(usdBefore - h.registerBalance('R-USD'), 1000);
      // المخزون زاد وWAC بعملة الفاتورة مع ختم الشراء الأجنبي.
      final item = h.state.db.items['IT-USD-DP']!;
      expect(item.qty, 10);
      expect(item.costMinor, 100,
          reason: 'WAC = تكلفة الدفعة (رصيد صفري → د6) بعملة الفاتورة');
      expect(item.wacCurrencyCode, 'USD');
      expect(item.lastPurchaseForeignCostMinor, 100);
      expect(item.lastPurchaseRateMicro, 15000 * 1000000,
          reason: 'ختم سعر الصرف 15000 موثق على بطاقة الصنف');
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });

  group('S4 — صنف بسعر ثابت 12,000 شُرِي بـ 1\$ (15,000)', () {
    test('هامش سالب موثق على النواة + قاعدة الأفكار 12 تلتقطه', () {
      final manager = demoManagerSession();
      // الشراء بسعره الليرة المحوَّل: 1$ × 15,000 = 15,000.00 ل.س للوحدة.
      h.state.directPurchase.createDirectPurchase(
        session: manager,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-NEG', qty: 5, unitCostMinor: 1500000)],
        currencyCode: 'SYP',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.inventory.defineItem(
        session: manager,
        itemId: 'IT-NEG',
        name: 'صنف الهامش السالب',
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
        unit: 'قطعة',
        retailPriceMinor: 1200000, // السعر الثابت الموثق 12,000.00 ل.س
        isFixedPrice: true,
        fixedSellingPriceMinor: 1200000,
        docRef: 's4-price',
      );

      final item = h.state.db.items['IT-NEG']!;
      expect(item.costMinor, 1500000, reason: 'التكلفة 15,000.00 ل.س');
      expect(item.hasFixedPrice, isTrue);
      expect(item.effectiveSellingPriceMinor, 1200000);
      expect(item.unitMarginMinor, -300000,
          reason: 'الهامش −3,000.00 ل.س على الوحدة');
      expect(item.isNegativeMargin, isTrue,
          reason: 'الهامش السالب يظهر في بطاقة الصنف ونقطة البيع معاً '
              '(العرض الحي تثبته بوابة الواجهة)');

      // قاعدة الأفكار 12 تلتقط الصنف نفسه بالفارق نفسه.
      final insights =
          InsightsService(h.state.db, h.state.alertService).collect(
        asOf: demoAt,
      );
      final rule12 = insights.where((i) => i.rule == 12).toList();
      expect(rule12.map((i) => i.ref), contains('IT-NEG'));
      expect(
        rule12.firstWhere((i) => i.ref == 'IT-NEG').valueMinor,
        300000,
      );
      trialBalanceOf(h.state).assertBalanced();
    });
  });

  group('S5 — HR كامل: موظف ← حضور ← إجازة ← سلفة ← مسير ← قسيمة', () {
    test('كل القيود متوازنة والقسيمة مطابقة للمسيور', () {
      final manager = demoManagerSession();
      final employee = h.state.employees.first;
      final cashBefore = h.registerBalance('R-SYP');

      // الحضور: يوم كامل.
      final attendance = h.state.hrService.recordAttendance(
        session: manager,
        employeeId: employee.id,
        day: demoUtc(2026, 1, 15),
        checkInMinutes: 480,
        checkOutMinutes: 1020,
        at: demoUtc(2026, 1, 15),
      );
      expect(attendance.workedMinutes, 540);

      // الإجازة السنوية: يوم واحد من الرصيد.
      final leave = h.state.hrService.approveLeave(
        session: manager,
        employeeId: employee.id,
        from: demoUtc(2026, 2, 1),
        to: demoUtc(2026, 2, 1),
        type: LeaveType.annual,
        at: demoUtc(2026, 1, 20),
      );
      expect(leave.days, 1);

      // السلفة: 300000 بقسط واحد.
      h.state.hrService.giveAdvance(
        session: manager,
        employeeId: employee.id,
        registerId: 'R-SYP',
        amountMinor: 300000,
        memo: 'سلفة S5',
        at: demoUtc(2026, 1, 21),
        installments: 1,
      );
      expect(h.advanceOutstandingOf(employee.id), 300000);
      expect(h.registerBalance('R-SYP'), cashBefore - 300000);

      // المسير: صافي 2,000,000 − 300,000 قسط = 1,700,000 نقدي.
      final batch = h.state.hrService.runPayrollBatch(
        session: manager,
        periodMonth: DateTime.utc(2026, 1, 1),
        registerId: 'R-SYP',
        at: demoUtc(2026, 1, 31),
      );
      expect(batch.employeeCount, 1);
      expect(batch.totalAdvanceMinor, 300000);
      expect(batch.totalCashMinor, 1700000);
      expect(h.registerBalance('R-SYP'), cashBefore - 300000 - 1700000);

      // القسيمة = المسيور المخزن بنفس القيم.
      final slip = h.state.db.payrollRuns['${employee.id}:2026-01']!;
      expect(slip.netMinor, 2000000);
      expect(slip.cashPaidMinor, 1700000);
      expect(h.advanceOutstandingOf(employee.id), 0,
          reason: 'القسط الواحد سدّد السلفة كاملة');

      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });

  group('S6 — إقفال نوفمبر: بيع نوفمبر يفشل وبيع ديسمبر ينجح', () {
    test('PeriodClosedException على نوفمبر ونجاح كامل في ديسمبر', () {
      final manager = demoManagerSession();
      final invoicesBefore = salesInvoicesCount(h.state);

      // حركة نوفمبر أولاً — الإقفال على فترة بلا حركة مرفوض سلوكاً موثقاً.
      final novSale = h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 11, 5),
      );
      expect(novSale.totalMinor, 2000);

      // إقفال نوفمبر بعد حركتها.
      h.state.close.closePeriod(
        session: manager,
        periodKey: '2026-11',
        at: demoUtc(2026, 12, 1),
      );

      // بيع نوفمبر: مرفوض حصراً بالمُقفِل (قرار 7.3.0+77).
      expect(
        () => h.state.sales.sellCash(
            session: manager,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoUtc(2026, 11, 20)),
        throwsA(isA<PeriodClosedException>()
            .having((e) => e.period, 'period', '2026-11')),
      );
      expect(salesInvoicesCount(h.state), invoicesBefore + 1,
          reason: 'فاتورة ما قبل الإقفال باقية ولا فاتورة نوفمبر جديدة بعد '
              'الإقفال');

      // بيع ديسمبر: ينجح كاملاً بقيد متوازن.
      final dec = h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D2', qty: 3, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 12, 5),
      );
      expect(dec.totalMinor, 4500);
      expect(salesInvoicesCount(h.state), invoicesBefore + 2);
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });

  group('S7 — أربعة أدوار تعمل بالتوازي في خط زمني متداخل', () {
    test('مدير ومحاسب وكاشير وأمين مخزن: كل الأحداث في AuditLog بسلسلة سليمة',
        () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();
      final cashier = demoCashierSession();

      // تداخل حقيقي: بيع الكاشير يقع بين خطوات دورة الشراء نفسها —
      // محاكاة التوازي على خط زمني واحد متداخل.
      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D2', qty: 10, unitCostMinor: 700)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 10),
      );
      final saleDuringFlow = h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D3', qty: 1, unitPriceMinor: 2000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 10),
      );
      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoUtc(2026, 1, 10));
      final sale2 = h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1600)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 11),
      );
      h.state.purchases
          .receiveGoods(session: wh, poId: po.id, at: demoUtc(2026, 1, 11));
      final si = h.state.purchases.createSupplierInvoice(
          session: accountant, poId: po.id, at: demoUtc(2026, 1, 12));
      h.state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        at: demoUtc(2026, 1, 12),
      );
      expect(saleDuringFlow.totalMinor, 2000);
      expect(sale2.totalMinor, 1600);

      // كل الأحداث في سجل التدقيق بالفاعلين الحقيقيين الأربعة،
      // والترقيم متصل والسلسلة سليمة بعد التداخل كله.
      final actors = h.state.db.audit.rows.map((r) => r.actor).toSet();
      expect(
          actors,
          containsAll([
            wh.userId,
            manager.userId,
            accountant.userId,
            cashier.userId,
          ]));
      for (var i = 0; i < h.state.db.audit.rows.length; i++) {
        expect(h.state.db.audit.rows[i].seq, i + 1);
      }
      expect(h.state.db.audit.verify(), isTrue);
      trialBalanceOf(h.state).assertBalanced();
    });
  });

  group('S8 — Red Team: كل الهجمات تُرفض', () {
    test('بيع سالب مرفوض وتعديل المرحّل مستحيل والكاشير بلا أرباح', () {
      final manager = demoManagerSession();
      final cashier = demoCashierSession();

      // هجوم 1: بيع بمبلغ سالب — رفض قبل أي كتابة.
      final invoicesBefore = salesInvoicesCount(h.state);
      final auditBefore = h.state.db.audit.length;
      expect(
        () => h.state.sales.sellCash(
            session: cashier,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: -900)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );

      // هجوم 2: تعديل قيد مُرحَّل — بوابة العكس ترفض رسالة عربية موثقة
      // («استخدم عكس المستند بدلاً من التعديل») ولا يوجد أي مسار تعديل.
      final invoice = h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1200)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(h.state.reversals.isPosted(invoice.id), isTrue,
          reason: 'الفاتورة مرحّلة بقيد فعلي');
      expect(
        () => h.state.reversals.assertEditable(
            session: manager, docId: invoice.id),
        throwsA(isA<PostedDocumentEditException>()
            .having((e) => e.toString(), 'message',
                contains('عكس المستند'))),
      );

      // هجوم 3: صلاحيات الأرباح مغلقة على الكاشير في المصفوفة — أقرب
      // تقرير مالي محصور (تقييم الموردين) يرفض دوره صراحة.
      expect(
        () => h.state.customerSupplierService
            .supplierEvaluations(session: cashier),
        throwsA(isA<PermissionDeniedException>()
            .having((e) => e.role, 'role', Role.cashier)),
      );

      // حصيلة الهجمات: لا مستند جديد من الرفوض والسلسلة سليمة
      // (بيع الهجوم 2 سليم وحده قبل محاولة التعديل).
      expect(salesInvoicesCount(h.state), invoicesBefore + 1);
      expect(h.state.db.audit.length, greaterThan(auditBefore));
      expect(h.state.db.audit.verify(), isTrue);
    });
  });
}
