/// الميزة 12 — العملاء والموردون المتقدم (بطاقة T14): كشف الحساب من القيود،
/// أعمار الذمم، الإشعار الدائن، وتقييم الموردين.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

/// بذرة دورة شراء كاملة لمورد: أمر → اعتماد → استلام → فاتورة → سداد جزئي.
String _seedPurchaseCycle(Harness h, String supplierId) {
  var poId = '';
  var invoiceId = '';
  h.db.run('p2p-$supplierId', (db) {
    final po = h.purchases.createPurchaseOrder(
      session: h.warehouseKeeper,
      supplierId: supplierId,
      items: [(itemId: 'IT-1', qty: 40, unitCostMinor: 1000)],
      currencyCode: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: Harness.t,
    );
    poId = po.id;
    h.purchases.approvePurchaseOrder(session: h.manager, poId: poId, at: Harness.t);
    h.purchases.receiveGoods(session: h.warehouseKeeper, poId: poId, at: Harness.t);
    final invoice = h.purchases.createSupplierInvoice(
      session: h.accountant,
      poId: poId,
      at: Harness.t,
    );
    invoiceId = invoice.id;
    h.cash.deposit(
      session: h.manager,
      registerId: 'R-SYP',
      amountMinor: 4000000,
      memo: 'تمويل سداد المورد',
      at: Harness.t,
    );
    h.purchases.paySupplierInvoice(
      session: h.accountant,
      invoiceId: invoiceId,
      registerId: 'R-SYP',
      at: Harness.t,
    );
  });
  return poId;
}

