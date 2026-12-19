/// بوابة ترتيب أوامر المراحل — من البداية للنهاية لكل مرحلة حسب دورة
/// العمل الحقيقية: نقطة البيع (نقدي/آجل/مختلط) ← المرتجعات (ورود نقدية
/// مكتملة) ← دورة الآجل الكاملة (تحصيل لاحق يغلق الذمة) ← أعمار الذمم
/// بعد المرتجعات ← انضمام المعاملات المتداخلة (ذرّية النقرة الواحدة).
///
/// كل اختبار يثبت أن الترتيب التالي محفوظ: **الرفض قبل الكتابة، والقيد
/// متوازن بعد كل خطوة، والدورة تُغلق من الطرفين بلا ذمة معلقة**.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:hesab_app/app_state.dart';

void main() {
  Future<AppState> boot() async {
    final state = AppState();
    await state.initialize();
    return state;
  }

  test('الإقلاع: الخطوات بالترتيب المسمّى تنتهي بالجاهزية', () async {
    final state = await boot();
    expect(state.ready, isTrue);
    expect(state.bootError, isNull);
    expect(state.bootStep, 'اكتمل التهيئة');
    // البذرة بالترتيب: الصناديق ثم سعر الصرف ثم الأصناف ثم الباركود.
    expect(state.db.cashRegisters['R-SYP'], isNotNull);
    expect(state.db.cashRegisters['R-USD'], isNotNull);
    expect(state.db.itemBarcodes['BC-100'], 'IT-1');
  });

  test('نقطة البيع — الدفع المختلط: الدفعة النقدية على ذمة العميل لا capital-deposit',
      () async {
    final state = await boot();
    final customer = state.customersService.createCustomer(
      session: state.session,
      actor: state.session.userId,
      name: 'عميل مختلط',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    final at = DateTime.now().toUtc();
    final total = 10 * 1500; // 15000
    final cashPortion = 5000;
    final beforeRegister = state.db.cashRegisters['R-SYP']!.balanceMinor;

    // نفس ترتيب شاشة نقطة البيع داخل runOp: إيداع على الذمة ثم فاتورة آجلة.
    final result = state.runOp('pos-cart-pay', () {
      state.cash.deposit(
        session: state.session,
        registerId: 'R-SYP',
        amountMinor: cashPortion,
        memo: 'دفعة نقدية عند بيع آجل — العميل ${customer.id}',
        at: at,
        account: 'accounts-receivable-${customer.id}',
      );
      final invoice = state.sales.sellCredit(
        session: state.session,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        customerId: customer.id,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      return 'فاتورة ${invoice.id}';
    });

    expect(result.ok, isTrue, reason: result.message);
    // الذمة الصافية = الإجمالي − المحصّل الآن حصراً (لا مضاعفة).
    expect(
      state.customersService.outstandingOf(customer.id),
      total - cashPortion,
    );
    // الصندوق زاد بالجزء النقدي فقط.
    expect(
      state.db.cashRegisters['R-SYP']!.balanceMinor,
      beforeRegister + cashPortion,
    );
    // لا أثر على capital-deposit من الدفعة المختلطة.
    expect(
      TrialBalance.of(state.db.journalEntries).balanceOf('capital-deposit'),
      0,
    );
    // الميزان الشامل متوازن بعد الدورة.
    TrialBalance.of(state.db.journalEntries).assertBalanced();
    // أعمار الذمم لا ترمي ومجموع دلالاتها = الذمة.
    final aging = state.customerSupplierService
        .agingReport(asOf: DateTime.now().toUtc());
    final row = aging.rows.singleWhere((r) => r.customerId == customer.id);
    expect(row.totalOutstandingMinor, total - cashPortion);
    expect(row.bucketedTotalMinor, row.totalOutstandingMinor);
  });

  test('المرتجعات — الزبون العابر: المرتجع ثم الرد النقدي يصفّي مردود الزبون العابر',
      () async {
    final state = await boot();
    final at = DateTime.now().toUtc();
    final invoice = state.sales.sellCash(
      session: state.session,
      items: [(itemId: 'IT-1', qty: 4, unitPriceMinor: 1500)],
      registerId: 'R-SYP',
      branchId: 1,
      warehouseId: 1,
      at: at,
    );
    final beforeRefund = state.db.cashRegisters['R-SYP']!.balanceMinor;

    // نفس ترتيب شاشة نقطة البيع: مرتجع ثم رد نقدي من الصندوق المُحصِّل.
    final result = state.runOp('pos-refund', () {
      final ret = state.returnsService.createSaleReturn(
        session: state.session,
        actor: state.session.userId,
        invoiceId: invoice.id,
        lines: [SaleReturnLineInput(lineIndex: 0, qty: 2)],
        reason: 'مرتجع من نقطة البيع',
        at: DateTime.now().toUtc(),
        branchId: 1,
        warehouseId: 1,
      );
      final original = state.db.salesInvoices[invoice.id]!;
      if (original.status == SalesInvoiceStatus.paid &&
          original.registerId != null) {
        state.cash.withdraw(
          session: state.session,
          registerId: original.registerId!,
          amountMinor: ret.totalReceivableMinor,
          memo: 'رد نقدي لمرتجع ${ret.id} على فاتورة ${original.id}',
          at: DateTime.now().toUtc(),
          account: 'walkin_returns_payable',
        );
      }
      return 'تم المرتجع ${ret.id}';
    });

    expect(result.ok, isTrue, reason: result.message);
    // التزام مردود الزبون العابر صفّر بالكامل — لا ذمة معلقة.
    expect(
      TrialBalance.of(state.db.journalEntries)
          .balanceOf('walkin_returns_payable'),
      0,
    );
    // الصندوق ردّ قيمة المرتجع فعلياً.
    expect(
      state.db.cashRegisters['R-SYP']!.balanceMinor,
      beforeRefund - 2 * 1500,
    );
    // المخزون رجع الكمية المرتجعة.
    expect(state.db.items['IT-1']!.qty, 98);
    TrialBalance.of(state.db.journalEntries).assertBalanced();
  });

  test('المرتجعات — فاتورة آجلة: لا رد نقدي والذمة تنخفض بقيد المرتجع', () async {
    final state = await boot();
    final customer = state.customersService.createCustomer(
      session: state.session,
      actor: state.session.userId,
      name: 'عميل مرتجع آجل',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    final invoice = state.sales.sellCredit(
      session: state.session,
      items: [(itemId: 'IT-1', qty: 6, unitPriceMinor: 1500)],
      customerId: customer.id,
      branchId: 1,
      warehouseId: 1,
      at: DateTime.now().toUtc(),
    );
    final registerBefore = state.db.cashRegisters['R-SYP']!.balanceMinor;

    state.returnsService.createSaleReturn(
      session: state.session,
      actor: state.session.userId,
      invoiceId: invoice.id,
      lines: [SaleReturnLineInput(lineIndex: 0, qty: 1)],
      reason: 'مرتجع آجل',
      at: DateTime.now().toUtc(),
      branchId: 1,
      warehouseId: 1,
    );

    // الذمة = الإجمالي − قيمة المرتجع، والصندوق لم يمس.
    expect(
      state.customersService.outstandingOf(customer.id),
      invoice.totalMinor - 1500,
    );
    expect(state.db.cashRegisters['R-SYP']!.balanceMinor, registerBefore);
    TrialBalance.of(state.db.journalEntries).assertBalanced();
  });

  test('دورة الآجل الكاملة: بيع آجل ← تحصيل لاحق من شاشة الفواتير ← ذمة صفرية',
      () async {
    final state = await boot();
    final customer = state.customersService.createCustomer(
      session: state.session,
      actor: state.session.userId,
      name: 'عميل دورة كاملة',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    final invoice = state.sales.sellCredit(
      session: state.session,
      items: [(itemId: 'IT-2', qty: 10, unitPriceMinor: 1200)],
      customerId: customer.id,
      branchId: 1,
      warehouseId: 1,
      at: DateTime.now().toUtc(),
    );
    expect(invoice.status, SalesInvoiceStatus.credit);
    final before = state.db.cashRegisters['R-SYP']!.balanceMinor;

    // نفس نداء زر «تحصيل» في شاشة الفواتير داخل runOp.
    final result = state.runOp('settle-credit-invoice', () {
      final paid = state.sales.paySalesInvoice(
        session: state.session,
        invoiceId: invoice.id,
        registerId: 'R-SYP',
        at: DateTime.now().toUtc(),
      );
      return 'حُصّلت ${paid.id}';
    });

    expect(result.ok, isTrue, reason: result.message);
    final paid = state.db.salesInvoices[invoice.id]!;
    expect(paid.status, SalesInvoiceStatus.paid);
    expect(paid.remainingMinor, 0);
    expect(state.customersService.outstandingOf(customer.id), 0);
    expect(
      state.db.cashRegisters['R-SYP']!.balanceMinor,
      before + invoice.totalMinor,
    );
    TrialBalance.of(state.db.journalEntries).assertBalanced();
  });

  test('أعمار الذمم بعد مرتجع جزئي على فاتورة آجلة: لا انفصام والمجموع = الذمة',
      () async {
    final state = await boot();
    final customer = state.customersService.createCustomer(
      session: state.session,
      actor: state.session.userId,
      name: 'عميل أعمار',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    final invoice = state.sales.sellCredit(
      session: state.session,
      items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 2000)],
      customerId: customer.id,
      branchId: 1,
      warehouseId: 1,
      at: DateTime.now().toUtc(),
    );
    state.returnsService.createSaleReturn(
      session: state.session,
      actor: state.session.userId,
      invoiceId: invoice.id,
      lines: [SaleReturnLineInput(lineIndex: 0, qty: 3)],
      reason: 'مرتجع يخفض الذمة دون مسّ الفاتورة',
      at: DateTime.now().toUtc(),
      branchId: 1,
      warehouseId: 1,
    );

    // قبل الإصلاح كان هذا يرمي «انفصام» — الآن تقرير سليم حتماً.
    final aging = state.customerSupplierService
        .agingReport(asOf: DateTime.now().toUtc());
    final row = aging.rows.singleWhere((r) => r.customerId == customer.id);
    final expectedOutstanding = 7 * 2000;
    expect(row.totalOutstandingMinor, expectedOutstanding);
    expect(row.bucketedTotalMinor, expectedOutstanding);
  });

  test('انضمام المعاملات المتداخلة — فشل بعد نجاح داخلي يتراجع عن كل شيء',
      () async {
    final state = await boot();
    final auditBefore = state.db.audit.length;
    final registerBefore = state.db.cashRegisters['R-SYP']!.balanceMinor;
    final itemBefore = state.db.items['IT-1']!.qty;

    // نفس نمط runOp: خدمة تنجح داخل الغلاف (إيداع بمعاملتها الداخلية
    // المنضمة) ثم خدمة تفشل (مخزون ناقص) — التراجع عن الإيداع أيضاً.
    final result = state.runOp('composite-fail', () {
      state.cash.deposit(
        session: state.session,
        registerId: 'R-SYP',
        amountMinor: 7777,
        memo: 'إيداع يتراجع',
        at: DateTime.now().toUtc(),
      );
      state.sales.sellCash(
        session: state.session,
        items: [(itemId: 'IT-1', qty: 999999, unitPriceMinor: 100)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      return 'لا يصل هنا';
    });

    expect(result.ok, isFalse);
    expect(state.db.cashRegisters['R-SYP']!.balanceMinor, registerBefore);
    expect(state.db.items['IT-1']!.qty, itemBefore);
    expect(state.db.audit.length, auditBefore);
  });

  test('انضمام المعاملات — فشل خدمة داخلية داخل غلاف يتراجع عن كل الغلاف',
      () async {
    final state = await boot();
    final customer = state.customersService.createCustomer(
      session: state.session,
      actor: state.session.userId,
      name: 'عميل مرتجع فاشل',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    final invoice = state.sales.sellCredit(
      session: state.session,
      items: [(itemId: 'IT-1', qty: 2, unitPriceMinor: 1000)],
      customerId: customer.id,
      branchId: 1,
      warehouseId: 1,
      at: DateTime.now().toUtc(),
    );
    final returnsBefore = state.db.saleReturns.length;
    // أساس التدقيق يُقاس بعد تجهيز الفاتورة وحصراً قبل الغلاف الفاشل.
    final auditBefore = state.db.audit.length;

    // مرتجع بكمية تتجاوز المباع داخل الغلاف: كل المرتجع يتراجع.
    final result = state.runOp('refund-fail', () {
      state.returnsService.createSaleReturn(
        session: state.session,
        actor: state.session.userId,
        invoiceId: invoice.id,
        lines: [SaleReturnLineInput(lineIndex: 0, qty: 999)],
        reason: 'كمية خاطئة',
        at: DateTime.now().toUtc(),
        branchId: 1,
        warehouseId: 1,
      );
      return 'لا يصل هنا';
    });

    expect(result.ok, isFalse);
    expect(state.db.saleReturns.length, returnsBefore);
    expect(state.db.items['IT-1']!.qty, 98);
    expect(state.db.audit.length, auditBefore);
    TrialBalance.of(state.db.journalEntries).assertBalanced();
  });

  test('العمليات المستقلة تبقى مستقلة — نجاح يبقى بعد فشل لاحق منفصل', () async {
    final state = await boot();
    final registerBefore = state.db.cashRegisters['R-SYP']!.balanceMinor;

    // عملية مستقلة ناجحة.
    final ok = state.runOp('standalone-deposit', () {
      state.cash.deposit(
        session: state.session,
        registerId: 'R-SYP',
        amountMinor: 5000,
        memo: 'إيداع مستقل',
        at: DateTime.now().toUtc(),
      );
      return 'تم';
    });
    expect(ok.ok, isTrue);
    expect(
      state.db.cashRegisters['R-SYP']!.balanceMinor,
      registerBefore + 5000,
    );

    // عملية مستقلة فاشلة لا تمس الناجحة.
    final fail = state.runOp('standalone-withdraw-fail', () {
      state.cash.withdraw(
        session: state.session,
        registerId: 'R-SYP',
        amountMinor: 999999999,
        memo: 'سحب مستحيل',
        at: DateTime.now().toUtc(),
      );
      return 'لا يصل هنا';
    });
    expect(fail.ok, isFalse);
    expect(
      state.db.cashRegisters['R-SYP']!.balanceMinor,
      registerBefore + 5000,
    );
  });
}
