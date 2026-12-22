/// الطبقة 2 — التكامل مع المخزون والصناديق (Inventory & Cash Integration).
///
/// بعد كل عملية مالية: المخزون والصندوق والذمم تتحرك بالدقة الحرفية
/// والقيد متوازن وميزان المراجعة كله متوازن. ملاحظة موثقة (1): مرتجع البيع
/// على فاتورة نقدي لزبون عابر يكتب قيداً محاسبياً على حساب «مردود الزبون
/// العابر» بلا حركة صندوق — سلوك فعلي يُثبَّت كما هو. ملاحظة موثقة (2):
/// حساب سلفة الموظف `employee-advance-<id>` غير مصنّف في مُصنِّف قوائم T11
/// فيمنع إصدار الميزانية بعد أي سلفة برفض عربي صريح — سلوك قائم يُوثَّق
/// هنا ولا يُغيَّر بلا قرار، لذا سيناريو الميزانية بلا سلفة حصراً.
/// ملاحظة موثقة (3): الميزانية تُفحص قبل أي إقفال فترة (حساب pnl-summary
/// بعد الإقفال غير مصنّف كذلك — سلوك موثق لا يُلمس).
library;

import 'package:flutter_test/flutter_test.dart';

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

  group('البيع — المخزون والصندوق والذمم تتحرك معاً بالدقة الحرفية', () {
    test('بيع نقدي: المخزون ينقص والصندوق يزيد والقيد متوازن', () {
      final session = demoManagerSession();
      final qtyBefore = h.itemQty('IT-D1');
      final cashBefore = h.registerBalance('R-SYP');

      final invoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 4, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );

      expect(h.itemQty('IT-D1'), qtyBefore - 4);
      expect(h.registerBalance('R-SYP'), cashBefore + invoice.totalMinor);
      final tb = trialBalanceOf(h.state);
      tb.assertBalanced();
      expect(tb.balanceOf('cash-SYP-R-SYP'), cashBefore + invoice.totalMinor);
    });

    test('بيع آجل: الذمم المدينة تزيد والصندوق لا يتحرك ولا نقطة', () {
      final session = demoManagerSession();
      final customer = h.state.customers.first;
      final cashBefore = h.registerBalance('R-SYP');

      final invoice = h.state.sales.sellCredit(
        session: session,
        items: const [(itemId: 'IT-D2', qty: 2, unitPriceMinor: 2500)],
        customerId: customer.id,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );

      expect(h.registerBalance('R-SYP'), cashBefore);
      final tb = trialBalanceOf(h.state);
      tb.assertBalanced();
      expect(tb.balanceOf('accounts-receivable-${customer.id}'), 5000);
      // التحصيل اللاحق يغلق الذمة ويدخل الصندوق.
      h.state.sales.paySalesInvoice(
        session: session,
        invoiceId: invoice.id,
        registerId: 'R-SYP',
        at: demoAt,
      );
      final tbAfter = trialBalanceOf(h.state);
      tbAfter.assertBalanced();
      expect(tbAfter.balanceOf('accounts-receivable-${customer.id}'), 0);
      expect(h.registerBalance('R-SYP'), cashBefore + 5000);
    });
  });

  group('المرتجع — المخزون يعيد والقيد العكسي متوازن بلا حركة صندوق', () {
    test('مرتجع زبون عابر: المخزون يزيد والصندوق كما هو ومردود عابر يُفتح',
        () {
      final session = demoManagerSession();
      final invoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 5, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final qtyAfterSale = h.itemQty('IT-D1');
      final cashAfterSale = h.registerBalance('R-SYP');

      final ret = h.state.returnsService.createSaleReturn(
        session: session,
        actor: session.userId,
        invoiceId: invoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 2)],
        reason: 'مرتجع زبون عابر تجريبي',
        at: demoAt,
        branchId: 1,
        warehouseId: 1,
      );

      // المخزون رجع والتكلفة الحالية لم تتغير (د5 — سعر الاستلام الأصلي).
      expect(h.itemQty('IT-D1'), qtyAfterSale + 2);
      expect(h.registerBalance('R-SYP'), cashAfterSale,
          reason: 'مرتجع البيع قيد محاسبي — لا حركة صندوق (سلوك موثق)');
      final tb = trialBalanceOf(h.state);
      tb.assertBalanced();
      expect(tb.balanceOf('walkin_returns_payable'), -ret.totalReceivableMinor,
          reason: 'مردود الزبون العابر دائن بقيمة المرتجع');
    });
  });

  group('المشتريات — WAC يتحدث والذمم الدائنة تتقلص بالسداد', () {
    test('دورة كاملة: استلام يرفع المخزون ويسدد يصفّر دائن المورد', () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();

      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 100, unitCostMinor: 1000)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoAt);
      // قبل الاستلام: 50 وحدة بتكلفة 500 — بعده: المتوسط المرجح (د3).
      final qtyBeforeReceive = h.itemQty('IT-D1');
      final costBeforeReceive =
          h.state.db.items['IT-D1']!.costMinor;
      h.state.purchases.receiveGoods(session: wh, poId: po.id, at: demoAt);

      final qtyAfterReceive = h.itemQty('IT-D1');
      final costAfterReceive =
          h.state.db.items['IT-D1']!.costMinor;
      expect(qtyAfterReceive, qtyBeforeReceive + 100);
      // د3: (50×500 + 100×1000) ÷ 150 = 834 (نصف وحدة أو أكثر لأعلى).
      final expectedWac =
          InventoryService.weightedAverageCostMinor(
        currentQty: qtyBeforeReceive,
        currentCostMinor: costBeforeReceive,
        incomingQty: 100,
        incomingUnitCostMinor: 1000,
      );
      expect(costAfterReceive, expectedWac);

      final tbAfterReceive = trialBalanceOf(h.state);
      tbAfterReceive.assertBalanced();
      expect(tbAfterReceive.balanceOf('accounts-payable-$kDemoSupplierId'), 0,
          reason: 'بعد الاستلام الالتزام GRNI لا دائن مورد بعد');
      expect(tbAfterReceive.balanceOf('goods-received-not-invoiced'),
          -100000, reason: 'GRNI دائن بقيمة المستلَم 100×1000');

      final si = h.state.purchases
          .createSupplierInvoice(session: accountant, poId: po.id, at: demoAt);
      final cashBeforePay = h.registerBalance('R-SYP');
      h.state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        at: demoAt,
      );
      final tbAfterPay = trialBalanceOf(h.state);
      tbAfterPay.assertBalanced();
      expect(tbAfterPay.balanceOf('accounts-payable-$kDemoSupplierId'), 0,
          reason: 'السداد يصفّر دائن المورد');
      expect(tbAfterPay.balanceOf('goods-received-not-invoiced'), 0,
          reason: 'الترحيل من GRNI إلى دائن المورد ثم السداد يصفّر الحسابين');
      expect(h.registerBalance('R-SYP'), cashBeforePay - si.totalMinor);
    });
  });

  group('السلفة والمسير — الصندوق وأرصدة الموظفين تتحرك بالدقة الحرفية', () {
    test('سلفة ثم مسير يخصم القسط: أرصدة مطابقة حسابياً للأعداد الصحيحة',
        () {
      final manager = demoManagerSession();
      final employee = h.state.employees.first;
      final cashBefore = h.registerBalance('R-SYP');

      h.state.hrService.giveAdvance(
        session: manager,
        employeeId: employee.id,
        registerId: 'R-SYP',
        amountMinor: 500000,
        memo: 'سلفة تكامل بقسطين',
        at: demoAt,
        installments: 2,
      );
      expect(h.advanceOutstandingOf(employee.id), 500000);
      expect(h.registerBalance('R-SYP'), cashBefore - 500000);

      final payroll = h.state.hrService.runPayroll(
        session: manager,
        employeeId: employee.id,
        periodMonth: DateTime.utc(2026, 1, 1),
        registerId: 'R-SYP',
        at: demoAt,
      );
      // القسط الشهري = 500000 ÷ 2 = 250000 بالنصف لأعلى (د2).
      expect(payroll.advanceDeductionMinor, 250000);
      expect(payroll.netMinor, 2000000);
      expect(payroll.cashPaidMinor, 1750000);
      expect(h.advanceOutstandingOf(employee.id), 250000);
      expect(h.registerBalance('R-SYP'), cashBefore - 500000 - 1750000);

      final tb = trialBalanceOf(h.state);
      tb.assertBalanced();
      expect(tb.balanceOf('expense-salary'), 2000000);
    });
  });

  group('القوائم المشتقة — القيود حصراً مصدر الحقيقة (د10)', () {
    test('قائمة الدخل: الإيراد − التكلفة = مجمل الربح بالأرقام الدقيقة',
        () {
      final session = demoManagerSession();
      // بيع 5 وحدات بسعر 1500 بتكلفة لقطة 500 → إيراد 7500 وتكلفة 2500.
      h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 5, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final income = IncomeStatement.of(h.state.db.journalEntries);
      expect(income.revenueMinor, 7500);
      expect(income.cogsMinor, 2500);
      expect(income.grossProfitMinor, 5000);
      expect(income.netProfitMinor, 5000);
    });

    test('الميزانية العمومية متوازنة بعد دورة كاملة قبل أي إقفال فترة',
        () {
      final session = demoManagerSession();
      h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final wh = demoStorekeeperSession();
      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D2', qty: 10, unitCostMinor: 800)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.purchases.approvePurchaseOrder(
          session: session, poId: po.id, at: demoAt);
      h.state.purchases.receiveGoods(session: wh, poId: po.id, at: demoAt);

      // بلا سلفة هنا حصراً — حساب السلفة غير مصنّف في مُصنِّف القوائم
      // (الملاحظة الموثقة 2 أعلاه) والرفض العربي الصريح سلوك قائم.
      final sheet = BalanceSheet.of(h.state.db.journalEntries,
          asOf: demoUtc(2026, 1, 31));
      expect(sheet.isBalanced, isTrue,
          reason: 'الأصول = الالتزامات + حقوق الملكية بعد دورة كاملة');
      expect(sheet.totalAssetsMinor,
          sheet.totalLiabilitiesMinor + sheet.equityMinor);
      h.expectBalanced();
      h.expectAuditVerified();
    });
  });
}