void main() {
  test('كشف حساب العميل من القيود: بيع آجل + إشعار دائن برصيد جاري', () {
    final h = Harness()..seedRegisters();
    h.db.run('cust', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون التجربة',
        currency: 'SYP',
        creditLimitMinor: 1000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 20, unitPriceMinor: 2500)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.customerSupplier.issueCustomerCreditNote(
        session: h.accountant,
        customerId: 'CUST-000001',
        amountMinor: 10000,
        reason: 'خصم جودة موثق',
        at: Harness.t,
      );
    });

    final st = h.db.run('stmt', (_) {
      final svc = CustomerSupplierService(h.db);
      return svc.customerStatement('CUST-000001');
    });
    // الأسطر: بيع آجل (مدين) + إشعار دائن (دائن).
    expect(st.rows.length, 2);
    expect(st.rows.first.debitMinor, 50000);
    expect(st.rows.first.docType, 'credit-sale');
    // الإغلاق = الذمة القائمة من القيود: 50000 − 10000 = 40000.
    expect(st.closingMinor, 40000);
    // الرصيد الجاري للسطر الأخير = الإغلاق.
    expect(st.rows.last.runningMinor, st.closingMinor);

    // نطاق زمني بعد كل شيء: الافتتاحي يحمل الرصيد كاملاً (40000).
    final later = Harness.t.add(const Duration(hours: 1));
    final win = h.db.run('stmt-win', (_) {
      final svc = CustomerSupplierService(h.db);
      return svc.customerStatement('CUST-000001', from: later);
    });
    expect(win.openingMinor, 40000);
    expect(win.rows, isEmpty);
    expect(win.closingMinor, 40000);
    // رف عميل مجهول.
    expect(
      () => h.db.run('stmt-unknown', (_) {
        final svc = CustomerSupplierService(h.db);
        return svc.customerStatement('CUST-NOPE');
      }),
      throwsA(isA<CustomerNotFoundException>()),
    );
  });

  test('أعمار الذمم: توزيع الفواتير الآجلة على الدلالات مع انسجام مع القيود', () {
    final h = Harness()..seedRegisters();
    h.db.run('aging-setup', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون أعمار',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون حديث',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      // فاتورة عمرها 45 يوماً → دلالة 31–60.
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 2000)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t.subtract(const Duration(days: 45)),
      );
      // فاتورة عمرها 10 أيام → دلالة الحالية.
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 5, unitPriceMinor: 2000)],
        customerId: 'CUST-000002',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t.subtract(const Duration(days: 10)),
      );
    });

    final report = h.db.run('aging', (_) {
      final svc = CustomerSupplierService(h.db);
      return svc.agingReport(asOf: Harness.t);
    });
    expect(report.rows.length, 2);
    final older = report.rows.firstWhere((r) => r.customerId == 'CUST-000001');
    expect(older.bucketsMinor[AgingBucket.d30], 20000);
    expect(older.totalOutstandingMinor, 20000);
    expect(older.bucketedTotalMinor, older.totalOutstandingMinor);
    final newer = report.rows.firstWhere((r) => r.customerId == 'CUST-000002');
    expect(newer.bucketsMinor[AgingBucket.current], 10000);
    // الترتيب: الأعلى ذمة أولاً.
    expect(report.rows.first.customerId, 'CUST-000001');
    expect(report.totalOutstandingMinor, 30000);
  });

  test('الإشعار الدائن: يخفض الذمة بقيد متوازن ويرفض ما يتجاوزها أو العميل الأبيض', () {
    final h = Harness()..seedRegisters();
    h.db.run('cn-setup', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون إشعار',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 5000)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    final note = h.db.run('cn', (db) {
      final svc = CustomerSupplierService(h.db);
      return svc.issueCustomerCreditNote(
        session: h.accountant,
        customerId: 'CUST-000001',
        amountMinor: 20000,
        reason: 'تسوية اتفاقية',
        at: Harness.t,
      );
    });
    expect(note.id, 'CN-1');
    // الذمة بعد الإشعار: 50000 − 20000 = 30000.
    final tb = TrialBalance.of(h.db.journalEntries);
    expect(tb.balanceOf('accounts-receivable-CUST-000001'), 30000);
    // القيد متوازن: مدين sales_returns / دائن الذمة.
    final cnEntry = h.db.journalEntries
        .lastWhere((e) => e.docType == 'credit-note' && e.docId == 'CN-1');
    expect(cnEntry.totalDebitMinor, cnEntry.totalCreditMinor);
    expect(cnEntry.lines.first.account, 'sales_returns');

    // تجاوز الذمة يرفض قبل أي كتابة.
    expect(
      () => h.db.run('cn-over', (db) {
        final svc = CustomerSupplierService(h.db);
        return svc.issueCustomerCreditNote(
          session: h.accountant,
          customerId: 'CUST-000001',
          amountMinor: 999999,
          reason: 'مبالغ',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('يتجاوز'))),
    );
    // عميل بلا ذمة يرفض.
    h.db.run('cn-zero', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون أبيض',
        currency: 'SYP',
        creditLimitMinor: 1000000,
      );
    });
    expect(
      () => h.db.run('cn-zero2', (db) {
        final svc = CustomerSupplierService(h.db);
        return svc.issueCustomerCreditNote(
          session: h.accountant,
          customerId: 'CUST-000002',
          amountMinor: 100,
          reason: 'بلا ذمة',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('بلا ذمة'))),
    );
  });

  test('تقييم الموردين: الإجمالي والمسدد والمستحق من القيود والفواتير', () {
    final h = Harness()..seedRegisters();
    _seedPurchaseCycle(h, 'SUP-A');
    // مورد ثانٍ فاتورة بلا سداد حصراً.
    h.db.run('p2p-b', (db) {
      final po = h.purchases.createPurchaseOrder(
        session: h.warehouseKeeper,
        supplierId: 'SUP-B',
        items: [(itemId: 'IT-1', qty: 10, unitCostMinor: 2000)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.purchases.approvePurchaseOrder(session: h.manager, poId: po.id, at: Harness.t);
      h.purchases.receiveGoods(session: h.warehouseKeeper, poId: po.id, at: Harness.t);
      h.purchases.createSupplierInvoice(session: h.accountant, poId: po.id, at: Harness.t);
    });

    final rows = h.db.run('eval', (_) {
      final svc = CustomerSupplierService(h.db);
      return svc.supplierEvaluations(session: h.accountant);
    });
    expect(rows.length, 2);
    final a = rows.firstWhere((r) => r.supplierId == 'SUP-A');
    expect(a.invoicedTotalMinor, 40000);
    expect(a.paidTotalMinor, 40000);
    expect(a.outstandingMinor, 0);
    final b = rows.firstWhere((r) => r.supplierId == 'SUP-B');
    expect(b.invoicedTotalMinor, 20000);
    expect(b.paidTotalMinor, 0);
    expect(b.outstandingMinor, 20000);
    // الكاشير محجوب من تقييم الموردين (manageSuppliers).
    expect(
      () => h.db.run('eval-rbac', (db) {
        final svc = CustomerSupplierService(h.db);
        return svc.supplierEvaluations(session: h.cashier);
      }),
      throwsA(isA<PermissionDeniedException>()),
    );
  });

  test('الذرّية والرفض الصارم: إشعار دائن داخل معاملة فاشلة يترك صفر أثر', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون ذرّية',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 5000)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    final journalLenBefore = h.db.journalEntries.length;
    final auditLenBefore = h.db.audit.length;
    // إشعار صالح ثم إشعار متجاوز داخل نفس المعاملة → كله يتراجع.
    expect(
      () => h.db.run('atomic-cn', (db) {
        final svc = CustomerSupplierService(h.db);
        svc.issueCustomerCreditNote(
          session: h.accountant,
          customerId: 'CUST-000001',
          amountMinor: 5000,
          reason: 'الجزء الصالح',
          at: Harness.t,
        );
        svc.issueCustomerCreditNote(
          session: h.accountant,
          customerId: 'CUST-000001',
          amountMinor: 999999,
          reason: 'المتجاوز',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>()),
    );
    expect(h.db.journalEntries.length, journalLenBefore);
    expect(h.db.audit.length, auditLenBefore);
    expect(h.db.audit.verify(), isTrue);
    final tb = TrialBalance.of(h.db.journalEntries);
    expect(tb.balanceOf('accounts-receivable-CUST-000001'), 50000);
  });
}
