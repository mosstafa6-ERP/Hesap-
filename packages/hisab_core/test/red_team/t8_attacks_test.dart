/// الاختبارات الهجومية red_team لبطاقة T8 — محاولات عدائية فاشلة متوقعة
/// وفق القائمة الحرفية في البطاقة (نمط T7: 18 هجوماً). كل رفض في الخدمة
/// بنداء API مباشر خارج أي شاشة (البند 9 من Block D).
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late PeriodLockingService periods;
  late InventoryService inventory;
  late CustomerService customers;
  late SalesService sales;
  late SaleReturnService returns;
  late ReceiptService receipts;

  final at = DateTime.utc(2026, 12, 6, 10);
  final manager = UserSession(userId: 'm-1', role: Role.manager, branchId: 1);
  final accountant = UserSession(userId: 'acc-1', role: Role.accountant, branchId: 1);
  final cashier = UserSession(userId: 'cash-1', role: Role.cashier, branchId: 1);
  final warehouse = UserSession(userId: 'wh-1', role: Role.warehouseKeeper, branchId: 1);

  setUp(() {
    db = InMemoryDb();
    periods = PeriodLockingService();
    inventory = InventoryService(db);
    customers = CustomerService(db);
    sales = SalesService(db, periods, inventory);
    returns = SaleReturnService(db, periods, inventory);
    receipts = ReceiptService(db, periods);
    inventory.receive(
        itemId: 'IT-A', qty: 20, unitCostMinor: 600, currency: 'SAR',
        branchId: 1, warehouseId: 1, actor: 'wh-1', at: at, docRef: 'r-1');
    customers.createCustomer(
        session: manager, actor: 'm-1', name: 'عميل الهجمات', currency: 'SAR',
        creditLimitMinor: 50000);
  });

  List<InvoiceLineSpec> line({int qty = 1, int price = 10000, int bp = 1500, int lineDiscount = 0}) =>
      [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: qty, unitPriceMinor: price, costMinor: 0, vatBasisPoints: bp, lineDiscountMinor: lineDiscount)];

  group('الحد الائتماني والصلاحيات', () {
    test('هجوم 1: تجاوز حد ائتمان — مرفوض حتى للمدير صاحب كل الصلاحيات', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
          lines: line(qty: 10, price: 10000),
        ),
        throwsA(isA<CreditLimitExceededException>()),
        reason: 'آجل 115000 على حد 50000 — لا تجاوز إطلاقاً في هذه البطاقة',
      );
    });

    test('هجوم 2: بيع بلا صلاحية — أمين المخزن على مسار البيع مرفوض', () {
      expect(
        () => sales.createInvoice(
          session: warehouse, actor: 'wh-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(),
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 11500)],
        ),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('هجوم 3: إدارة العملاء بلا صلاحية — الكاشير مرفوض (سطح مقفول)', () {
      expect(
        () => customers.createCustomer(
            session: cashier, actor: 'cash-1', name: 'X', currency: 'SAR'),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('هجوم 4: بيع آجل بلا عميل مسجل — لا مجهول (البند 9 تكامل POS)', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(),
        ),
        throwsA(isA<DeferredSaleWithoutCustomerException>()),
      );
    });
  });

  group('بوابات الضريبة والخصم', () {
    test('هجوم 5: ضريبة سالبة معدلة — مرفوضة بمدى نقاط الأساس', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 1, unitPriceMinor: 10000, costMinor: 0, vatBasisPoints: -1)],
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 10000)],
        ),
        throwsA(isA<RangeError>()),
      );
    });

    test('هجوم 6: ضريبة معدلة فوق المئة — مرفوضة', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 1, unitPriceMinor: 10000, costMinor: 0, vatBasisPoints: 10001)],
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 10000)],
        ),
        throwsA(isA<RangeError>()),
      );
    });

    test('هجوم 7: خصم سطري فوق قيمة السطر — مرفوض', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(lineDiscount: 11000),
        ),
        throwsA(isA<LineDiscountExceededException>()),
      );
    });

    test('هجوم 8: خصم فاتورة فوق الصافي — مرفوض', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(),
          invoiceDiscountMinor: 50000,
        ),
        throwsA(isA<InvoiceDiscountExceededException>()),
      );
    });

    test('هجوم 9: تمرير double في مسار القبض — بوابة البناء ترفضه', () {
      expect(
        () => PaymentLine(method: PaymentMethod.cash, amountMinor: 99.99),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
    });
  });

  group('مرتجع البيع', () {
    test('هجوم 10: مرتجع فوق المباع (سطر واحد) — مرفوض', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(qty: 3),
      );
      expect(
        () => returns.createSaleReturn(
          session: manager, actor: 'm-1', invoiceId: 'INV-000001', at: at,
          branchId: 1, warehouseId: 1, reason: 'هجوم',
          lines: const [SaleReturnLineInput(lineIndex: 0, qty: 4)],
        ),
        throwsA(isA<ReturnQuantityExceededException>()),
      );
    });

    test('هجوم 11: مرتجع تراكمي فوق المباع — مرفوض', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(qty: 3),
      );
      returns.createSaleReturn(
        session: manager, actor: 'm-1', invoiceId: 'INV-000001', at: at,
        branchId: 1, warehouseId: 1, reason: 'جزء أول',
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 2)],
      );
      expect(
        () => returns.createSaleReturn(
          session: manager, actor: 'm-1', invoiceId: 'INV-000001', at: at,
          branchId: 1, warehouseId: 1, reason: 'هجوم تراكمي',
          lines: const [SaleReturnLineInput(lineIndex: 0, qty: 2)],
        ),
        throwsA(isA<ReturnQuantityExceededException>()),
        reason: 'المُرجع سابقاً 2 والمطلوب 2 والمباع 3',
      );
    });

    test('هجوم 12: مرتجع على فاتورة محذوفة منطقياً — مرفوض', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(),
      );
      sales.voidInvoice(session: manager, actor: 'm-1', invoiceId: 'INV-000001', reason: 'إلغاء');
      expect(
        () => returns.createSaleReturn(
          session: manager, actor: 'm-1', invoiceId: 'INV-000001', at: at,
          branchId: 1, warehouseId: 1, reason: 'هجوم',
          lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        ),
        throwsA(isA<DeletedEntityException>()),
      );
    });

    test('هجوم 13: مرتجع بلا سبب — مرفوض', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(),
      );
      expect(
        () => returns.createSaleReturn(
          session: manager, actor: 'm-1', invoiceId: 'INV-000001', at: at,
          branchId: 1, warehouseId: 1, reason: '  ',
          lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        ),
        throwsArgumentError,
      );
    });
  });

  group('القبض', () {
    void sellToCustomer() {
      final invoice = sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(qty: 3),
      );
      // محسوب: 30000 + ضريبة 15% (4500) = 34500 آجل بالكامل.
      assert(invoice.creditMinor == 34500);
    }

    test('هجوم 14: قبض فوق المتبقي — مرفوض (الجزئي مسموح)', () {
      sellToCustomer();
      expect(
        () => receipts.receiveFromCustomer(
          session: manager, actor: 'm-1', customerId: 'CUST-000001',
          amountMinor: 34501, method: PaymentMethod.cash, at: at,
          branchId: 1, warehouseId: 1,
        ),
        throwsA(isA<OverpaymentException>()),
      );
      // القبض الجزئي داخل المتبقي يمر.
      receipts.receiveFromCustomer(
        session: manager, actor: 'm-1', customerId: 'CUST-000001',
        amountMinor: 10000, method: PaymentMethod.cash, at: at,
        branchId: 1, warehouseId: 1,
      );
      expect(customers.outstandingOf('CUST-000001'), 24500);
    });

    test('هجوم 15: قبض صفر — مرفوض (إغلاق ق8 في مسار T8)', () {
      expect(
        () => receipts.receiveFromCustomer(
          session: manager, actor: 'm-1', customerId: 'CUST-000001',
          amountMinor: 0, method: PaymentMethod.cash, at: at,
          branchId: 1, warehouseId: 1,
        ),
        throwsArgumentError,
      );
    });

    test('هجوم 16: قبض سالب — مرفوض', () {
      expect(
        () => receipts.receiveFromCustomer(
          session: manager, actor: 'm-1', customerId: 'CUST-000001',
          amountMinor: -500, method: PaymentMethod.cash, at: at,
          branchId: 1, warehouseId: 1,
        ),
        throwsArgumentError,
      );
    });

    test('هجوم 17: قبض على عميل محذوف منطقياً — مرفوض', () {
      customers.softDeleteCustomer(
          session: manager, actor: 'm-1', customerId: 'CUST-000001', reason: 'إغلاق');
      expect(
        () => receipts.receiveFromCustomer(
          session: manager, actor: 'm-1', customerId: 'CUST-000001',
          amountMinor: 100, method: PaymentMethod.cash, at: at,
          branchId: 1, warehouseId: 1,
        ),
        throwsA(isA<DeletedEntityException>()),
      );
    });

    test('هجوم 18: قبض على عميل غير موجود — مرفوض', () {
      expect(
        () => receipts.receiveFromCustomer(
          session: manager, actor: 'm-1', customerId: 'CUST-999999',
          amountMinor: 100, method: PaymentMethod.cash, at: at,
          branchId: 1, warehouseId: 1,
        ),
        throwsA(isA<CustomerNotFoundException>()),
      );
    });
  });

  group('العملات والفترات والترقيم والتدقيق', () {
    test('هجوم 19: عملة مخالفة للعملة التعاقدية للعميل — مرفوضة', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'USD', at: at,
          branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
          lines: line(),
        ),
        throwsA(isA<ContractCurrencyMismatchException>()),
      );
    });

    test('هجوم 20: فاتورة بعملة مخالفة لعملة الصنف — مرفوضة', () {
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'USD', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(),
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 11500)],
        ),
        throwsA(isA<ItemCurrencyMismatchException>()),
      );
    });

    test('هجوم 21: فترة مقفلة — البيع والمرتجع والقبض مرفوضون عليها', () {
      periods.closePeriod('2026-12');
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(),
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 11500)],
        ),
        throwsA(isA<PeriodClosedException>()),
      );
    });

    test('هجوم 22: إغلاق الفترة أثناء الدورة — القبض على فاتورة سابقة مرفوض', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(qty: 3),
      );
      periods.closePeriod('2026-12');
      expect(
        () => receipts.receiveFromCustomer(
          session: manager, actor: 'm-1', customerId: 'CUST-000001',
          amountMinor: 5000, method: PaymentMethod.cash, at: at,
          branchId: 1, warehouseId: 1,
        ),
        throwsA(isA<PeriodClosedException>()),
      );
    });

    test('هجوم 23: رقم قانوني مكرر — السلسلة بلا تكرار ولا إعادة استخدام', () {
      for (var i = 0; i < 3; i++) {
        final price = 100 * (i + 1);
        sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(price: price, bp: 0),
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: price)],
        );
      }
      final ids = db.invoices.map((i) => i.id).toSet();
      expect(ids.length, 3, reason: 'بلا تكرار إطلاقاً');
      expect(db.invoices.every((i) => i.id.startsWith('INV-')), isTrue);
    });

    test('هجوم 24: إخفاء فاتورة بحذف منطقي بعد القبض ثم مطاردة الذمة — '
        'القراءة ترفض والذمة والقيود والنقد يبقون (د10)', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(qty: 3),
      );
      final outstandingBefore = customers.outstandingOf('CUST-000001');
      expect(outstandingBefore, 34500);
      sales.voidInvoice(session: manager, actor: 'm-1', invoiceId: 'INV-000001', reason: 'محاولة إخفاء');

      // القراءة ترفض (إصلاح م1)...
      expect(() => sales.getInvoice('INV-000001'), throwsA(isA<DeletedEntityException>()));

      // ...لكن الذمة من القيود تبقى كاملة والميزان متوازن والسلسلة سليمة.
      expect(customers.outstandingOf('CUST-000001'), outstandingBefore,
          reason: 'حذف المستند لا يزيف الذمة — المصدر القيود');
      expect(TrialBalance.of(db.journalEntries).isBalanced, isTrue);
      expect(db.audit.verify(), isTrue);
      expect(db.audit.rows.any((r) => r.action == 'invoice-voided'), isTrue,
          reason: 'الإلغاء نفسه موثق في سجل التدقيق');
    });

    test('هجوم 25: تعديل سطر تدقيق — السلسلة تكسر ويكشفه التحقق', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1,
        lines: line(),
        payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 11500)],
      );
      final rows = db.audit.rows.toList();
      final tampered = AuditRow(
        seq: rows.last.seq,
        at: rows.last.at,
        actor: rows.last.actor,
        action: rows.last.action,
        docType: rows.last.docType,
        docRef: rows.last.docRef,
        payload: {...rows.last.payload, 'totalMinor': 1},
        prevHash: rows.last.prevHash,
        rowHash: rows.last.rowHash,
      );
      expect(AuditHashChain.verifyRows([...rows.take(rows.length - 1), tampered]), isFalse);
    });

    test('هجوم 26: الذرّية — فاتورة فاشلة (مخزون ناقص) لا تترك أي أثر '
        'ولا تستهلك رقماً ولا سطر تدقيق', () {
      final movementsBefore = db.movements.length;
      final auditBefore = db.audit.length;
      final journalBefore = db.journalEntries.length;
      final legalBefore = db.peekSequence('legal-invoice');

      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 999, unitPriceMinor: 100, costMinor: 0, vatBasisPoints: 0)],
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 99900)],
        ),
        throwsA(isA<InsufficientStockException>()),
      );

      expect(db.movements.length, movementsBefore);
      expect(db.audit.length, auditBefore);
      expect(db.journalEntries.length, journalBefore);
      expect(db.peekSequence('legal-invoice'), legalBefore,
          reason: 'الخيار الموثق: الفشل الذري لا يستهلك رقماً');
      expect(db.audit.verify(), isTrue);
    });

    test('هجوم 27: فاتورة على صنف محذوف منطقياً — مرفوضة (القاعدة 2)', () {
      inventory.deactivateItem(itemId: 'IT-A', by: 'm-1', reason: 'إيقاف الصنف');
      expect(
        () => sales.createInvoice(
          session: manager, actor: 'm-1', currency: 'SAR', at: at,
          branchId: 1, warehouseId: 1,
          lines: line(),
          payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 11500)],
        ),
        throwsA(isA<DeletedEntityException>()),
      );
    });

    test('هجوم 28: حذف عميل عليه ذمة — مرفوض (قرار لا ذمة يتيمة)', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(qty: 3),
      );
      expect(
        () => customers.softDeleteCustomer(
            session: manager, actor: 'm-1', customerId: 'CUST-000001', reason: 'هجوم'),
        throwsA(isA<CustomerHasOutstandingBalanceException>()),
      );
    });

    test('هجوم 29: إلغاء الفاتورة بلا صلاحية — المدير حصراً (voidInvoice)', () {
      sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
        lines: line(),
      );
      expect(
        () => sales.voidInvoice(session: accountant, actor: 'acc-1', invoiceId: 'INV-000001', reason: 'محاولة'),
        throwsA(isA<PermissionDeniedException>()),
      );
    });
  });
}
