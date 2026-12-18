/// الميزة 6 — العملاء والمرتجعات O2C: دمج بطاقة T8 من فرع
/// c08-sales-customers-loyalty على نواة main (حدود ائتمانية بالوحدة الصغرى،
/// حذف منطقي بلا ذمة يتيمة، ومرتجعات لا تتجاوز المباع).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  group('الميزة 6 — دمج T8: العملاء والحدود الائتمانية والمرتجعات', () {
    test('إنشاء عميل: ترقيم تلقائي CUST-000001 + تدقيق إلحاقي سلسلة الهاش سليمة', () {
      final h = Harness();
      final c1 = h.db.run('seed-c1', (_) => CustomerService(h.db).createCustomer(
            session: h.manager,
            actor: h.manager.userId,
            name: 'موزع زياد',
            currency: 'SYP',
            creditLimitMinor: 10000000,
          ));
      final c2 = h.db.run('seed-c2', (_) => CustomerService(h.db).createCustomer(
            session: h.manager,
            actor: h.manager.userId,
            name: 'محل الحسين',
            currency: 'USD',
          ));
      expect(c1.id, 'CUST-000001');
      expect(c2.id, 'CUST-000002');
      expect(c2.creditLimitMinor, 0); // صفر = لا سماح آجل.
      expect(c1.account, 'accounts-receivable-CUST-000001');
      expect(
        h.db.audit.rows.where((r) => r.action == 'customer-created').length,
        2,
      );
      expect(h.db.audit.verify(), isTrue);
    });

    test('بوابة د1: حد ائتماني عشري يرمي DoubleMoneyForbiddenException فوراً', () {
      final h = Harness();
      expect(
        () => h.db.run('seed', (_) => CustomerService(h.db).createCustomer(
              session: h.manager,
              actor: h.manager.userId,
              name: 'عميل عشري',
              currency: 'SYP',
              creditLimitMinor: 1.5,
            )),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
    });

    test('بيع آجل ضمن الحد: فاتورة credit والرصيد المستحق مشتق من القيود', () {
      final h = Harness()..seedRegisters();
      h.db.run('seed-c', (_) => CustomerService(h.db).createCustomer(
            session: h.manager,
            actor: h.manager.userId,
            name: 'موزع زياد',
            currency: 'SYP',
            creditLimitMinor: 1000000,
          ));
      final invoice = h.db.run('sale', (_) => h.sales.sellCredit(
            session: h.accountant,
            items: const [(itemId: 'IT-1', qty: 5, unitPriceMinor: 150000)],
            customerId: 'CUST-000001',
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));
      expect(invoice.status, SalesInvoiceStatus.credit);
      expect(invoice.totalMinor, 750000);
      expect(invoice.customerId, 'CUST-000001');
      // الرصيد من القيود حصراً (د10): مدين الذمة 750000.
      expect(CustomerService(h.db).outstandingOf('CUST-000001'), 750000);
      expect(h.db.items['IT-1']!.qty, 95);
      expect(h.db.audit.verify(), isTrue);
    });

    test('تجاوز حد الائتمان يرفض ذرّياً: لا فاتورة ولا قيد ولا مخزون منصرف', () {
      final h = Harness()..seedRegisters();
      h.db.run('seed-c', (_) {
        final cs = CustomerService(h.db);
        cs.createCustomer(
          session: h.manager,
          actor: h.manager.userId,
          name: 'موزع زياد',
          currency: 'SYP',
          creditLimitMinor: 1000000,
        );
        // بيع أول ضمن الحد: 2 × 150000 = 300000.
        h.sales.sellCredit(
          session: h.accountant,
          items: const [(itemId: 'IT-1', qty: 2, unitPriceMinor: 150000)],
          customerId: 'CUST-000001',
          branchId: 1,
          warehouseId: 1,
          at: Harness.t,
        );
      });
      final invoicesBefore = h.db.salesInvoices.length;
      final journalBefore = h.db.journalEntries.length;
      final qtyBefore = h.db.items['IT-1']!.qty;
      // 300000 مستحق + 900000 مطلوب > 1000000 الحد → رفض.
      expect(
        () => h.db.run('sale', (_) => h.sales.sellCredit(
              session: h.accountant,
              items: const [(itemId: 'IT-1', qty: 6, unitPriceMinor: 150000)],
              customerId: 'CUST-000001',
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
            )),
        throwsA(isA<CreditLimitExceededException>()),
      );
      expect(h.db.salesInvoices.length, invoicesBefore);
      expect(h.db.journalEntries.length, journalBefore);
      expect(h.db.items['IT-1']!.qty, qtyBefore);
      expect(h.db.audit.verify(), isTrue);
    });

    test('عملة التعاقد تُفرض على البيع الآجل والنقدي للعميل المسجّل', () {
      final h = Harness()..seedRegisters();
      h.db.run('seed-c', (_) => CustomerService(h.db).createCustomer(
            session: h.manager,
            actor: h.manager.userId,
            name: 'موزع زياد',
            currency: 'USD',
          ));
      expect(
        () => h.db.run('credit', (_) => h.sales.sellCredit(
              session: h.accountant,
              items: const [(itemId: 'IT-1', qty: 1, unitPriceMinor: 150000)],
              customerId: 'CUST-000001',
              currencyCode: 'SYP',
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
            )),
        throwsA(isA<ContractCurrencyMismatchException>()),
      );
      expect(
        () => h.db.run('cash', (_) => h.sales.sellCash(
              session: h.cashier,
              items: const [(itemId: 'IT-1', qty: 1, unitPriceMinor: 150000)],
              registerId: 'R-SYP',
              customerId: 'CUST-000001',
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
            )),
        throwsA(isA<ContractCurrencyMismatchException>()),
      );
    });

    test('لا بيع آجل على عميل محذوف منطقياً', () {
      final h = Harness()..seedRegisters();
      h.db.run('seed-c', (_) {
        final cs = CustomerService(h.db);
        cs.createCustomer(
          session: h.manager,
          actor: h.manager.userId,
          name: 'موزع متقاعد',
          currency: 'SYP',
        );
        cs.softDeleteCustomer(
          session: h.manager,
          actor: h.manager.userId,
          customerId: 'CUST-000001',
          reason: 'توقف التعامل',
        );
      });
      expect(
        () => h.db.run('sale', (_) => h.sales.sellCredit(
              session: h.accountant,
              items: const [(itemId: 'IT-1', qty: 1, unitPriceMinor: 150000)],
              customerId: 'CUST-000001',
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
            )),
        throwsA(isA<DeletedEntityException>()),
      );
    });

    test('حذف منطقي بذمة مفتوحة مرفوض، وبعد التحصيل الكامل ينجح', () {
      final h = Harness()..seedRegisters();
      h.db.run('seed-c', (_) {
        CustomerService(h.db).createCustomer(
          session: h.manager,
          actor: h.manager.userId,
          name: 'موزع زياد',
          currency: 'SYP',
          creditLimitMinor: 1000000,
        );
        h.sales.sellCredit(
          session: h.accountant,
          items: const [(itemId: 'IT-1', qty: 2, unitPriceMinor: 150000)],
          customerId: 'CUST-000001',
          branchId: 1,
          warehouseId: 1,
          at: Harness.t,
        );
      });
      expect(
        () => h.db.run('del', (_) => CustomerService(h.db).softDeleteCustomer(
              session: h.manager,
              actor: h.manager.userId,
              customerId: 'CUST-000001',
              reason: 'إقفال حساب',
            )),
        throwsA(isA<CustomerHasOutstandingBalanceException>()),
      );
      // التحصيل الكامل عبر صندوق الليرة (صلاحية settlePayment للمحاسب).
      h.db.run('collect', (_) => h.sales.paySalesInvoice(
            session: h.accountant,
            invoiceId: 'INV-1',
            registerId: 'R-SYP',
            at: Harness.t,
          ));
      expect(CustomerService(h.db).outstandingOf('CUST-000001'), 0);
      final deleted = h.db.run('del', (_) => CustomerService(h.db)
          .softDeleteCustomer(
            session: h.manager,
            actor: h.manager.userId,
            customerId: 'CUST-000001',
            reason: 'إقفال حساب بعد التصفير',
          ));
      expect(deleted.isDeleted, isTrue);
      // القراءة تطبق الحذف المنطقي كما تكتبه (نمط م1).
      expect(
        () => CustomerService(h.db).getCustomer('CUST-000001'),
        throwsA(isA<DeletedEntityException>()),
      );
    });

    test('الكاشير بلا صلاحية manageCustomers: الرفض في طبقة الخدمة', () {
      final h = Harness();
      expect(
        () => h.db.run('denied', (_) => CustomerService(h.db).createCustomer(
              session: h.cashier,
              actor: h.cashier.userId,
              name: 'محاول كاشير',
              currency: 'SYP',
            )),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(h.db.customers, isEmpty);
    });

    test('مرتجع جزئي ثم إغلاق نهائي بالفرق الدقيق، ولا تجاوز للمباع تراكمياً', () {
      final h = Harness()..seedRegisters();
      final invoice = h.db.run('pos', (_) => h.sales.sellCash(
            session: h.cashier,
            items: const [(itemId: 'IT-1', qty: 5, unitPriceMinor: 150000)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));
      final returns = SaleReturnService(h.db, PeriodLockingService(), h.inventory);
      final partial = h.db.run('ret1', (_) => returns.createSaleReturn(
            session: h.cashier,
            actor: h.cashier.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 2)],
            reason: 'صنف معيب',
            at: Harness.t,
            branchId: 1,
            warehouseId: 1,
          ));
      // الحصة التناسبية الدقيقة: 2/5 من 750000 = 300000، والتكلفة 2×900.
      expect(partial.id, 'RET-000001');
      expect(partial.totalRevenueMinor, 300000);
      expect(partial.totalCostMinor, 1800);
      // تجاوز المباع (2 مرجع + 4 مطلوب > 5 مباع) مرفوض.
      expect(
        () => h.db.run('ret-x', (_) => returns.createSaleReturn(
              session: h.cashier,
              actor: h.cashier.userId,
              invoiceId: invoice.id,
              lines: const [SaleReturnLineInput(lineIndex: 0, qty: 4)],
              reason: 'محاولة تجاوز',
              at: Harness.t,
              branchId: 1,
              warehouseId: 1,
            )),
        throwsA(isA<ReturnQuantityExceededException>()),
      );
      // الإغلاق النهائي للباقي 3 — بالفرق الدقيق 450000.
      final closure = h.db.run('ret2', (_) => returns.createSaleReturn(
            session: h.cashier,
            actor: h.cashier.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 3)],
            reason: 'مرتجع كامل',
            at: Harness.t,
            branchId: 1,
            warehouseId: 1,
          ));
      expect(closure.totalRevenueMinor, 450000);
      expect(h.db.saleReturns.length, 2);
    });

    test('مرتجع يعيد المخزون بتكلفة اللقطة دون تغيير WAC، والميزان متوازن', () {
      final h = Harness()..seedRegisters();
      final invoice = h.db.run('pos', (_) => h.sales.sellCash(
            session: h.cashier,
            items: const [(itemId: 'IT-1', qty: 5, unitPriceMinor: 150000)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));
      final returns = SaleReturnService(h.db, PeriodLockingService(), h.inventory);
      h.db.run('ret', (_) => returns.createSaleReturn(
            session: h.accountant,
            actor: h.accountant.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 2)],
            reason: 'زائد عن الحاجة',
            at: Harness.t,
            branchId: 1,
            warehouseId: 1,
          ));
      // المخزون: 100 − 5 + 2 = 97 وبتكلفة اللقطة نفسها (لا إعادة تسعير).
      expect(h.db.items['IT-1']!.qty, 97);
      expect(h.db.items['IT-1']!.costMinor, 900);
      final retEntries = h.db.journalEntries
          .where((j) => j.docType == 'sale-return')
          .toList();
      expect(retEntries.length, 2,
          reason: 'قيد المرتجع + قيد عكس التكلفة (T11)');
      final retEntry = retEntries.first;
      expect(retEntry.totalDebitMinor, retEntry.totalCreditMinor);
      expect(retEntry.lines.first.account, 'sales_returns');
      // فاتورة نقدية بلا عميل → المردود على «مردود الزبون العابر».
      expect(retEntry.lines.last.account, 'walkin_returns_payable');
      expect(TrialBalance.of(h.db.journalEntries).isBalanced, isTrue);
      expect(h.db.audit.verify(), isTrue);
    });

    test('مرتجع لعميل مسجّل يُقيد على الذمة، وفاتورة مجهولة مرفوضة', () {
      final h = Harness()..seedRegisters();
      h.db.run('seed-c', (_) => CustomerService(h.db).createCustomer(
            session: h.manager,
            actor: h.manager.userId,
            name: 'موزع زياد',
            currency: 'SYP',
            creditLimitMinor: 1000000,
          ));
      final invoice = h.db.run('credit', (_) => h.sales.sellCredit(
            session: h.accountant,
            items: const [(itemId: 'IT-1', qty: 4, unitPriceMinor: 150000)],
            customerId: 'CUST-000001',
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));
      final returns = SaleReturnService(h.db, PeriodLockingService(), h.inventory);
      h.db.run('ret', (_) => returns.createSaleReturn(
            session: h.cashier,
            actor: h.cashier.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
            reason: 'خطأ طلب',
            at: Harness.t,
            branchId: 1,
            warehouseId: 1,
          ));
      // المردود خفّض الذمة: 600000 − 150000 = 450000.
      expect(CustomerService(h.db).outstandingOf('CUST-000001'), 450000);
      final retEntries = h.db.journalEntries
          .where((j) => j.docType == 'sale-return')
          .toList();
      expect(retEntries.length, 2,
          reason: 'قيد المرتجع + قيد عكس التكلفة (T11)');
      expect(retEntries.first.lines.last.account, 'accounts-receivable-CUST-000001');
      expect(
        () => h.db.run('ret-ghost', (_) => returns.createSaleReturn(
              session: h.cashier,
              actor: h.cashier.userId,
              invoiceId: 'INV-999999',
              lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
              reason: 'فاتورة وهمية',
              at: Harness.t,
              branchId: 1,
              warehouseId: 1,
            )),
        throwsA(isA<InvoiceNotFoundException>()),
      );
    });
  });
}
