/// الميزة 16 — التقارير المتقدمة (بطاقة T18): ميزان مراجعة مفصل، تقرير
/// ضريبي، بالفرع والمستودع والدفعة، مقارنة فترات، وتصدير CSV.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('ميزان مراجعة مفصل: أسطر الحسابات بمجموع متوازن وفلترة بالفرع', () {
    final h = Harness()..seedRegisters();
    h.db.run('ops', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.cash.deposit(
        session: h.manager,
        registerId: 'R-USD',
        amountMinor: 50000,
        memo: 'إيداع دولاري',
        at: Harness.t,
      );
    });
    final report = h.db.run('tb', (db) {
      return h.reports2.trialBalance();
    });
    // الميزان متوازن والأسطر تحمل الحسابات المعروفة.
    expect(report.isBalanced, isTrue);
    expect(report.totalDebitMinor, report.totalCreditMinor);
    final accounts = report.rows.map((r) => r.account).toList();
    expect(accounts, contains('owner-capital'));
    expect(accounts, contains('sales-revenue'));
    // سطر الإيراد: دائن 15000 صافي سالب.
    final revenue =
        report.rows.firstWhere((r) => r.account == 'sales-revenue');
    expect(revenue.creditMinor, 15000);
    expect(revenue.netMinor, -15000);
    // فلترة فرع غير موجود تعيد ميزاناً فارغاً متوازناً.
    final empty = h.db.run('tb-empty', (db) {
      return h.reports2.trialBalance(branchId: 99);
    });
    expect(empty.rows, isEmpty);
    expect(empty.isBalanced, isTrue);
  });

  test('التقرير الضريبي: الصافي من القيود والضريبة بمعدل معلن 15%', () {
    final h = Harness()..seedRegisters();
    h.db.run('ops', (db) {
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون ضريبة',
        currency: 'SYP',
        creditLimitMinor: 10000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 20, unitPriceMinor: 2500)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      // مردود جزئي: 10000.
      h.customerSupplier.issueCustomerCreditNote(
        session: h.accountant,
        customerId: 'CUST-000001',
        amountMinor: 10000,
        reason: 'خصم ضريبي موثق',
        at: Harness.t,
      );
    });
    final tax = h.db.run('tax', (db) {
      return h.reports2.taxReport(rateBps: 1500);
    });
    // المبيعات 50000 والمردودات 10000 والصافي 40000.
    expect(tax.totalSalesMinor, 50000);
    expect(tax.totalReturnsMinor, 10000);
    expect(tax.netSalesMinor, 40000);
    // الضريبة: 40000 × 15% = 6000 بالضبط.
    expect(tax.taxDueMinor, 6000);
    // صافي صفر أو سالب → ضريبة صفر بلا خطأ.
    final zero = h.db.run('tax-zero', (db) {
      return h.reports2.taxReport(
        rateBps: 1500,
        from: Harness.t.add(const Duration(days: 30)),
      );
    });
    expect(zero.netSalesMinor, 0);
    expect(zero.taxDueMinor, 0);
  });

  test('بالفرع والمستودع والدفعة: مبيعات فرع وأرصدة مستودع وصلاحية دفعات', () {
    final h = Harness()..seedRegisters();
    h.db.run('ops', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.transfers.transferStock(
        session: h.warehouseKeeper,
        itemId: 'IT-1',
        qty: 20,
        branchId: 1,
        fromWarehouseId: 1,
        toWarehouseId: 2,
        at: Harness.t,
      );
    });
    // مبيعات الفرع 1: 15000 صافي.
    final branches = h.db.run('branches', (db) {
      return h.reports2.branchSalesReport();
    });
    expect(branches.length, 1);
    expect(branches.first.branchId, 1);
    expect(branches.first.salesMinor, 15000);
    expect(branches.first.netSalesMinor, 15000);
    // أرصدة المستودعين من الحركات: 1 → 100 − 10 بيع − 20 تحويل = 70، 2 → 20.
    final stock = h.db.run('stock', (db) {
      return h.reports2.warehouseStockReport();
    });
    final wh1 = stock.firstWhere((r) => r.warehouseId == 1);
    final wh2 = stock.firstWhere((r) => r.warehouseId == 2);
    expect(wh1.qty, 70);
    expect(wh2.qty, 20);
    // صلاحية الدفعات: استلام صالحة وأخرى بلا صلاحية.
    h.db.run('batches', (db) {
      h.inventory.receive(
        itemId: 'IT-2',
        qty: 30,
        unitCostMinor: 500,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: h.warehouseKeeper.userId,
        at: Harness.t,
        docRef: 'seed-it2',
      );
      BatchService(h.db, h.inventory).receiveBatch(
        session: h.manager,
        itemId: 'IT-2',
        qty: 10,
        unitCostMinor: 500,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        expiryDate: Harness.t.add(const Duration(days: 120)),
        at: Harness.t,
      );
      BatchService(h.db, h.inventory).receiveBatch(
        session: h.manager,
        itemId: 'IT-2',
        qty: 20,
        unitCostMinor: 500,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        expiryDate: null,
        at: Harness.t,
      );
    });
    final expiry = h.db.run('expiry', (db) {
      return h.reports2.batchExpiryReport(
        asOf: Harness.t.add(const Duration(days: 90)),
      );
    });
    final statuses = expiry.map((r) => r.status).toList();
    expect(statuses, contains(BatchExpiryStatus.valid));
    expect(statuses, contains(BatchExpiryStatus.noExpiry));
    final validRow = expiry
        .firstWhere((r) => r.status == BatchExpiryStatus.valid);
    expect(validRow.itemId, 'IT-2');
    expect(validRow.qty, 10);
  });

  test('مقارنة الفترات: إيراد فترتين والفروق موقعة صحيحة', () {
    final h = Harness()..seedRegisters();
    final nov = DateTime.utc(2026, 11, 15);
    final dec = Harness.t;
    h.db.run('ops', (db) {
      // فترة سابقة (نوفمبر): بيع 10000.
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: nov,
      );
      // فترة حالية (ديسمبر): بيع 22500.
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 15, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: dec,
      );
    });
    final cmp = h.db.run('cmp', (db) {
      return h.reports2.periodComparison(
        currentFrom: DateTime.utc(2026, 12, 1),
        currentTo: DateTime.utc(2026, 12, 31, 23, 59),
        previousFrom: DateTime.utc(2026, 11, 1),
        previousTo: DateTime.utc(2026, 11, 30, 23, 59),
      );
    });
    expect(cmp.current.netRevenueMinor, 22500);
    expect(cmp.previous.netRevenueMinor, 10000);
    expect(cmp.revenueDeltaMinor, 12500);
    // تكلفة المبيعة: 15 × 900 = 13500 مقابل 10 × 900 = 9000 → فرق 4500.
    expect(cmp.cogsDeltaMinor, 4500);
    // صافي الربح: 22500 − 13500 = 9000 مقابل 10000 − 9000 = 1000 → فرق 8000.
    expect(cmp.netProfitDeltaMinor, 8000);
  });

  test('تصدير CSV: ترويسة عربية وأسطر محسبة وتهريب الفواصل والتنصيص', () {
    final h = Harness()..seedRegisters();
    h.db.run('ops', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    final csv = h.db.run('csv', (db) {
      return h.reports2.trialBalanceCsv();
    });
    final lines = csv.trim().split('\n');
    // ترويسة + أسطر الحسابات + سطر الإجمالي.
    expect(lines.first, 'الحساب,مدين,دائن,الصافي');
    expect(lines.last, startsWith('الإجمالي,'));
    // الإجمالي متوازن: العمودان الثاني والثالث متساويان.
    final totalCells = lines.last.split(',');
    expect(totalCells[1], totalCells[2]);
    // تهريب خلية تحتوي فاصلة عربية وتنصيصاً.
    final escaped = CsvExporter.csv(
      headers: const ['ملاحظة', 'قيمة'],
      rows: [
        ['بيع، إيجار', 'بحسب "د10"'],
      ],
    );
    expect(escaped, contains('"بيع، إيجار"'));
    expect(escaped, contains('"بحسب ""د10"""'));
    // سطر بطول يخالف الترويسة يرفض.
    expect(
      () => CsvExporter.csv(headers: const ['أ', 'ب'], rows: [['فقط']]),
      throwsA(isA<ArgumentError>()),
    );
    // تصدير مبيعات الفروع CSV.
    final branchCsv = h.db.run('branch-csv', (db) {
      return h.reports2.branchSalesCsv();
    });
    expect(branchCsv.trim().split('\n').first, 'الفرع,المبيعات,المردودات,الصافي');
    expect(branchCsv, contains('1,15000,0,15000'));
  });
}
