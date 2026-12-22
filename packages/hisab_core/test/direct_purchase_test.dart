/// اختبارات فاتورة الشراء المباشر — تجاوز دورة P2P (واجهة 2026 — 6.6.0).
///
/// تغطي: السداد النقدي بنفس العملة وبعملة مخالفة، الآجل وسداده اللاحق،
/// الصلاحيات (حجب الكاشير كلياً)، الفترة المقفلة، الرصيد الناقص، ختم
/// معلومات آخر شراء أجنبي، ومحرك التسعير الثابت والهامش.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  late InventoryService inventory;
  late DirectPurchaseService direct;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final accountant = UserSession(userId: 'محاسب-1', role: Role.accountant, branchId: 1);
  final warehouse = UserSession(userId: 'أمين-1', role: Role.warehouseKeeper, branchId: 1);
  final cashier = UserSession(userId: 'كاشير-1', role: Role.cashier, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    direct = DirectPurchaseService(db, inventory, cash);
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-USD',
        name: 'صندوق الدولار',
        currencyCode: 'USD',
        openingBalanceMinor: 1000000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      // رصيد افتتاحي لصنف لحساب المتوسط المرجح (د3) بعملة الفاتورة.
      inventory.receive(
        itemId: 'IT-1',
        qty: 100,
        unitCostMinor: 900,
        currency: 'USD',
        branchId: 1,
        warehouseId: 1,
        actor: manager.userId,
        at: at,
        docRef: 'seed-1',
      );
    });
  });

  test('الشراء النقدي بنفس العملة: استلام يحدّث WAC فوراً (د3) والصندوق يُخصم وقيد متوازن', () {
    db.run('dp-cash', (db) {
      final invoice = direct.createDirectPurchase(
        session: manager,
        supplierId: 'SUP-1',
        items: [(itemId: 'IT-1', qty: 100, unitCostMinor: 1200)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.cash,
        registerId: 'R-USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      expect(invoice.id, 'DP-1');
      expect(invoice.totalMinor, 120000);
      expect(invoice.paymentModeLabel, 'نقد فوري');
      expect(invoice.isSettled, isTrue, reason: 'النقدية مسددة عند الإنشاء');
      expect(invoice.paidInRegisterMinor, 120000);
      // د3: (100×900 + 100×1200) ÷ 200 = 1050 فوراً.
      expect(db.items['IT-1']!.costMinor, 1050);
      expect(db.items['IT-1']!.qty, 200);
      expect(cash.requireActive('R-USD').balanceMinor, 1000000 - 120000);
    });
    final tb = TrialBalance.of(db.journalEntries);
    expect(tb.isBalanced, isTrue, reason: 'قيد الشراء المباشر متوازن بالبناء');
    expect(tb.balanceOf('inventory'), 120000,
        reason: 'بذرة الخط الأساس حركة بلا قيد — المخزون بقيمة الفاتورة حصراً');
    expect(db.payments.single.direction, PaymentDirection.outgoing);
    expect(db.audit.verify(), isTrue);
  });

  test('الشراء النقدي بعملة مخالفة لعملة الصندوق: سعر معتمد يحوّل والقيدان متوازنان', () {
    db.run('fx', (db) {
      cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 15000000000, // 15000 ل.س لكل دولار.
        at: at,
      );
      cash.createRegister(
        session: manager,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 500000000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    db.run('dp-fx', (db) {
      final invoice = direct.createDirectPurchase(
        session: warehouse,
        supplierId: 'SUP-2',
        items: [(itemId: 'IT-1', qty: 10, unitCostMinor: 100)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.cash,
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      // 1000 ميسم دولار (10×100) = 10 دولارات = 150000 ميسم ليرة بسعر 15000.
      expect(invoice.paidInRegisterMinor, 150000);
      expect(invoice.cashRateToRegisterMicro, 15000000000);
      expect(cash.requireActive('R-SYP').balanceMinor, 500000000 - 150000);
    });
    final tb = TrialBalance.of(db.journalEntries);
    expect(tb.isBalanced, isTrue, reason: 'قيدا fx-transfer متوازنان بالبناء');
    expect(tb.balanceOf('inventory'), 1000);
    expect(db.audit.verify(), isTrue);
  });

  test('الشراء الآجل: دائن مورد ثم سداد لاحق بصندوق يُصفّر الدائن ويُخصم الصندوق', () {
    db.run('dp-credit', (db) {
      final invoice = direct.createDirectPurchase(
        session: warehouse,
        supplierId: 'SUP-3',
        items: [(itemId: 'IT-1', qty: 50, unitCostMinor: 1100)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      expect(invoice.cashRegisterId, isNull);
      expect(invoice.isSettled, isFalse);
      expect(cash.requireActive('R-USD').balanceMinor, 1000000,
          reason: 'الآجل لا يمس الصندوق عند الإنشاء');
    });
    final tb1 = TrialBalance.of(db.journalEntries);
    expect(tb1.balanceOf('accounts-payable-SUP-3'), 55000,
        reason: 'دائن المورد بقيمة الفاتورة');
    db.run('settle', (db) {
      final settled = direct.payDirectPurchase(
        session: accountant,
        invoiceId: 'DP-1',
        registerId: 'R-USD',
        at: at,
      );
      expect(settled.isSettled, isTrue);
      expect(settled.settledInRegisterMinor, 55000);
      expect(cash.requireActive('R-USD').balanceMinor, 1000000 - 55000);
    });
    final tb2 = TrialBalance.of(db.journalEntries);
    expect(tb2.isBalanced, isTrue);
    expect(tb2.balanceOf('accounts-payable-SUP-3'), 0,
        reason: 'المورد سُدد: دائن ثم مدين نفس القيمة');
    expect(tb2.balanceOf('inventory'), 55000);
    expect(db.audit.verify(), isTrue);
  });

  test('الصلاحيات: الكاشير محجوب كلياً عن الإنشاء، وأمين المخزن لا يسدد الآجل', () {
    expect(
      () => db.run('deny-cashier', (db) {
        direct.createDirectPurchase(
          session: cashier,
          supplierId: 'SUP-4',
          items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
          currencyCode: 'USD',
          paymentMode: DirectPurchasePaymentMode.credit,
          branchId: 1,
          warehouseId: 1,
          at: at,
        );
      }),
      throwsA(isA<PermissionDeniedException>()),
      reason: 'حارس المصفوفة يثبت سطح الكاشير حرفاً بحرف',
    );
    db.run('dp-credit-2', (db) {
      direct.createDirectPurchase(
        session: warehouse,
        supplierId: 'SUP-4',
        items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    expect(
      () => db.run('deny-settle', (db) => direct.payDirectPurchase(
            session: warehouse,
            invoiceId: 'DP-1',
            registerId: 'R-USD',
            at: at,
          )),
      throwsA(isA<PermissionDeniedException>()),
      reason: 'سداد الآجل صلاحية محاسبية (settlePayment)',
    );
    // أمين المخزن يُقبل في الإنشاء (سبق ونَجح أعلاه) والمحاسب في السداد.
    db.run('settle-ok', (db) => direct.payDirectPurchase(
          session: accountant,
          invoiceId: 'DP-1',
          registerId: 'R-USD',
          at: at,
        ));
    expect(db.audit.verify(), isTrue);
  });

  test('الرفض المسبق: فاتورة بلا أسطر، نقد بلا صندوق، رصيد ناقص، ومخالفات الأبعاد', () {
    expect(
      () => db.run('deny-empty', (db) => direct.createDirectPurchase(
            session: manager,
            supplierId: 'SUP-1',
            items: [],
            currencyCode: 'USD',
            paymentMode: DirectPurchasePaymentMode.credit,
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsArgumentError,
    );
    expect(
      () => db.run('deny-no-register', (db) => direct.createDirectPurchase(
            session: manager,
            supplierId: 'SUP-1',
            items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
            currencyCode: 'USD',
            paymentMode: DirectPurchasePaymentMode.cash,
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsArgumentError,
      reason: 'السداد النقدي يتطلب صندوقاً',
    );
    expect(
      () => db.run('deny-poor', (db) => direct.createDirectPurchase(
            session: manager,
            supplierId: 'SUP-1',
            items: [(itemId: 'IT-1', qty: 1000000, unitCostMinor: 5000)],
            currencyCode: 'USD',
            paymentMode: DirectPurchasePaymentMode.cash,
            registerId: 'R-USD',
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsA(isA<InsufficientCashException>()),
    );
    expect(
      () => db.run('deny-dims', (db) => direct.createDirectPurchase(
            session: manager,
            supplierId: 'SUP-1',
            items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
            currencyCode: 'USD',
            paymentMode: DirectPurchasePaymentMode.credit,
            branchId: 0,
            warehouseId: 1,
            at: at,
          )),
      throwsStateError,
    );
    expect(db.directPurchaseInvoices, isEmpty,
        reason: 'الرفض المسبق لا يترك أثراً — فشل المعاملة يزيل صفوفها');
    expect(db.audit.verify(), isTrue);
  });

  test('عملة الصندوق مخالفة بلا سعر معتمد → رفض برسالة عربية واضحة', () {
    db.run('syp-register', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 500000000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    expect(
      () => db.run('deny-no-rate', (db) => direct.createDirectPurchase(
            session: manager,
            supplierId: 'SUP-1',
            items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
            currencyCode: 'USD',
            paymentMode: DirectPurchasePaymentMode.cash,
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsArgumentError,
    );
  });

  test('الفترة المقفلة محاسبياً ترفض الإنشاء والسداد معاً برسالة عربية', () {
    final periods = PeriodLockingService();
    final locked = DirectPurchaseService(db, inventory, cash, periods: periods);
    db.run('dp-credit-3', (db) {
      direct.createDirectPurchase(
        session: warehouse,
        supplierId: 'SUP-5',
        items: [(itemId: 'IT-1', qty: 5, unitCostMinor: 200)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    periods.closePeriod('2026-12');
    expect(
      () => db.run('deny-create-locked', (db) => locked.createDirectPurchase(
            session: manager,
            supplierId: 'SUP-5',
            items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 200)],
            currencyCode: 'USD',
            paymentMode: DirectPurchasePaymentMode.credit,
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsA(isA<PeriodClosedException>()),
    );
    expect(
      () => db.run('deny-settle-locked', (db) => locked.payDirectPurchase(
            session: accountant,
            invoiceId: 'DP-1',
            registerId: 'R-USD',
            at: at,
          )),
      throwsA(isA<PeriodClosedException>()),
    );
  });

  test('السداد المكرر والنقدي المزيف يُرفضان — المرحَّل يُعكس لا يُعدل', () {
    db.run('dp-credit-4', (db) {
      direct.createDirectPurchase(
        session: warehouse,
        supplierId: 'SUP-6',
        items: [(itemId: 'IT-1', qty: 2, unitCostMinor: 300)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    db.run('dp-cash-2', (db) {
      direct.createDirectPurchase(
        session: manager,
        supplierId: 'SUP-6',
        items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 300)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.cash,
        registerId: 'R-USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    db.run('settle-1', (db) => direct.payDirectPurchase(
          session: accountant,
          invoiceId: 'DP-1',
          registerId: 'R-USD',
          at: at,
        ));
    expect(
      () => db.run('deny-double-settle', (db) => direct.payDirectPurchase(
            session: accountant,
            invoiceId: 'DP-1',
            registerId: 'R-USD',
            at: at,
          )),
      throwsStateError,
    );
    expect(
      () => db.run('deny-cash-settle', (db) => direct.payDirectPurchase(
            session: accountant,
            invoiceId: 'DP-2',
            registerId: 'R-USD',
            at: at,
          )),
      throwsStateError,
      reason: 'النقدية سُددت عند الشراء — لا سداد ثانٍ',
    );
  });

  test('ختم آخر شراء أجنبي على الصنف: التكلفة بعملة الفاتورة وسعر الصرف المعتمد نحو الأساس', () {
    db.run('fx-base', (db) {
      // العملة الأساسية للمتجر ل.س افتراضياً — نعتمد سعر الدولار نحوها.
      cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: db.baseCurrencyCode,
        rateMicro: 15000000000,
        at: at,
      );
    });
    db.run('dp-foreign', (db) {
      direct.createDirectPurchase(
        session: warehouse,
        supplierId: 'SUP-7',
        items: [(itemId: 'IT-2', qty: 20, unitCostMinor: 250)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    final item = db.items['IT-2']!;
    expect(item.wacCurrencyCode, 'USD', reason: 'عملة WAC تتبع عملة الفاتورة');
    expect(item.lastPurchaseForeignCostMinor, 250);
    expect(item.lastPurchaseRateMicro, 15000000000);
    expect(db.audit.verify(), isTrue);
  });

  test('جولة النسخ الاحتياطي: فاتورة الشراء المباشر والسداد يُستعادان كما هما', () {
    db.run('dp-for-backup', (db) {
      direct.createDirectPurchase(
        session: warehouse,
        supplierId: 'SUP-8',
        items: [(itemId: 'IT-1', qty: 30, unitCostMinor: 150)],
        currencyCode: 'USD',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    db.run('settle-for-backup', (db) => direct.payDirectPurchase(
          session: accountant,
          invoiceId: 'DP-1',
          registerId: 'R-USD',
          at: at,
        ));
    final json = BackupService(db).exportBackup(session: manager);
    // قاعدة مستقلة تُستعاد فيها النسخة — لضمان الاستبدال الذرّي الكامل.
    final restoredDb = InMemoryDb();
    final restoredCash = CashRegisterService(restoredDb);
    final restoredInventory = InventoryService(restoredDb);
    final restoredDirect =
        DirectPurchaseService(restoredDb, restoredInventory, restoredCash);
    restoredDb.run('restore', (db) {
      BackupService(restoredDb).restoreBackup(session: manager, json: json);
    });
    final restored = restoredDb.directPurchaseInvoices['DP-1']!;
    expect(restored.supplierId, 'SUP-8');
    expect(restored.totalMinor, 4500);
    expect(restored.paymentMode, DirectPurchasePaymentMode.credit);
    expect(restored.isSettled, isTrue);
    expect(restored.settledRegisterId, 'R-USD');
    expect(restored.settledInRegisterMinor, 4500);
    expect(restoredDb.journalEntries.length, db.journalEntries.length);
    expect(restoredDb.audit.verify(), isTrue);
    // والخدمة فوق القاعدة المستعادة تعمل: سداد مكرر يُرفض كما في الأصل.
    expect(
      () => restoredDb.run('deny-settle-restored', (db) =>
          restoredDirect.payDirectPurchase(
            session: accountant,
            invoiceId: 'DP-1',
            registerId: 'R-USD',
            at: at,
          )),
      throwsStateError,
    );
  });

  test('محرك التسعير الثابت: السعر الثابت يتقدم على سعر المفرد والهامش يُحسب عليه والسالب لا يمنع البيع', () {
    db.run('pricing', (db) {
      inventory.defineItem(
        session: manager,
        itemId: 'IT-1',
        name: 'صنف التجربة',
        currency: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
        retailPriceMinor: 2000,
        isFixedPrice: true,
        fixedSellingPriceMinor: 1500,
      );
    });
    final item = db.items['IT-1']!;
    expect(item.hasFixedPrice, isTrue);
    expect(item.effectiveSellingPriceMinor, 1500,
        reason: 'السعر الثابت المعتمد يتقدم على سعر المفرد');
    expect(item.unitMarginMinor, 1500 - 900,
        reason: 'الهامش على آخر تكلفة WAC بعد بذرة الخط الأساس (100×900)');
    expect(item.isNegativeMargin, isFalse);
    expect(
      () => db.run('deny-fixed-zero', (db) => inventory.defineItem(
            session: manager,
            itemId: 'IT-1',
            name: 'صنف التجربة',
            currency: 'USD',
            branchId: 1,
            warehouseId: 1,
            at: at,
            isFixedPrice: true,
            fixedSellingPriceMinor: 0,
          )),
      throwsArgumentError,
      reason: 'السعر الثابت المفعّل يجب أن يكون أكبر من صفر',
    );
    db.run('negative-margin', (db) {
      inventory.defineItem(
        session: manager,
        itemId: 'IT-1',
        name: 'صنف التجربة',
        currency: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
        isFixedPrice: false,
        retailPriceMinor: 500,
      );
    });
    final loose = db.items['IT-1']!;
    expect(loose.hasFixedPrice, isFalse,
        reason: 'إلغاء التفعيل يعيد سعر المفرد');
    expect(loose.effectiveSellingPriceMinor, 500);
    expect(loose.unitMarginMinor, 500 - 900);
    expect(loose.isNegativeMargin, isTrue,
        reason: 'الهامش السالب يُنذر للعرض ولا يمنع البيع قراراً');
  });
}
