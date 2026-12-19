/// اختبارات المبيعات متعددة العملات والدفعات المرتبطة بالصناديق — واجهة 2026.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  late InventoryService inventory;
  late SalesService sales;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final cashier = UserSession(userId: 'كاشير-1', role: Role.cashier, branchId: 1);
  final accountant = UserSession(userId: 'محاسب-1', role: Role.accountant, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    sales = SalesService(db, inventory, cash);
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      inventory.receive(
        itemId: 'IT-1',
        qty: 10,
        unitCostMinor: 900,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: manager.userId,
        at: at,
        docRef: 'seed-1',
      );
    });
  });

  test('بيع نقدي: يصرف المخزون بلقطة التكلفة (د4) ويدخل الصندوق وفاتورة تحمل العملة والسعر', () {
    db.run('sale', (db) {
      final invoice = sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 3, unitPriceMinor: 150000)],
        registerId: 'R-SYP',
        currencyCode: 'SYP',
        exchangeRateMicro: 1000000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      expect(invoice.currencyCode, 'SYP');
      expect(invoice.exchangeRateMicro, 1000000);
      expect(invoice.totalMinor, 450000);
      expect(invoice.status, SalesInvoiceStatus.paid);
      expect(invoice.lines.first.costSnapshotMinor, 900, reason: 'لقطة تكلفة اللحظة');
      expect(db.items['IT-1']!.qty, 7);
      expect(cash.requireActive('R-SYP').balanceMinor, 450000);
    });
    final entries = db.journalEntries
        .where((e) => e.docType == 'cash-sale')
        .toList();
    expect(entries.length, 2,
        reason: 'قيد التحصيل والإيراد + قيد تكلفة البضاعة المبيعة (T11)');
    for (final e in entries) {
      expect(e.totalDebitMinor, e.totalCreditMinor, reason: 'متوازن بالبناء');
    }
    expect(
      entries.any((e) => e.lines.any((l) => l.account == 'cogs')),
      isTrue,
      reason: 'قيد COGS مستقل متوازن على كل بيع',
    );
    expect(db.payments.single.invoiceRef, startsWith('INV-'));
    expect(db.audit.verify(), isTrue);
  });

  test('بيع نقدي بعملة مخالفة لعملة الصندوق: ثلاثة قيود متوازنة وتحويل بالسعر', () {
    db.run('seed-usd', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-USD',
        name: 'صندوق الدولار',
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    db.run('sale-fx', (db) {
      // فاتورة بالليرة تحصّل في صندوق الدولار: 145000 وحدة مصغرة = 1,450 ل.س
      // = 0.1\$ = 10 وحدات مصغرة دولار.
      final invoice = sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 1, unitPriceMinor: 145000)],
        registerId: 'R-USD',
        currencyCode: 'SYP',
        exchangeRateMicro: 1000000,
        rateToRegisterCurrencyMicro: CurrencyExchange.inverseRateMicro(14500000000),
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      expect(invoice.currencyCode, 'SYP', reason: 'عملة الفاتورة محفوظة كما هي');
      // roundHalfUpDiv(145000 × 69, 1e6) = 10,005,000 ÷ 1e6 = 10.005 → 10.
      expect(cash.requireActive('R-USD').balanceMinor, 10);
    });
    final saleEntries =
        db.journalEntries.where((e) => e.docType == 'cash-sale').toList();
    expect(saleEntries.length, 3,
        reason: 'قيد البيع بعملة الفاتورة + قيد التحصيل بعملة الصندوق + قيد COGS (T11)');
    for (final e in saleEntries) {
      expect(e.totalDebitMinor, e.totalCreditMinor);
    }
    expect(
      saleEntries.any((e) => e.lines.any((l) => l.account == 'cogs')),
      isTrue,
      reason: 'قيد COGS مستقل متوازن على كل بيع حتى المتحول',
    );
    expect(TrialBalance.of(db.journalEntries).isBalanced, isTrue);
    expect(db.audit.verify(), isTrue);
  });

  test('بيع آجل: مدين العملاء بلا صندوق، ثم تحصيل لاحق بالسعر المعتمد', () {
    db.run('credit', (db) {
      final invoice = sales.sellCredit(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 2, unitPriceMinor: 120000)],
        customerId: 'C-9',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      expect(invoice.status, SalesInvoiceStatus.credit);
      expect(invoice.remainingMinor, 240000);
    });
    db.run('settle', (db) {
      cash.deposit(session: accountant, registerId: 'R-SYP', amountMinor: 500000, memo: 'تمويل', at: at);
      final paid = sales.paySalesInvoice(
        session: accountant,
        invoiceId: 'INV-1',
        registerId: 'R-SYP',
        at: at,
      );
      expect(paid.status, SalesInvoiceStatus.paid);
      expect(cash.requireActive('R-SYP').balanceMinor, 500000 + 240000);
    });
    expect(TrialBalance.of(db.journalEntries).isBalanced, isTrue);
    expect(db.audit.verify(), isTrue);
  });

  test('المخزون الناقص يُرفض قبل أي كتابة — لا فاتورة ولا سطر تدقيق', () {
    final auditBefore = db.audit.length;
    expect(
      () => db.run('fail', (db) => sales.sellCash(
            session: cashier,
            items: [(itemId: 'IT-1', qty: 99, unitPriceMinor: 150000)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsA(isA<InsufficientStockException>()),
    );
    expect(db.audit.length, auditBefore, reason: 'لا سطر تدقيق لعملية فشلت');
    expect(db.salesInvoices.isEmpty, isTrue);
    expect(db.items['IT-1']!.qty, 10);
    expect(cash.requireActive('R-SYP').balanceMinor, 0);
    expect(db.peekSequence('sales-invoice'), 0, reason: 'العداد لا يُستهلك عند الفشل');
  });

  test('double في السعر مرفوض فوراً (القاعدة 1)', () {
    // النوع int في توقيع الأسطر يمنع double وقت التجميع؛ والقيمة العشرية
    // القادمة ديناميكياً (JSON/شبكة) تُمسك في بوابة IntAudit وقت التشغيل.
    expect(
      () => IntAudit.requireIntMoney(150.5, name: 'unitPriceMinor'),
      throwsA(isA<DoubleMoneyForbiddenException>()),
    );
    expect(
      () => IntAudit.requireSignedInt(150.5, name: 'unitPriceMinor'),
      throwsA(isA<DoubleMoneyForbiddenException>()),
    );
  });
}
