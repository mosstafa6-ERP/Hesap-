/// الطبقة 2 — الحقول الإلزامية والقيم الحدية (Mandatory Fields & Bounds).
///
/// لكل دالة إنشاء: حذف حقل إلزامي واحد في كل مرة → رفض برسالة عربية
/// واضحة ولا يُكتب شيء في القاعدة، والقيم الحدية (0، -1، مبالغ ضخمة
/// قرب Int64، نصوص فارغة، نصوص طويلة، أحرف خاصة)، وبوابة القاعدة 1:
/// أي double يُمرَّر لمبلغ → DoubleMoneyForbiddenException — عبر Object?
/// لتفادي فحص النوع الساكن. كل الاختبارات فوق InMemoryDb حصراً.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'package:hesab_app/app_state.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/fake_services.dart';
import 'fixtures/test_harness.dart';

void main() {
  final h = TestHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  group('بوابة القاعدة 1 — IntAudit يرفض العشري في أي مسار مالي', () {
    test('requireIntMoney يرمي DoubleMoneyForbiddenException لكل عشري', () {
      for (final value in <Object?>[1.5, 0.0, -2.25, 1e308]) {
        expect(
          () => IntAudit.requireIntMoney(value, name: 'amount'),
          throwsA(isA<DoubleMoneyForbiddenException>()
              .having((e) => e.parameterName, 'parameterName', 'amount')
              .having((e) => e.value, 'value', value)),
          reason: 'القيمة العشرية $value مرفوضة فوراً (القاعدة 1)',
        );
      }
      expect(
        IntAudit.requireIntMoney(3.5 is int ? null : 7, name: 'amount'),
        7,
        reason: 'العدد الصحيح يمر بلا مساس',
      );
    });

    test('requireIntMoney يرفض غير الأرقام والسالب ويقبل حدود Int64', () {
      expect(() => IntAudit.requireIntMoney(null), throwsArgumentError);
      expect(() => IntAudit.requireIntMoney('100'), throwsArgumentError);
      expect(() => IntAudit.requireIntMoney(-1), throwsArgumentError);
      expect(IntAudit.requireIntMoney(0), 0);
      expect(IntAudit.requireIntMoney(9223372036854775807),
          9223372036854775807);
      expect(() => IntAudit.requirePositive(0), throwsArgumentError);
      expect(IntAudit.requirePositive(1), 1);
    });

    test('حد ائتماني عشري على العميل الحقيقي يرمي عبر Object?', () {
      expect(
        () => h.state.customersService.createCustomer(
              session: demoManagerSession(),
              actor: 'تجريبي-مدير',
              name: 'عميل عشري مرفوض',
              currency: 'SYP',
              creditLimitMinor: 1500.5,
            ),
        throwsA(isA<DoubleMoneyForbiddenException>()
            .having((e) => e.parameterName, 'parameterName', 'creditLimitMinor')),
      );
      // لا كتابة إطلاقاً بعد الرفض.
      expect(
          h.state.db.customers.values.any((c) => c.name == 'عميل عشري مرفوض'),
          isFalse);
    });

    test('MoneyInput.parseToMinor — نص بحت إلى وحدة مصغرة بلا double', () {
      expect(MoneyInput.parseToMinor('150'), 15000);
      expect(MoneyInput.parseToMinor('150.5'), 15050);
      expect(MoneyInput.parseToMinor('150.25'), 15025);
      expect(MoneyInput.parseToMinor('1,500'), 150000);
      expect(MoneyInput.parseToMinor(''), isNull);
      expect(() => MoneyInput.parseToMinor('150.255'), throwsArgumentError);
      expect(() => MoneyInput.parseToMinor('abc'), throwsArgumentError);
      expect(() => MoneyInput.parseToMinor('-50'), throwsArgumentError);
    });
  });

  group('الصنف — defineItem يرفض الفراغ والسالب والسعر الثابت الصفري', () {
    test('الاسم والوحدة والحد الأدنى والأسعار', () {
      final session = demoManagerSession();
      expect(
        () => h.state.inventory.defineItem(
            session: session,
            itemId: 'IT-X1',
            name: '   ',
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.inventory.defineItem(
            session: session,
            itemId: 'IT-X1',
            name: 'صنف بوحدة فارغة',
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt,
            unit: ''),
        throwsArgumentError,
      );
      expect(
        () => h.state.inventory.defineItem(
            session: session,
            itemId: 'IT-X1',
            name: 'صنف بحد سالب',
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt,
            minQty: -1),
        throwsArgumentError,
      );
      expect(
        () => h.state.inventory.defineItem(
            session: session,
            itemId: 'IT-X1',
            name: 'صنف بسعر سالب',
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt,
            retailPriceMinor: -1),
        throwsArgumentError,
      );
      expect(
        () => h.state.inventory.defineItem(
            session: session,
            itemId: 'IT-X1',
            name: 'صنف بسعر ثابت صفري',
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt,
            isFixedPrice: true,
            fixedSellingPriceMinor: 0),
        throwsArgumentError,
      );
      // لا صنف مُنشأ بعد كل الرفوض.
      expect(h.state.db.items.containsKey('IT-X1'), isFalse);
    });

    test('حدود مقبولة: نص طويل بألف حرف وأحرف خاصة ومبلغ ضخم قرب Int64',
        () {
      final session = demoManagerSession();
      final longName = 'ص${'ن' * 999}';
      final item = h.state.inventory.defineItem(
        session: session,
        itemId: 'IT-LONG',
        name: longName,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
        retailPriceMinor: 9000000000000000000,
      );
      expect(item.name.length, 1000);
      expect(item.retailPriceMinor, 9000000000000000000);
      final special = h.state.inventory.defineItem(
        session: session,
        itemId: 'IT-SPECIAL',
        name: 'صنف «خاص» @#%&* — (قوس) 100%',
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(special.name, contains('@#%&*'));
    });
  });

  group('العميل — الفراغ والعملة والحد الائتماني الحدي', () {
    test('الاسم الفارغ والعملة الفارغة يرفضان بلا كتابة', () {
      final session = demoManagerSession();
      expect(
        () => h.state.customersService.createCustomer(
            session: session,
            actor: session.userId,
            name: '',
            currency: 'SYP'),
        throwsArgumentError,
      );
      expect(
        () => h.state.customersService.createCustomer(
            session: session,
            actor: session.userId,
            name: 'عميل بعملة فارغة',
            currency: ' '),
        throwsArgumentError,
      );
    });

    test('حد ائتماني صفر مقبول وسالب يرفض', () {
      final session = demoManagerSession();
      final zero = h.state.customersService.createCustomer(
          session: session,
          actor: session.userId,
          name: 'عميل بلا آجل',
          currency: 'SYP',
          creditLimitMinor: 0);
      expect(zero.creditLimitMinor, 0);
      expect(
        () => h.state.customersService.setCreditLimit(
            session: session,
            actor: session.userId,
            customerId: zero.id,
            newLimitMinor: -5),
        throwsArgumentError,
      );
    });
  });

  group('الموظف — الراتب الموجب والبدلات غير السالبة', () {
    test('الاسم والمسمى والراتب الصفري والسالب', () {
      final session = demoManagerSession();
      expect(
        () => h.state.hrService.createEmployee(
            session: session,
            name: '',
            position: 'أمين صندوق',
            baseSalaryMinor: 1000000,
            currency: 'SYP',
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.hrService.createEmployee(
            session: session,
            name: 'موظف بلا مسمى',
            position: '',
            baseSalaryMinor: 1000000,
            currency: 'SYP',
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.hrService.createEmployee(
            session: session,
            name: 'موظف براتب صفري',
            position: 'أمين صندوق',
            baseSalaryMinor: 0,
            currency: 'SYP',
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.hrService.createEmployee(
            session: session,
            name: 'موظف براتب سالب',
            position: 'أمين صندوق',
            baseSalaryMinor: -1,
            currency: 'SYP',
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.hrService.createEmployee(
            session: session,
            name: 'موظف ببدل سالب',
            position: 'أمين صندوق',
            baseSalaryMinor: 1000000,
            currency: 'SYP',
            housingAllowanceMinor: -100,
            at: demoAt),
        throwsArgumentError,
      );
    });
  });

  group('الصندوق — التكرار والفراغ والسالب والبُعدان', () {
    test('معرف/اسم/عملة فارغة وترقيم سالب وبُعد صفر ومكرر', () {
      final session = demoManagerSession();
      expect(
        () => h.state.cash.createRegister(
            session: session,
            id: '',
            name: 'صندوق',
            currencyCode: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.cash.createRegister(
            session: session,
            id: 'R-EMPTY-NAME',
            name: '  ',
            currencyCode: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.cash.createRegister(
            session: session,
            id: 'R-EMPTY-CUR',
            name: 'صندوق',
            currencyCode: '',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.cash.createRegister(
            session: session,
            id: 'R-NEG',
            name: 'صندوق',
            currencyCode: 'SYP',
            openingBalanceMinor: -1,
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.cash.createRegister(
            session: session,
            id: 'R-NO-BRANCH',
            name: 'صندوق',
            currencyCode: 'SYP',
            branchId: 0,
            warehouseId: 1,
            at: demoAt),
        throwsStateError,
      );
      expect(
        () => h.state.cash.createRegister(
            session: session,
            id: 'R-SYP',
            name: 'صندوق مكرر',
            currencyCode: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsStateError,
        reason: 'R-SYP موجود من بذرة الإقلاع — التكرار مرفوض',
      );
    });
  });

  group('البيع — القيم الحدية والمخزون الناقص قبل أي كتابة', () {
    test('فاتورة بلا أسطر وكمية صفرية وسعر سالب', () {
      final session = demoCashierSession();
      expect(
        () => h.state.sales.sellCash(
            session: session,
            items: const [],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.sales.sellCash(
            session: session,
            items: const [(itemId: 'IT-D1', qty: 0, unitPriceMinor: 100)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.sales.sellCash(
            session: session,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: -1)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
    });

    test('إجمالي صفري يُرفض وكمية ضخمة بسعر ضخم لا تنفذ الترقيم', () {
      final session = demoCashierSession();
      final sequencesBefore =
          sequencePeeks(h.state, ['sales-invoice', 'journal']);
      final auditBefore = h.state.db.audit.length;

      // الإجمالي الصفري والضرب اللاحق لسعة int64 يرفضان داخل معاملة ذرّية
      // واحدة (نمط runOp الفعلي في الواجهة) — فلا استهلاك للترقيم ولا أثر.
      expect(
        () => h.state.db.run('bounds-zero-total', (db) {
          return h.state.sales.sellCash(
            session: session,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 0)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt,
          );
        }),
        throwsStateError,
      );
      // مبالغ ضخمة قرب Int64: الضرب يلف السعة إلى قيمة سالبة فتوقفها
      // بوابة «الإجمالي صفر» — بلا انحراف صامت.
      expect(
        () => h.state.db.run('bounds-huge-total', (db) {
          return h.state.sales.sellCash(
            session: session,
            items: const [
              (itemId: 'IT-D1', qty: 2, unitPriceMinor: 9223372036854775807)
            ],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt,
          );
        }),
        throwsStateError,
        reason: 'الإجمالي الملفوف سالباً — بوابة «الإجمالي صفر» ترفض',
      );
      // «لا استهلاك دون حاجة»: عدادات الترقيم استُعيدت بالتراجع الذري،
      // ولا فاتورة ولا سطر تدقيق متروك للعمليتين الفاشلتين.
      expect(sequencePeeks(h.state, ['sales-invoice', 'journal']),
          sequencesBefore);
      expect(h.state.db.audit.length, auditBefore);
      expect(h.state.db.salesInvoices, isEmpty);
    });

    test('مخزون ناقص وصندوق مجهول برسائل عربية', () {
      final session = demoCashierSession();
      final auditBefore = h.state.db.audit.length;
      expect(
        () => h.state.sales.sellCash(
            session: session,
            items: const [(itemId: 'IT-D1', qty: 9999, unitPriceMinor: 100)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsA(isA<InsufficientStockException>().having(
            (e) => e.toString(), 'message', contains('مخزون ناقص مرفوض'))),
      );
      expect(
        () => h.state.sales.sellCash(
            session: session,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 100)],
            registerId: 'R-GHOST',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsA(isA<UnknownCashRegisterException>()),
      );
      // الفشل لا يترك أثراً ولا سطر تدقيق معلقاً.
      expect(h.state.db.audit.length, auditBefore);
      expect(h.state.db.salesInvoices, isEmpty);
    });
  });

  group('أمر الشراء والسلفة والمسير — حدود الخدمة الصارمة', () {
    test('أمر شراء: مورد فارغ وأسطر فارغة وعملة فارغة وكمية صفرية', () {
      final session = demoStorekeeperSession();
      expect(
        () => h.state.purchases.createPurchaseOrder(
            session: session,
            supplierId: ' ',
            items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
            currencyCode: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.purchases.createPurchaseOrder(
            session: session,
            supplierId: kDemoSupplierId,
            items: const [],
            currencyCode: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.purchases.createPurchaseOrder(
            session: session,
            supplierId: kDemoSupplierId,
            items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
            currencyCode: '',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
      expect(
        () => h.state.purchases.createPurchaseOrder(
            session: session,
            supplierId: kDemoSupplierId,
            items: const [(itemId: 'IT-D1', qty: 0, unitCostMinor: 100)],
            currencyCode: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt),
        throwsArgumentError,
      );
    });

    test('سلفة: صفر وسالب وتقسيط خارج 1-24 وتجاوز ثلاثة أضعاف الراتب',
        () {
      final session = demoManagerSession();
      final employee = h.state.employees.first;
      for (final amount in const [0, -1]) {
        expect(
          () => h.state.hrService.giveAdvance(
              session: session,
              employeeId: employee.id,
              registerId: 'R-SYP',
              amountMinor: amount,
              memo: 'سلفة مرفوضة',
              at: demoAt),
          throwsArgumentError,
        );
      }
      for (final months in const [0, 25]) {
        expect(
          () => h.state.hrService.giveAdvance(
              session: session,
              employeeId: employee.id,
              registerId: 'R-SYP',
              amountMinor: 100000,
              memo: 'سلفة بتقسيط مرفوض',
              at: demoAt,
              installments: months),
          throwsArgumentError,
        );
      }
      // الحد ثلاثة أضعاف الراتب الشهري (2000000 × 3).
      expect(
        () => h.state.hrService.giveAdvance(
            session: session,
            employeeId: employee.id,
            registerId: 'R-SYP',
            amountMinor: 6000001,
            memo: 'سلفة فوق الحد',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('تتجاوز الحد الأقصى'))),
      );
      // عملة الصندوق تخالف عملة راتب الموظف.
      expect(
        () => h.state.hrService.giveAdvance(
            session: session,
            employeeId: employee.id,
            registerId: 'R-USD',
            amountMinor: 100000,
            memo: 'سلفة بعملة مخالفة',
            at: demoAt),
        throwsStateError,
      );
      expect(h.state.db.advances, isEmpty);
    });

    test('مسير مكرر للشهر نفسه يرفض، وصافي سالب بعد خصومات يرفض', () {
      final session = demoManagerSession();
      final employee = h.state.employees.first;
      final result = h.state.hrService.runPayroll(
        session: session,
        employeeId: employee.id,
        periodMonth: DateTime.utc(2026, 1, 1),
        registerId: 'R-SYP',
        at: demoAt,
      );
      expect(result.netMinor, greaterThan(0));
      expect(
        () => h.state.hrService.runPayroll(
            session: session,
            employeeId: employee.id,
            periodMonth: DateTime.utc(2026, 1, 1),
            registerId: 'R-SYP',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('صادر مسبقاً'))),
      );
      // صافي سالب: خصم ثابت يتجاوز الإجمالي — موظف جديد بهذه القيم.
      final poorEmployee = h.state.hrService.createEmployee(
        session: session,
        name: 'موظف صافي سالب',
        position: 'عامل',
        baseSalaryMinor: 1000000,
        currency: 'SYP',
        fixedDeductionsMinor: 2000000,
        at: demoAt,
      );
      expect(
        () => h.state.hrService.runPayroll(
            session: session,
            employeeId: poorEmployee.id,
            periodMonth: DateTime.utc(2026, 2, 1),
            registerId: 'R-SYP',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('صفر أو سالب'))),
      );
    });
  });

  group('المرتجع والمطابقة — حدود لا تتجاوز', () {
    test('مرتجع بلا سبب وأكبر من المباع يرفض بلا أي كتابة', () {
      final session = demoManagerSession();
      final invoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 3, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(
        () => h.state.returnsService.createSaleReturn(
            session: session,
            actor: session.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
            reason: '  ',
            at: demoAt,
            branchId: 1,
            warehouseId: 1),
        throwsArgumentError,
      );
      expect(
        () => h.state.returnsService.createSaleReturn(
            session: session,
            actor: session.userId,
            invoiceId: invoice.id,
            lines: const [SaleReturnLineInput(lineIndex: 0, qty: 4)],
            reason: 'مرتجع فوق المباع',
            at: demoAt,
            branchId: 1,
            warehouseId: 1),
        throwsA(isA<ReturnQuantityExceededException>()),
      );
      expect(h.state.db.saleReturns, isEmpty);
      h.expectBalanced();
    });

    test('فاتورة مورد بإجمالي معلن مخالف يُحجب بالمطابقة الثلاثية', () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();
      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D2', qty: 2, unitCostMinor: 1000)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoAt);
      h.state.purchases.receiveGoods(session: wh, poId: po.id, at: demoAt);
      expect(
        () => h.state.purchases.createSupplierInvoice(
            session: accountant,
            poId: po.id,
            at: demoAt,
            declaredTotalMinor: 999999),
        throwsA(isA<InvoiceMismatchException>()),
        reason: 'المطابقة الثلاثية حاجز قبل الفاتورة (بطاقة T9)',
      );
      expect(h.state.db.supplierInvoices, isEmpty);
    });
  });
}
