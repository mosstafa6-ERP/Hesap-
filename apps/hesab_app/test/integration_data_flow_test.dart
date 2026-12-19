/// اختبار التكامل الشامل من البداية للنهاية — كل ملفات lib وكل الخدمات تعمل
/// معاً كسلسلة واحدة حقيقية: بذر → بيع نقدي → مرتجع → مشتريات ومطابقة →
/// تحويلات وباركود → عملاء وولاء → موارد بشرية → أصول → SaaS → وكيل ذكي →
/// إقفال الفترة — مع تحقق أن كل خطوة تُغذّي الشاشات عبر AppState.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:hesab_app/app_state.dart';

void main() {
  test('التدفق الشامل من البداية للنهاية — سلسلة تكامل الملفات كاملة',
      () async {
    final state = AppState();
    await state.initialize();

    // ═══ 1) البذرة: الشاشات تقرأ البيانات عبر AppState مباشرة ═══
    expect(state.registers.map((r) => r.id), containsAll(['R-SYP', 'R-USD']));
    expect(state.items.map((i) => i.id), containsAll(['IT-1', 'IT-2']));
    expect(state.fxRateUsdToSypMicro, 14500000000);

    // ═══ 2) نقطة البيع: sellCash عبر الخدمة → الفاتورة تظهر في state ═══
    final at0 = DateTime.now().toUtc();
    final invoice = state.sales.sellCash(
      session: state.session,
      items: const [(itemId: 'IT-1', qty: 5, unitPriceMinor: 1500)],
      registerId: 'R-SYP',
      branchId: 1,
      warehouseId: 1,
      at: at0,
    );
    expect(invoice.totalMinor, 7500);
    expect(state.invoices.map((i) => i.id), contains(invoice.id));
    // صندوق الليرة حصّل البيع: 500000000 + 7500.
    expect(state.db.cashRegisters['R-SYP']!.balanceMinor, 500007500);
    // المخزون خصم فوراً: 100 - 5.
    expect(state.db.items['IT-1']!.qty, 95);
    // لوحة القيادة تعكس البيع عبر dashboardKpis.
    expect(state.dashboardKpis.invoicesCount, 1);
    expect(state.dashboardKpis.salesMinor, 7500);

    // ═══ 3) المرتجعات: إرجاع سطر الفاتورة عبر returnsService ═══
    final ret = state.returnsService.createSaleReturn(
      session: state.session,
      actor: state.session.userId,
      invoiceId: invoice.id,
      lines: const [SaleReturnLineInput(lineIndex: 0, qty: 2)],
      reason: 'عيب مصنعي في الاختبار',
      at: DateTime.now().toUtc(),
      branchId: 1,
      warehouseId: 1,
    );
    expect(ret.id, isNotEmpty);
    // المخزون رجع جزئياً: 95 + 2.
    expect(state.db.items['IT-1']!.qty, 97);

    // ═══ 4) المشتريات: أمر → اعتماد → استلام → فاتورة مورد (المطابقة الثلاثية) ═══
    // دورة العمل الحقيقية (فصل الصانع عن المُقرِّر في مصفوفة RBAC):
    // أمين المخزن يُنشئ ويستلم، والمدير يعتمد، والمحاسب يُصدر فاتورة المورد.
    state.switchRole(Role.warehouseKeeper);
    final po = state.purchases.createPurchaseOrder(
      session: state.session,
      supplierId: 'SUP-1',
      items: const [(itemId: 'IT-1', qty: 5, unitCostMinor: 800)],
      currencyCode: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: DateTime.now().toUtc(),
    );
    expect(po.id, isNotEmpty);
    expect(state.purchaseOrders.map((o) => o.id), contains(po.id));

    state.switchRole(Role.manager);
    state.purchases.approvePurchaseOrder(
      session: state.session,
      poId: po.id,
      at: DateTime.now().toUtc(),
    );

    state.switchRole(Role.warehouseKeeper);
    final grn = state.purchases.receiveGoods(
      session: state.session,
      poId: po.id,
      at: DateTime.now().toUtc(),
    );
    expect(grn.grn.id, isNotEmpty);
    expect(state.goodsReceipts.map((g) => g.id), contains(grn.grn.id));
    // الاستلام رفع المخزون: 97 + 5.
    expect(state.db.items['IT-1']!.qty, 102);

    state.switchRole(Role.accountant);
    final si = state.purchases.createSupplierInvoice(
      session: state.session,
      poId: po.id,
      at: DateTime.now().toUtc(),
    );
    expect(si.totalMinor, 4000);
    expect(state.supplierInvoices.map((s) => s.id), contains(si.id));
    state.switchRole(Role.manager);

    // ═══ 5) التحويلات والباركود: تحويل يدوي + تحويل بالباركود المسجل ═══
    final t1 = state.transfers.transferStock(
      session: state.session,
      itemId: 'IT-2',
      qty: 10,
      branchId: 1,
      fromWarehouseId: 1,
      toWarehouseId: 2,
      at: DateTime.now().toUtc(),
    );
    expect(t1.id, isNotEmpty);
    expect(state.transferLog.map((t) => t.id), contains(t1.id));
    // التحويل حركة بين مستودعين: رصيد المصدر 80-10=70 والمستقبل 10،
    // والكمية الإجمالية للصنف لا تتغير بالتحويل بين المستودعات.
    expect(state.db.items['IT-2']!.qty, 80);
    expect(state.transfers.stockInWarehouse(itemId: 'IT-2', warehouseId: 1), 70);
    expect(state.transfers.stockInWarehouse(itemId: 'IT-2', warehouseId: 2), 10);

    final reg = state.runOp('barcode-register', () {
      state.transfers.registerBarcode(
        session: state.session,
        barcode: 'BC-200',
        itemId: 'IT-2',
        at: DateTime.now().toUtc(),
      );
      return 'سُجل BC-200';
    });
    expect(reg.ok, isTrue);
    expect(state.db.itemBarcodes['BC-200'], 'IT-2');

    final t2 = state.transfers.transferByBarcode(
      session: state.session,
      barcode: 'BC-200',
      qty: 5,
      branchId: 1,
      fromWarehouseId: 1,
      toWarehouseId: 2,
      at: DateTime.now().toUtc(),
    );
    expect(t2.id, isNotEmpty);
    expect(state.transfers.stockInWarehouse(itemId: 'IT-2', warehouseId: 1), 65);
    expect(state.transfers.stockInWarehouse(itemId: 'IT-2', warehouseId: 2), 15);

    // ═══ 6) العملاء + الولاء: إنشاء عميل وكشفه وكسب واستبدال نقاط ═══
    final customer = state.customersService.createCustomer(
      session: state.session,
      actor: state.session.userId,
      name: 'عميل التكامل',
      currency: 'SYP',
      creditLimitMinor: 1000000,
      phone: '0999999999',
    );
    expect(customer.id, isNotEmpty);
    expect(state.customers.map((c) => c.id), contains(customer.id));

    final statement = state.customerSupplierService.customerStatement(customer.id);
    expect(statement.openingMinor, 0);

    // فتح حساب الولاء أولاً — لا نقاط قبل حساب (بوابة _requireAccount).
    final account = state.loyalty.ensureAccount(
      session: state.session,
      customerId: customer.id,
      at: DateTime.now().toUtc(),
    );
    expect(account.customerId, customer.id);

    // ضبط قاعدة الاكتساب: نقطة لكل ألف وحدة مصغرة من فاتورة SYP.
    final rule = state.loyalty.setRule(
      session: state.session,
      currency: 'SYP',
      pointsPerThousandMinor: 100,
      at: DateTime.now().toUtc(),
    );
    expect(rule.pointsPerThousandMinor, 100);

    final earned = state.loyalty.earn(
      session: state.session,
      customerId: customer.id,
      invoiceId: invoice.id,
      currency: 'SYP',
      amountMinor: 7500,
      at: DateTime.now().toUtc(),
    );
    expect(earned.pointsDelta, greaterThan(0));

    final redeemed = state.loyalty.redeem(
      session: state.session,
      customerId: customer.id,
      points: earned.pointsDelta,
      memo: 'استبدال كامل النقاط المكتسبة',
      at: DateTime.now().toUtc(),
    );
    expect(redeemed.id, isNotEmpty);

    // ═══ 7) الموارد البشرية: موظف + حضور + إجازة ═══
    final emp = state.hrService.createEmployee(
      session: state.session,
      name: 'موظف التكامل',
      position: 'أمين صندوق',
      baseSalaryMinor: 2000000,
      currency: 'SYP',
      at: DateTime.now().toUtc(),
    );
    expect(emp.id, isNotEmpty);
    expect(state.employees.map((e) => e.id), contains(emp.id));

    final att = state.hrService.recordAttendance(
      session: state.session,
      employeeId: emp.id,
      day: DateTime.now().toUtc(),
      checkInMinutes: 480,
      checkOutMinutes: 960,
      at: DateTime.now().toUtc(),
    );
    expect(att.workedMinutes, 480);

    final leave = state.hrService.approveLeave(
      session: state.session,
      employeeId: emp.id,
      days: 2,
      unpaid: true,
      from: DateTime.now().toUtc().add(const Duration(days: 1)),
      at: DateTime.now().toUtc(),
    );
    expect(leave.days, 2);

    // ═══ 8) الأصول الثابتة: إنشاء أصل يظهر في state.fixedAssets ═══
    final asset = state.assetsService.createAsset(
      session: state.session,
      name: 'خزنة حديدية',
      // الفئة معرّف لاتيني بالحروف الصغيرة (قاعدة الخدمة الصارمة).
      category: 'general',
      costMinor: 12000000,
      usefulLifeMonths: 60,
      registerId: 'R-SYP',
      at: DateTime.now().toUtc(),
    );
    expect(asset.id, isNotEmpty);
    expect(state.fixedAssets.map((a) => a.id), contains(asset.id));

    // ═══ 9) SaaS: خطة → مستأجر → تجديد → سداد فاتورة الاشتراك ═══
    final plan = state.saas.createPlan(
      session: state.session,
      id: 'P-BASIC',
      name: 'الخطة الأساسية',
      monthlyFeeMinor: 2500000,
      currency: 'SYP',
      maxUsers: 5,
      maxInvoicesPerMonth: 100,
      at: DateTime.now().toUtc(),
    );
    expect(plan.id, 'P-BASIC');

    // مستأجر ساري (مشترك اليوم): التجديد المبكر مرفوض — قاعدة تجارية.
    final activeTenant = state.saas.subscribe(
      session: state.session,
      name: 'متجر النور',
      planId: 'P-BASIC',
      at: DateTime.now().toUtc(),
    );
    expect(activeTenant.id, isNotEmpty);
    expect(
      () => state.saas.renew(
        session: state.session,
        tenantId: activeTenant.id,
        at: DateTime.now().toUtc(),
      ),
      throwsA(isA<StateError>()),
    );

    // مستأجر انقضت فترته (بُرئ بموعد اشتراك ماضٍ): التجديد مسموح
    // ثم السداد من صندوق الليرة.
    final tenant = state.saas.subscribe(
      session: state.session,
      name: 'مطعم الأمل',
      planId: 'P-BASIC',
      at: DateTime.now().toUtc().subtract(const Duration(days: 40)),
    );
    expect(tenant.id, isNotEmpty);

    final subInvoice = state.saas.renew(
      session: state.session,
      tenantId: tenant.id,
      at: DateTime.now().toUtc(),
    );
    expect(subInvoice.amountMinor, 2500000);

    final pay = state.saas.payInvoice(
      session: state.session,
      invoiceId: subInvoice.id,
      registerId: 'R-SYP',
      at: DateTime.now().toUtc(),
    );
    expect(pay.invoiceId, subInvoice.id);

    // ═══ 10) الوكيل الذكي: أمر استعلامي حقيقي + أمر غير معروف ═══
    // «أرصدة الصناديق» أمر معترف به للقراءة فقط — يعيد النتيجة والخطوات.
    final agentResult =
        state.agent.execute(state.session, 'أرصدة الصناديق');
    expect(agentResult.ok, isTrue);
    expect(agentResult.intent, 'balances');
    expect(agentResult.message, isNotEmpty);
    expect(agentResult.steps, isNotEmpty);

    // أمر غير معروف: رفض منظمة مهذبة — لا استثناء ولا سقوط الواجهة.
    final unknown = state.agent.execute(state.session, 'مساعدة');
    expect(unknown.message, isNotEmpty);
    expect(unknown.intent, isNotEmpty);

    final agentAdvancedResult =
        state.agentAdvanced.execute(state.session, 'تقرير المبيعات');
    expect(agentAdvancedResult.message, isNotEmpty);

    // ═══ 11) سلسلة التدقيق: كل العملية السابقة سُجلت بتسلسل مفرد ═══
    final auditLength = state.db.audit.length;
    expect(auditLength, greaterThan(20));

    // ═══ 12) الإقفال آخراً: قيد متوازن للفترة الحالية ═══
    final now = DateTime.now().toUtc();
    final periodKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final closeRun = state.close.closePeriod(
      session: state.session,
      periodKey: periodKey,
      at: now,
    );
    expect(closeRun.entryId, isNotEmpty);
    // بعد الإقفال: الكتابة على الفترة المقفلة تُرفض — بوابة المرتجعات
    // هي الفرض الفعلي المعمول به في طبقة الخدمة.
    expect(
      () => state.returnsService.createSaleReturn(
        session: state.session,
        actor: state.session.userId,
        invoiceId: invoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'محاولة كتابة على فترة مقفلة',
        at: DateTime.now().toUtc(),
        branchId: 1,
        warehouseId: 1,
      ),
      throwsA(isA<Exception>()),
    );
  });
}
