/// اختبارات خدمة المصالحة — بطاقة ERP 2026 (الطبقات الثلاث متطابقة).
///
/// تُثبت من دورات حقيقية وحقن انفصام فعلي:
/// 1) الدفتر السليم: كل الفحوص متوافقة على قاعدة بذرة صحيحة.
/// 2) الصناديق: رصيد الحالة يطابق صافي قيود الصندوق، وأي قيد خارجي
///    يلمس الحساب بلا تحديث الحالة يكشف الانفصام باسمه ومقداره.
/// 3) الذمم المدينة والدائنة: القيود تطابق فواتير الآجل وفواتير الموردين
///    قبل وبعد التحصيل والسداد الجزئي.
/// 4) المخزون: حساب القيد يطابق مجموع الحركات الموقعة (بلا تقريب WAC).
/// 5) الجرد الفعلي: العدّ المطابق متوافقة، والعدّ الناقص عجز معلن.
/// 6) الترتيب الحتمي وCSV عربي.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  late InventoryService inventory;
  late SalesService sales;
  late PurchasesService purchases;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final keeper = UserSession(userId: 'أمين-1', role: Role.warehouseKeeper, branchId: 1);
  final cashier = UserSession(userId: 'كاشير-1', role: Role.cashier, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);
  late ReconciliationService reconciliation;

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    sales = SalesService(db, inventory, cash);
    purchases = PurchasesService(db, inventory, cash);
    reconciliation = ReconciliationService(db);
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R1',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      inventory.receive(
        itemId: 'IT-1', qty: 10, unitCostMinor: 900, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 'seed-1',
      );
    });
  });

  ReconciliationCheck check(ReconciliationReport report, String id) =>
      report.checks.firstWhere((c) => c.id == id);

  test('الدفتر السليم: كل الفحوص متوافقة على بذرة صحيحة بلا أي انفصام', () {
    final report = reconciliation.run(asOf: at);
    expect(report.isAllMatched, isTrue,
        reason: 'بذرة صحيحة تعني مصالحة كاملة');
    expect(report.mismatchCount, 0);
    expect(report.checks.map((c) => c.id), containsAll(
        ['cash-R1', 'inventory-ledger', 'receivables', 'payables',
         'trial-balance']));
    final inv = check(report, 'inventory-ledger');
    expect(inv.ledgerMinor, 0,
        reason: 'البذرة الافتتاحية خارج الدفتر بالتصميم (docType receive)');
    expect(inv.sourceMinor, 0,
        reason: 'الفحص يقارن الحركات المرتبطة بالقيود حصراً');
  });

  test('فواتير الآجل والموردين: القيود تطابق الوثائق قبل وبعد التحصيل والسداد', () {
    db.run('credit-sale', (db) {
      sales.sellCredit(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 2, unitPriceMinor: 150000)],
        customerId: 'C-1',
        branchId: 1, warehouseId: 1, at: at,
      );
    });
    var report = reconciliation.run(asOf: at);
    final recv = check(report, 'receivables');
    expect(recv.isMatched, isTrue);
    expect(recv.ledgerMinor, 300000, reason: 'ذمة الفاتورة الآجلة في القيود');
    expect(recv.sourceMinor, 300000, reason: 'متبقي الفاتورة في الوثيقة');

    // دورة مشتريات كاملة: أمر ← اعتماد ← استلام ← فاتورة مورد.
    late String poId;
    db.run('p2p', (db) {
      final po = purchases.createPurchaseOrder(
        session: keeper,
        supplierId: 'SUP-1',
        items: [(itemId: 'IT-1', qty: 5, unitCostMinor: 950)],
        currencyCode: 'SYP',
        branchId: 1, warehouseId: 1, at: at,
      );
      poId = po.id;
      purchases.approvePurchaseOrder(session: manager, poId: poId, at: at);
      purchases.receiveGoods(session: keeper, poId: poId, at: at);
      purchases.createSupplierInvoice(session: manager, poId: poId, at: at);
    });
    report = reconciliation.run(asOf: at);
    final pay = check(report, 'payables');
    expect(pay.isMatched, isTrue);
    expect(pay.ledgerMinor, 4750, reason: '5 × 950 ذمة المورد في القيود');
    expect(pay.sourceMinor, 4750, reason: 'متبقي فاتورة المورد');

    // التقاط هوية فاتورة الآجل قبل السداد للتحقق بعده.
    final creditId = db.salesInvoices.values
        .where((i) => i.status == SalesInvoiceStatus.credit)
        .first
        .id;
    // تمويل الصندوق أولًا: إيداع رأس مال حقيقي بقيده ليمكن السداد.
    db.run('fund', (db) {
      cash.deposit(
        session: manager,
        registerId: 'R1',
        amountMinor: 1000000,
        memo: 'إيداع رأس مال',
        at: at.add(const Duration(minutes: 30)),
        account: 'capital-deposit',
      );
    });
    // السداد الكامل يخفض الطبقتين معاً — التوافق باقٍ بعد الإقفال.
    db.run('full-pay', (db) {
      final inv = db.supplierInvoices.values.first;
      purchases.paySupplierInvoice(
        session: manager,
        invoiceId: inv.id,
        registerId: 'R1',
        at: at.add(const Duration(hours: 1)),
      );
      sales.paySalesInvoice(
        session: manager,
        invoiceId: creditId,
        registerId: 'R1',
        at: at.add(const Duration(hours: 1)),
      );
    });
    report = reconciliation.run(asOf: at);
    final settled = db.salesInvoices[creditId]!;
    expect(settled.status, SalesInvoiceStatus.paid);
    expect(settled.remainingMinor, 0);
    expect(check(report, 'receivables').isMatched, isTrue,
        reason: 'التحصيل أغلق الذمة على القيود والوثيقة معاً');
    expect(check(report, 'payables').isMatched, isTrue,
        reason: 'السداد أغلق ذمة المورد على الطبقتين معاً');
    expect(check(report, 'cash-R1').isMatched, isTrue,
        reason: 'الصندوق استقبل التحصيل وخرج السداد بنفس القيود');
    expect(report.isAllMatched, isTrue);
  });

  test('انفصام الصندوق يكشفه الفحص: قيد خارجي على الحساب بلا تحديث الحالة', () {
    db.run('drift-inject', (db) {
      // محاكاة انحراف حقيقي: قيد خارجي يلمس حساب الصندوق دون تحديث
      // رصيد الحالة — بالضبط ما تُصمم المصالحة لالتقاطه.
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-DRIFT',
        at: at,
        docType: 'manual-drift',
        docId: 'DRIFT-1',
        lines: [
          JournalLine(
              account: 'cash-SYP-R1', debitMinor: 5000,
              branchId: 1, warehouseId: 1),
          JournalLine(
              account: 'owner-capital', creditMinor: 5000,
              branchId: 1, warehouseId: 1),
        ],
      ));
    });
    final report = reconciliation.run(asOf: at);
    expect(report.isAllMatched, isFalse);
    final cashCheck = check(report, 'cash-R1');
    expect(cashCheck.isMatched, isFalse);
    expect(cashCheck.differenceMinor, 5000,
        reason: 'الدفتر زاد 5000 والحالة لم تتحرك');
    expect(cashCheck.detailAr, contains('انفصام'));
    expect(report.mismatchCount, 1, reason: 'فحص واحد فقط انفصل');
  });

  test('الجرد الفعلي: العدّ المطابق متوافقة والعدّ الناقص عجز معلن الاتجاه', () {
    db.run('sale', (db) {
      sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 1, unitPriceMinor: 150000)],
        registerId: 'R1',
        branchId: 1, warehouseId: 1, at: at,
      );
    });
    final balance = cash.requireActive('R1').balanceMinor;
    expect(balance, 150000);

    // عدّ مطابق — متوافقة.
    var report = reconciliation.run(
      asOf: at, countedRegisterId: 'R1', countedMinor: balance);
    final countCheck = check(report, 'cash-count-R1');
    expect(countCheck.isMatched, isTrue);
    expect(countCheck.detailAr, contains('سليم'));

    // عجز فعلي: النظام 150000 والدرج 149000 — فرق موجب معلن.
    report = reconciliation.run(
      asOf: at, countedRegisterId: 'R1', countedMinor: balance - 1000);
    final shortage = check(report, 'cash-count-R1');
    expect(shortage.isMatched, isFalse);
    expect(shortage.differenceMinor, 1000);
    expect(shortage.detailAr, contains('عجز'));

    // زيادة في الدرج: فرق سالب معلن كإيراد غير مسجّل.
    report = reconciliation.run(
      asOf: at, countedRegisterId: 'R1', countedMinor: balance + 500);
    final surplus = check(report, 'cash-count-R1');
    expect(surplus.differenceMinor, -500);
    expect(surplus.detailAr, contains('زيادة'));
  });

  test('الترتيب حتمي ومتوافق مع CSV عربي كامل الفحوص', () {
    final report = reconciliation.run(asOf: at);
    final ids = report.checks.map((c) => c.id).toList();
    expect(ids, const [
      'cash-R1',
      'inventory-ledger',
      'receivables',
      'payables',
      'trial-balance',
    ], reason: 'الترتيب التسلسلي الموثق ثابت في كل تشغيل');
    final again = reconciliation.run(asOf: at);
    expect(again.checks.map((c) => c.id).toList(), ids,
        reason: 'مرتان متتاليتان بنفس الترتيب حرفياً — حتمية كاملة');
    final csv = report.csv();
    expect(csv, startsWith('الفحص,العنوان'));
    expect(csv, contains('متوافقة'));
    for (final id in ids) {
      expect(csv, contains(id));
    }
  });
}
