/// الميزة 15 — الوكيل المالي الذكي المتقدم (بطاقة T17): أوامر مركبة
/// (سلفة موظف، كشف حساب، أعمار، تقييم موردين) + اقتراحات ذكية.
library;

import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

void main() {
  test('أمر سلفة للموظف بالاسم: يخفض الصندوق ويقيد دين الموظف عبر طبقة الخدمة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.hr.createEmployee(
        session: h.manager,
        name: 'أحمد الساعي',
        position: 'مندوب',
        baseSalaryMinor: 2000000,
        currency: 'SYP',
        at: Harness.t,
      );
    });
    final before = h.db.cashRegisters['R-SYP']!.balanceMinor;
    // المبلغ المكتوب بوحدات كبرى: 5000 → 500000 وحدة مصغرة (اتفاقية الوكيل).
    final result = h.agent2.execute(h.accountant, 'سلفة للموظف أحمد 5000');
    expect(result.ok, isTrue, reason: result.message);
    expect(result.intent, 'employee-advance');
    // الصندوق خفض بمقدار السلفة.
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, before - 500000);
    // دين الموظف من القيود حصراً.
    expect(h.hr.advanceOutstanding('EMP-000001'), 500000);
    // موظف مجهول لا يُنفَّذ له شيء.
    final unknown = h.agent2.execute(h.accountant, 'سلفة للموظف مجهول 100000');
    expect(unknown.ok, isFalse);
    expect(unknown.intent, 'employee-advance');
    // سقف السلفة (ثلاثة أضعاف الراتب) يرفض عبر الخدمة: 70000 كبرى → 7000000 مصغر > 6000000.
    final over = h.agent2.execute(h.accountant, 'سلفة للموظف أحمد 70000');
    expect(over.ok, isFalse);
    expect(over.message, contains('الحد الأقصى'));
  });

  test('كشف حساب العميل بالاسم من القيود بعد بيع آجل + رفض المجهول', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون الوكيل',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 2500)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    final result = h.agent2.execute(h.accountant, 'كشف حساب العميل زبون الوكيل');
    expect(result.ok, isTrue, reason: result.message);
    expect(result.intent, 'customer-statement');
    expect(result.message, contains('CUST-000001'));
    expect(result.message, contains('25000'));
    // المجهول يرفض بلا أي أثر.
    final unknown = h.agent2.execute(h.accountant, 'كشف حساب العميل غير موجود');
    expect(unknown.ok, isFalse);
    expect(h.db.audit.verify(), isTrue);
  });

  test('أعمار الذمم من الوكيل: دلالة متأخرة تظهر برسالة منظمة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون متأخر',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 2000)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t.subtract(const Duration(days: 75)),
      );
    });
    final result = h.agent2.execute(h.accountant, 'أعمار الذمم');
    expect(result.ok, isTrue, reason: result.message);
    expect(result.intent, 'aging-report');
    expect(result.message, contains('زبون متأخر'));
    expect(result.message, contains('20000'));
  });

  test('تقييم الموردين من الوكيل بصلاحية manageSuppliers وحجب الكاشير', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      final po = h.purchases.createPurchaseOrder(
        session: h.warehouseKeeper,
        supplierId: 'SUP-Z',
        items: [(itemId: 'IT-1', qty: 10, unitCostMinor: 1000)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.purchases.approvePurchaseOrder(session: h.manager, poId: po.id, at: Harness.t);
      h.purchases.receiveGoods(session: h.warehouseKeeper, poId: po.id, at: Harness.t);
      h.purchases.createSupplierInvoice(session: h.accountant, poId: po.id, at: Harness.t);
    });
    final result = h.agent2.execute(h.accountant, 'تقييم الموردين');
    expect(result.ok, isTrue, reason: result.message);
    expect(result.intent, 'supplier-evaluations');
    expect(result.message, contains('SUP-Z'));
    expect(result.message, contains('مستحق 10000'));
    // الكاشير محجوب (manageSuppliers للمحاسب والمدير حصراً).
    final denied = h.agent2.execute(h.cashier, 'تقييم الموردين');
    expect(denied.ok, isFalse);
    expect(denied.intent, 'denied');
  });

  test('الاقتراحات الذكية: رصيد منخفض وهامش سالب وسلفة قائمة وذمة متأخرة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      // رصيد منخفض: صندوق دولار الافتراضي 200000 مقابل ليرة 500000000.
      h.products.addProduct(
        session: h.warehouseKeeper,
        id: 'IT-LOSS',
        name: 'منتج خاسر',
        fixedSalePriceMinor: 500,
        variableCostMinor: 900,
        currency: 'SYP',
        at: Harness.t,
      );
      h.hr.createEmployee(
        session: h.manager,
        name: 'موظف سلف',
        position: 'بائع',
        baseSalaryMinor: 2000000,
        currency: 'SYP',
        at: Harness.t,
      );
      h.hr.giveAdvance(
        session: h.accountant,
        employeeId: 'EMP-000001',
        registerId: 'R-SYP',
        amountMinor: 300000,
        memo: 'سلفة للاختبار',
        at: Harness.t,
      );
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون اقتراحات',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 5, unitPriceMinor: 2000)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t.subtract(const Duration(days: 100)),
      );
    });
    final list = h.agent2.suggestions();
    final joined = list.join('\n');
    expect(list, isNotEmpty);
    // رصيد الدولار منخفض مقابل الليرة (أقل من 20%).
    expect(joined, contains('منخفض'));
    // هامش سالب للمنتج الجديد.
    expect(joined, contains('سالب الهامش'));
    // سلفة الموظف قائمة.
    expect(joined, contains('سلفة'));
    // ذمة متأخرة فوق 60 يوماً.
    expect(joined, contains('متأخرة'));
    // أمر الاقتراحات عبر الدردشة يعمل أيضاً.
    final result = h.agent2.execute(h.manager, 'اقتراحات');
    expect(result.ok, isTrue);
    expect(result.intent, 'suggestions');
    // أمر مجهول لا يُنفَّذ ولا يلمس شيئاً.
    final unknown = h.agent2.execute(h.manager, 'افعل شيء غامض');
    expect(unknown.ok, isFalse);
    expect(unknown.intent, 'unknown');
    expect(h.db.audit.verify(), isTrue);
  });
}
