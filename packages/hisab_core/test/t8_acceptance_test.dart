/// اختبارات قبول بطاقة T8 — اختبار موثق لكل معيار من المعايير الخمسة
/// بأرقام محسوبة لا مخمّنة (المخاطرة 3 من حزمة الاستئناف).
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

  setUp(() {
    db = InMemoryDb();
    periods = PeriodLockingService();
    inventory = InventoryService(db);
    customers = CustomerService(db);
    sales = SalesService(db, periods, inventory);
    returns = SaleReturnService(db, periods, inventory);
    receipts = ReceiptService(db, periods);
  });

  /// تهيئة دورة معيار 1: مخزون 10 وحدات بتكلفة 600 + عميل بحد 100000.
  void seedCycle() {
    inventory.receive(
        itemId: 'IT-A', qty: 10, unitCostMinor: 600, currency: 'SAR',
        branchId: 1, warehouseId: 1, actor: 'wh-1', at: at, docRef: 'r-1');
    customers.createCustomer(
        session: manager, actor: 'm-1', name: 'عميل الدورة', currency: 'SAR',
        creditLimitMinor: 100000);
  }

  test('معيار 1: دورة بيع آجلة كاملة (عميل + ضريبة + خصم + مرتجع + قبض) '
      'بميزان متوازن وسلسلة هاش سليمة وقيد فاتورة واحد متوازن بلقطة T5', () {
    seedCycle();

    // الفاتورة الآجلة: سطران، خصم فاتورة 13000، دفع نقد 34550 وبطاقة 20000 وآجل 80000.
    final invoice = sales.createInvoice(
      session: manager,
      actor: 'm-1',
      currency: 'SAR',
      at: at,
      branchId: 1,
      warehouseId: 1,
      customerId: 'CUST-000001',
      lines: const [
        InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 5, unitPriceMinor: 20000, costMinor: 0, vatBasisPoints: 1500),
        InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 3, unitPriceMinor: 10000, costMinor: 0, vatBasisPoints: 1500),
      ],
      invoiceDiscountMinor: 13000,
      payments: [
        PaymentLine(method: PaymentMethod.cash, amountMinor: 34550),
        PaymentLine(method: PaymentMethod.card, amountMinor: 20000),
      ],
    );
    // أرقام محسوبة: إجمالي 130000 − خصم 13000 + ضريبة 17550 = 134550.
    expect(invoice.id, 'INV-000001');
    expect(invoice.totalGrossMinor, 130000);
    expect(invoice.totalDiscountMinor, 13000);
    expect(invoice.totalNetMinor, 117000);
    expect(invoice.totalVatMinor, 17550);
    expect(invoice.totalMinor, 134550);
    expect(invoice.creditMinor, 80000);

    // قيد الفاتورة الواحد: متوازن ومشتمل على الإيراد والضريبة والتكلفة بلقطة T5.
    final invoiceEntry = db.journalEntries.singleWhere((e) => e.docId == 'INV-000001');
    expect(invoiceEntry.totalDebitMinor, invoiceEntry.totalCreditMinor);
    expect(invoiceEntry.totalDebitMinor, 152350); // 34550+20000+80000+13000+4800
    int amountOf(String account) => invoiceEntry.lines
        .where((l) => l.account == account)
        .fold(0, (a, l) => a + l.amountMinor);
    expect(amountOf('sales_revenue'), 130000);
    expect(amountOf('vat_payable'), 17550);
    expect(amountOf('inventory'), 4800, reason: 'تكلفة لقطة T5: (5+3)×600');
    expect(amountOf('cogs'), 4800);
    expect(amountOf('customer_CUST-000001'), 80000, reason: 'الذمة على حساب POS نفسه');
    expect(amountOf('sales_discount'), 13000);

    // الذمة المستحقة من القيود.
    expect(customers.outstandingOf('CUST-000001'), 80000);

    // مرتجع جزئي: وحدة واحدة من السطر الثاني (المباع 3 → تناسبي 9000+1350).
    final ret = returns.createSaleReturn(
      session: manager,
      actor: 'm-1',
      invoiceId: 'INV-000001',
      at: at,
      branchId: 1,
      warehouseId: 1,
      reason: 'وحدة تالفة',
      lines: const [SaleReturnLineInput(lineIndex: 1, qty: 1)],
    );
    expect(ret.totalRevenueMinor, 9000);
    expect(ret.totalVatMinor, 1350);
    expect(ret.totalCostMinor, 600);
    final returnEntry = db.journalEntries.singleWhere((e) => e.docId == 'RET-000001');
    expect(returnEntry.totalDebitMinor, returnEntry.totalCreditMinor);
    expect(returnEntry.totalDebitMinor, 10950); // 9000+1350+600
    expect(customers.outstandingOf('CUST-000001'), 69650);
    expect(db.items['IT-A']!.qty, 3, reason: '10 − 8 مبيعاً + 1 مرتجع');
    expect(db.items['IT-A']!.costMinor, 600, reason: 'د5: المرتجع لا يعيد تسعير WAC');

    // قبض جزئي 40000 ثم فحص الذمة المتبقية.
    receipts.receiveFromCustomer(
      session: manager, actor: 'm-1', customerId: 'CUST-000001',
      amountMinor: 40000, method: PaymentMethod.cash, at: at,
      branchId: 1, warehouseId: 1,
    );
    expect(customers.outstandingOf('CUST-000001'), 29650);

    // ميزان المراجعة الشامل متوازن وسلسلة الهاش سليمة، وكل سطر مالي في كل
    // القيود يحمل بُعدي الفرع والمستودع (القاعدتان 3 و4 — فحص Block D 3).
    final tb = TrialBalance.of(db.journalEntries);
    expect(tb.isBalanced, isTrue);
    tb.assertBalanced();
    for (final entry in db.journalEntries) {
      for (final line in entry.lines) {
        expect(line.branchId, greaterThan(0), reason: 'القاعدة 3: ${entry.docId}');
        expect(line.warehouseId, greaterThan(0), reason: 'القاعدة 3: ${entry.docId}');
      }
    }
    expect(db.audit.verify(), isTrue);
  });

  test('معيار 2: حد الائتمان في الخدمة — الفاتورة الآجلة المتجاوزة مرفوضة '
      'مهما كانت الصلاحيات وبنداء API مباشر (البند 9 من Block D)', () {
    seedCycle();
    customers.createCustomer(
        session: manager, actor: 'm-1', name: 'عميل الحد', currency: 'SAR',
        creditLimitMinor: 10000);

    // المدير يملك كل الصلاحيات ومع ذلك الرفض — الدليل على لا تجاوز إطلاقاً.
    expect(
      () => sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000002',
        lines: const [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 2, unitPriceMinor: 10000, costMinor: 0, vatBasisPoints: 1500)],
      ),
      throwsA(isA<CreditLimitExceededException>()),
    );

    // أمين المخزن (بلا صلاحية بيع أصلاً) يصطدم بحد الائتمان أولاً —
    // الدليل على أن الفرض قبل الصلاحيات في ترتيب الخدمة.
    final wh = UserSession(userId: 'wh-1', role: Role.warehouseKeeper, branchId: 1);
    expect(
      () => sales.createInvoice(
        session: wh, actor: 'wh-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000002',
        lines: const [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 2, unitPriceMinor: 10000, costMinor: 0, vatBasisPoints: 1500)],
      ),
      throwsA(isA<CreditLimitExceededException>()),
      reason: 'حد الائتمان يُفرض قبل فحص الصلاحية',
    );

    // العميل بحد صفر: لا بيع آجل إطلاقاً.
    customers.createCustomer(
        session: manager, actor: 'm-1', name: 'بلا آجل', currency: 'SAR',
        creditLimitMinor: 0);
    expect(
      () => sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1, customerId: 'CUST-000003',
        lines: const [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 1, unitPriceMinor: 100, costMinor: 0, vatBasisPoints: 0)],
      ),
      throwsA(isA<CreditLimitExceededException>()),
    );

    // بيع آجل داخل الحد يمر (80000 على حد 100000).
    seedCycle();
    final ok = sales.createInvoice(
      session: manager, actor: 'm-1', currency: 'SAR', at: at,
      branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
      lines: const [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 5, unitPriceMinor: 20000, costMinor: 0, vatBasisPoints: 1500)],
      invoiceDiscountMinor: 10000,
      payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 23500)],
    );
    expect(ok.creditMinor, 80000);
    expect(customers.outstandingOf('CUST-000001'), 80000);
  });

  test('معيار 3: مرتجع بيع بقيد عكسي متوازن يعكس الضريبة والإيراد والتكلفة '
      'ويعيد الكمية للمخزون، مرتبط بفاتورته، وفوق المباع مرفوض', () {
    seedCycle();
    sales.createInvoice(
      session: manager, actor: 'm-1', currency: 'SAR', at: at,
      branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
      lines: const [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 3, unitPriceMinor: 10000, costMinor: 0, vatBasisPoints: 1500)],
    );

    final ret = returns.createSaleReturn(
      session: manager, actor: 'm-1', invoiceId: 'INV-000001', at: at,
      branchId: 1, warehouseId: 1, reason: 'إرجاع كامل',
      lines: const [SaleReturnLineInput(lineIndex: 0, qty: 3)],
    );
    // الإغلاق النهائي الدقيق: 30000 إيراد + 4500 ضريبة + 1800 تكلفة.
    expect(ret.totalRevenueMinor, 30000);
    expect(ret.totalVatMinor, 4500);
    expect(ret.totalCostMinor, 1800);
    final entry = db.journalEntries.singleWhere((e) => e.docId == 'RET-000001');
    expect(entry.totalDebitMinor, entry.totalCreditMinor);
    expect(entry.totalDebitMinor, 36300);
    expect(db.items['IT-A']!.qty, 10, reason: 'الكمية عادت كاملة');
    expect(db.items['IT-A']!.costMinor, 600, reason: 'لا إعادة تسعير (د5)');

    // فوق المباع مرفوض — سطر واحد مباع 3 ومطلوب 4.
    seedCycle();
    sales.createInvoice(
      session: manager, actor: 'm-1', currency: 'SAR', at: at,
      branchId: 1, warehouseId: 1, customerId: 'CUST-000001',
      lines: const [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 3, unitPriceMinor: 10000, costMinor: 0, vatBasisPoints: 1500)],
    );
    expect(
      () => returns.createSaleReturn(
        session: manager, actor: 'm-1', invoiceId: 'INV-000001', at: at,
        branchId: 1, warehouseId: 1, reason: 'هجوم فوق المباع',
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 4)],
      ),
      throwsA(isA<ReturnQuantityExceededException>()),
    );
  });

  test('معيار 4: سلسلة الترقيم القانونية — متسلسلة بلا تكرار ولا إعادة '
      'استخدام، والفشل الذري لا يستهلك رقماً، والملغاة تحفظ رقمها', () {
    seedCycle();
    List<InvoiceLineSpec> oneLine(int price) => [
          InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 1, unitPriceMinor: price, costMinor: 0, vatBasisPoints: 0)
        ];

    final i1 = sales.createInvoice(session: manager, actor: 'm-1', currency: 'SAR', at: at, branchId: 1, warehouseId: 1, lines: oneLine(100), payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 100)]);
    final i2 = sales.createInvoice(session: manager, actor: 'm-1', currency: 'SAR', at: at, branchId: 1, warehouseId: 1, lines: oneLine(200), payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 200)]);
    final i3 = sales.createInvoice(session: manager, actor: 'm-1', currency: 'SAR', at: at, branchId: 1, warehouseId: 1, lines: oneLine(300), payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 300)]);
    expect([i1.id, i2.id, i3.id], ['INV-000001', 'INV-000002', 'INV-000003']);

    // الفشل الذري (مخزون ناقص) لا يستهلك رقماً — القرار الموثق في وثيقة القرار.
    expect(
      () => sales.createInvoice(
        session: manager, actor: 'm-1', currency: 'SAR', at: at,
        branchId: 1, warehouseId: 1,
        lines: [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 99, unitPriceMinor: 100, costMinor: 0, vatBasisPoints: 0)],
        payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 9900)],
      ),
      throwsA(isA<InsufficientStockException>()),
    );
    final i4 = sales.createInvoice(session: manager, actor: 'm-1', currency: 'SAR', at: at, branchId: 1, warehouseId: 1, lines: oneLine(400), payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 400)]);
    expect(i4.id, 'INV-000004', reason: 'الفشل لم يستهلك رقماً');

    // الإلغاء المنطقي يحفظ رقمه — الفجوة موثقة لا تُسد ولا يُعاد استخدامها.
    sales.voidInvoice(session: manager, actor: 'm-1', invoiceId: 'INV-000002', reason: 'خطأ إدخال');
    final i5 = sales.createInvoice(session: manager, actor: 'm-1', currency: 'SAR', at: at, branchId: 1, warehouseId: 1, lines: oneLine(500), payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 500)]);
    expect(i5.id, 'INV-000005', reason: 'لا إعادة استخدام لرقم ملغاة');
    expect(db.invoices.any((inv) => inv.id == 'INV-000002'), isTrue,
        reason: 'الملغاة تبقى في الجدول برقمها (القاعدة 2)');

    // بلا تكرار: كل الأرقام مميزة.
    final ids = db.invoices.map((inv) => inv.id).toSet();
    expect(ids.length, db.invoices.length);
  });

  test('معيار 5: requireIntMoney وحساب الضريبة بالوحدة الصغرى في كل مسارات '
      'T8، ومجموع السطور = الإجمالي بالضبط بذرّية', () {
    // المثال المرجعي الموثق في البطاقة: 100000 بضريبة 15% → 15000 وإجمالي 115000.
    final ref = Invoice.build(
      id: 'INV-REF', at: at, branchId: 1, warehouseId: 1, currency: 'SAR',
      specs: const [InvoiceLineSpec(itemId: 'X', itemName: 'X', qty: 1, unitPriceMinor: 100000, costMinor: 0, vatBasisPoints: 1500)],
      payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 115000)],
    );
    expect(ref.totalVatMinor, 15000);
    expect(ref.totalMinor, 115000);

    // توزيع بلا فجوة على سطور بأرصدة تقريب: 334 و333 → 50+50 = 100 بالضبط.
    final gap = Invoice.build(
      id: 'INV-GAP', at: at, branchId: 1, warehouseId: 1, currency: 'SAR',
      specs: const [
        InvoiceLineSpec(itemId: 'X', itemName: 'X', qty: 1, unitPriceMinor: 334, costMinor: 0, vatBasisPoints: 1500),
        InvoiceLineSpec(itemId: 'X', itemName: 'X', qty: 1, unitPriceMinor: 333, costMinor: 0, vatBasisPoints: 1500),
      ],
      payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 767)],
    );
    final lineVatSum = gap.lines.fold(0, (a, l) => a + l.vatMinor);
    expect(gap.lines[0].vatMinor, 50);
    expect(gap.lines[1].vatMinor, 50);
    expect(gap.totalVatMinor, lineVatSum, reason: 'مجموع ضريبة السطور = ضريبة الإجمالي بالضبط');

    // توزيع خصم الفاتورة بلا فجوة: 100 على صافٍ 333/334/333 → 33/34/33.
    final alloc = Invoice.build(
      id: 'INV-ALLOC', at: at, branchId: 1, warehouseId: 1, currency: 'SAR',
      specs: const [
        InvoiceLineSpec(itemId: 'X', itemName: 'X', qty: 1, unitPriceMinor: 333, costMinor: 0, vatBasisPoints: 1500),
        InvoiceLineSpec(itemId: 'X', itemName: 'X', qty: 1, unitPriceMinor: 334, costMinor: 0, vatBasisPoints: 1500),
        InvoiceLineSpec(itemId: 'X', itemName: 'X', qty: 1, unitPriceMinor: 333, costMinor: 0, vatBasisPoints: 1500),
      ],
      invoiceDiscountMinor: 100,
      payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 1035)],
    );
    final shareSum = alloc.lines.fold(0, (a, l) => a + l.invoiceDiscountShareMinor);
    expect([alloc.lines[0].invoiceDiscountShareMinor, alloc.lines[1].invoiceDiscountShareMinor, alloc.lines[2].invoiceDiscountShareMinor], [33, 34, 33]);
    expect(shareSum, 100, reason: 'مجموع النصيب = خصم الفاتورة بالضبط (بلا فجوة)');
    expect(alloc.totalDiscountMinor, 100);
    expect(alloc.lines.every((l) => l.netMinor == 300), isTrue);

    // بوابة double في مسارات T8 — نمط د1 الموثق: بوابة البناء الزمنية
    // تلتقط العشري أثناء بناء الوسائط (تُستدعى داخل إغلاق — المخاطرة 4).
    expect(
      () => IntAudit.requireIntMoney(15.2, name: 'amountMinor'),
      throwsA(isA<DoubleMoneyForbiddenException>()),
    );
    expect(
      () => IntAudit.requirePositive(0, name: 'amountMinor'),
      throwsArgumentError,
      reason: 'الصفر مرفوض في مسارات القبض (إغلاق ق8)',
    );
    expect(
      () => PaymentLine(method: PaymentMethod.cash, amountMinor: 15.2),
      throwsA(isA<DoubleMoneyForbiddenException>()),
      reason: 'تمرير double يرمي أثناء بناء خط الدفع نفسه',
    );
    expect(
      () => Invoice.build(
        id: 'INV-D', at: at, branchId: 1, warehouseId: 1, currency: 'SAR',
        specs: const [InvoiceLineSpec(itemId: 'X', itemName: 'X', qty: 1, unitPriceMinor: 100, costMinor: 0, vatBasisPoints: 0)],
        invoiceDiscountMinor: 5.5,
      ),
      throwsA(isA<DoubleMoneyForbiddenException>()),
    );
    expect(
      () => customers.createCustomer(
        session: manager, actor: 'm-1', name: 'حد عشري', currency: 'SAR',
        creditLimitMinor: 100.5,
      ),
      throwsA(isA<DoubleMoneyForbiddenException>()),
      reason: 'حد الائتمان بالوحدة الصغرى حصراً — العشري يرفضه بوابة البناء',
    );
  });

  test('T8 إضافي: م1 على القراءة + حذف العميل عند صفر رصيد + تكامل POS', () {
    seedCycle();
    final invoice = sales.createInvoice(
      session: manager, actor: 'm-1', currency: 'SAR', at: at,
      branchId: 1, warehouseId: 1, customerId: 'CUST-000001', shiftId: 'shift-1',
      lines: const [InvoiceLineSpec(itemId: 'IT-A', itemName: 'IT-A', qty: 1, unitPriceMinor: 5000, costMinor: 0, vatBasisPoints: 1500)],
      payments: [PaymentLine(method: PaymentMethod.cash, amountMinor: 5750)],
    );

    // تكامل POS: النقد على درج الوردية والآجل على نفس حساب customer_<id>.
    final entry = db.journalEntries.singleWhere((e) => e.docId == invoice.id);
    expect(entry.posShiftId, 'shift-1');
    expect(entry.lines.any((l) => l.account == 'pos_cash' && l.amountMinor == 5750), isTrue);

    // حذف العميل بعد تصفير ذمته مسموح، والقراءة تطبق الحذف (نمط م1).
    customers.softDeleteCustomer(
        session: manager, actor: 'm-1', customerId: 'CUST-000001', reason: 'إغلاق حساب');
    expect(
      () => customers.getCustomer('CUST-000001'),
      throwsA(isA<DeletedEntityException>()),
    );

    // إلغاء فاتورة ثم م1: القراءة ترفض والمال يبقى من القيود (د10).
    sales.voidInvoice(session: manager, actor: 'm-1', invoiceId: invoice.id, reason: 'تجربة م1');
    expect(
      () => sales.getInvoice(invoice.id),
      throwsA(isA<DeletedEntityException>()),
    );
    expect(TrialBalance.of(db.journalEntries).isBalanced, isTrue);
    expect(db.audit.verify(), isTrue);
  });
}
