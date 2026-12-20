/// بوابة ERP 2026 — تُثبت القوائم المالية الثلاث كاملة والتنبيهات الذكية
/// وأعمار الموردين وتصدير CSV وأسلاك الواجهة، من البداية للنهاية:
///
/// 1) التدفقات النقدية: التصنيف الثلاثي من القيود (تمويل/تشغيل/استثمار)،
///    واستبعاد القيود غير النقدية، ومطابقة الختام مع رصيد الصندوق فعلياً.
/// 2) أعمار الموردين: الذمة من القيود حصراً والتوزيع الزمني مع التسوية
///    الحتمية بلا انفصام، عبر دورة مشتريات حقيقية (أمر ← اعتماد ← استلام ←
///    فاتورة) بصانع ومُقرِّر مختلفين.
/// 3) التنبيهات: النفاد وتحت الحد والصلاحية والسيولة والعملتان والذمم —
///    بالشدة والنوع والترتيب الحتمي.
/// 4) CSV للقوائم الأربع بترويسات عربية.
/// 5) أسلاك التطبيق: لقطة التنبيهات على الحالة + شاشة التقارير + اللوحة.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/screens/reports_screen.dart';
import 'package:hisab_core/hisab_core.dart';

const _manager = UserSession(
  userId: 'مالك-النظام',
  role: Role.manager,
  branchId: 1,
);
const _keeper = UserSession(
  userId: 'أمين-المخزن',
  role: Role.warehouseKeeper,
  branchId: 1,
);

DateTime _utc(int year, int month, int day) => DateTime.utc(year, month, day);

/// نواة مبنية مسبقاً بصندوق ل.س وصنف مخزوني — أساس كل سيناريو مالي.
class _Core {
  final InMemoryDb db;
  final CashRegisterService cash;
  final InventoryService inventory;
  final SalesService sales;
  final PurchasesService purchases;
  final CustomerService customers;
  final BatchService batches;

  _Core(InMemoryDb db_)
      : db = db_,
        cash = CashRegisterService(db_),
        inventory = InventoryService(db_),
        sales = SalesService(db_, InventoryService(db_), CashRegisterService(db_)),
        purchases = PurchasesService(db_, InventoryService(db_), CashRegisterService(db_)),
        customers = CustomerService(db_),
        batches = BatchService(db_, InventoryService(db_)) {
    cash.createRegister(
      session: _manager,
      id: 'R1',
      name: 'صندوق الاختبار',
      currencyCode: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 1, 1),
    );
    inventory.receive(
      itemId: 'IT-1',
      qty: 200,
      unitCostMinor: 1000,
      currency: 'SYP',
      branchId: 1,
      warehouseId: 1,
      actor: _manager.userId,
      at: _utc(2026, 1, 1),
      docRef: 'test-stock',
    );
  }
}

void main() {
  // ── 1) قائمة التدفقات النقدية ──

  test('التدفقات النقدية: التصنيف الثلاثي واستبعاد غير النقدي ومطابقة الختام',
      () {
    final core = _Core(InMemoryDb());
    // تمويل: إيداع رأسمال 200,000 ثم سحب ملكي 20,000.
    core.cash.deposit(
      session: _manager,
      registerId: 'R1',
      amountMinor: 200000,
      memo: 'رأس مال إضافي',
      at: _utc(2026, 2, 1),
    );
    core.cash.withdraw(
      session: _manager,
      registerId: 'R1',
      amountMinor: 20000,
      memo: 'سحب ملكي',
      at: _utc(2026, 2, 2),
    );
    // تشغيل: بيع نقدي 15,000 ثم مصروف إيجار 3,000.
    core.sales.sellCash(
      session: _manager,
      items: const [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
      registerId: 'R1',
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 2, 3),
    );
    core.cash.withdraw(
      session: _manager,
      registerId: 'R1',
      amountMinor: 3000,
      memo: 'إيجار الفرع',
      at: _utc(2026, 2, 4),
      account: 'expense-rent',
    );
    // استثمار: شراء أصل ثابت نقداً 50,000.
    core.cash.withdraw(
      session: _manager,
      registerId: 'R1',
      amountMinor: 50000,
      memo: 'شراء ثلاجة عرض',
      at: _utc(2026, 2, 5),
      account: 'fixed-assets',
    );
    // غير نقدي حصراً: بيع آجل 7,500 — لا يدخل التدفقات أبداً.
    final customer = core.customers.createCustomer(
      session: _manager,
      actor: _manager.userId,
      name: 'عميل آجل',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    core.sales.sellCredit(
      session: _manager,
      items: const [(itemId: 'IT-1', qty: 5, unitPriceMinor: 1500)],
      customerId: customer.id,
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 2, 6),
    );

    final flow = CashFlowStatement.of(
      core.db.journalEntries,
      from: _utc(2026, 2, 1),
      to: _utc(2026, 2, 28),
    );
    expect(flow.openingCashMinor, 0);
    expect(flow.operating.netMinor, 15000 - 3000, reason: 'تشغيل: بيع − مصروف');
    expect(flow.investing.netMinor, -50000, reason: 'استثمار: شراء الأصل');
    expect(flow.financing.netMinor, 200000 - 20000,
        reason: 'تمويل: رأس المال − السحب الملكي');
    expect(flow.netCashDeltaMinor, 142000);
    expect(flow.isCashBalanced, isTrue);
    // المطابقة الفعلية الأقوى: الختام يساوي رصيد الصندوق نفسه بعد كل العملات.
    expect(flow.closingCashMinor,
        core.db.cashRegisters['R1']!.balanceMinor);
    // القيد الآجل غير النقدي مستبعد حصراً.
    expect(
      flow.rows.where((r) => r.docType == 'credit-sale'),
      isEmpty,
    );
    expect(flow.summaryAr, contains('ختام 142000'));
  });

  test('التدفقات النقدية: فترة قبل البداية تُحمَّل في رصيد الافتتاح', () {
    final core = _Core(InMemoryDb());
    core.cash.deposit(
      session: _manager,
      registerId: 'R1',
      amountMinor: 70000,
      memo: 'قبل الفترة',
      at: _utc(2026, 1, 15),
    );
    core.cash.deposit(
      session: _manager,
      registerId: 'R1',
      amountMinor: 30000,
      memo: 'داخل الفترة',
      at: _utc(2026, 2, 10),
    );
    final flow = CashFlowStatement.of(
      core.db.journalEntries,
      from: _utc(2026, 2, 1),
      to: _utc(2026, 2, 28),
    );
    expect(flow.openingCashMinor, 70000);
    expect(flow.financing.netMinor, 30000);
    expect(flow.closingCashMinor, 100000);
  });

  // ── 2) أعمار الذمم الدائنة للموردين ──

  test('أعمار الموردين: دورة مشتريات كاملة توزَّع على الدلالات بلا انفصام',
      () {
    final core = _Core(InMemoryDb());
    final po = core.purchases.createPurchaseOrder(
      session: _keeper,
      supplierId: 'SUP-A',
      items: const [(itemId: 'IT-1', qty: 10, unitCostMinor: 2000)],
      currencyCode: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 1, 10),
    );
    final approved = core.purchases.approvePurchaseOrder(
      session: _manager,
      poId: po.id,
      at: _utc(2026, 1, 10),
    );
    core.purchases.receiveGoods(
      session: _keeper,
      poId: approved.id,
      at: _utc(2026, 1, 10),
    );
    final old = core.purchases.createSupplierInvoice(
      session: _manager,
      poId: approved.id,
      at: _utc(2026, 1, 10), // 40 يوماً قبل لحظة التقرير
    );
    expect(old.remainingMinor, 20000);

    final po2 = core.purchases.createPurchaseOrder(
      session: _keeper,
      supplierId: 'SUP-B',
      items: const [(itemId: 'IT-1', qty: 5, unitCostMinor: 1000)],
      currencyCode: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 2, 14),
    );
    final approved2 = core.purchases.approvePurchaseOrder(
      session: _manager,
      poId: po2.id,
      at: _utc(2026, 2, 14),
    );
    core.purchases.receiveGoods(
      session: _keeper,
      poId: approved2.id,
      at: _utc(2026, 2, 14),
    );
    core.purchases.createSupplierInvoice(
      session: _manager,
      poId: approved2.id,
      at: _utc(2026, 2, 14), // 5 أيام قبل لحظة التقرير
    );

    final report = AgedPayablesService(core.db)
        .agedPayablesReport(asOf: _utc(2026, 2, 19));
    expect(report.rows.length, 2);
    final rowA =
        report.rows.singleWhere((r) => r.supplierId == 'SUP-A');
    expect(rowA.totalOutstandingMinor, 20000);
    expect(rowA.bucketsMinor[AgingBucket.d30], 20000,
        reason: 'فاتورة عمرها 40 يوماً تقع في دلالة 31–60');
    expect(rowA.bucketedTotalMinor, rowA.totalOutstandingMinor,
        reason: 'التسوية الحتمية: مجموع الدلالات يساوي الذمة دائماً');
    final rowB =
        report.rows.singleWhere((r) => r.supplierId == 'SUP-B');
    expect(rowB.bucketsMinor[AgingBucket.current], 5000);
    expect(report.totalOutstandingMinor, 25000);
    final csv = AgedPayablesService(core.db)
        .agedPayablesCsv(asOf: _utc(2026, 2, 19));
    expect(csv, contains('المورد'));
    expect(csv, contains('الإجمالي'));
  });

  // ── 3) التنبيهات الذكية ──

  test('التنبيهات: تحت الحد تحذيراً والصلاحية المنتهية حرجاً والموشكة تحذيراً',
      () {
    final core = _Core(InMemoryDb());
    core.inventory.defineItem(
      session: _manager,
      itemId: 'IT-LOW',
      name: 'صنف شبه نافد',
      currency: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 1, 1),
      minQty: 50,
      openingQty: 10,
      openingUnitCostMinor: 500,
    );
    core.batches.receiveBatch(
      session: _manager,
      itemId: 'IT-1',
      qty: 20,
      unitCostMinor: 1000,
      currency: 'SYP',
      branchId: 1,
      warehouseId: 1,
      expiryDate: _utc(2026, 1, 20),
      at: _utc(2026, 1, 1),
    );
    core.batches.receiveBatch(
      session: _manager,
      itemId: 'IT-1',
      qty: 30,
      unitCostMinor: 1000,
      currency: 'SYP',
      branchId: 1,
      warehouseId: 1,
      expiryDate: _utc(2026, 2, 15),
      at: _utc(2026, 1, 1),
    );

    // لحظة أولى: دفعة 1 صالحة وموشكة خلال أسبوع، ودفعة 2 صالحة.
    final now = _utc(2026, 1, 12);
    final alerts = AlertService(core.db).collect(asOf: now);
    final lowStock = alerts
        .where((a) => a.kind == AlertKind.lowStock && a.ref == 'IT-LOW');
    expect(lowStock, isNotEmpty, reason: 'الكمية 10 تحت الحد 50');
    expect(lowStock.first.severity, AlertSeverity.warning);
    final soon = alerts
        .where((a) => a.kind == AlertKind.batchExpiringSoon && a.ref.contains('-'));
    expect(soon, isNotEmpty, reason: 'دفعة تنتهي خلال 8 أيام');
    expect(alerts.where((a) => a.kind == AlertKind.batchExpired), isEmpty,
        reason: 'لا شيء منتهياً عند هذه اللحظة');

    // لحظة ثانية: الدفعة الأولى انتهت — حرج.
    final later = _utc(2026, 1, 25);
    final alertsLater = AlertService(core.db).collect(asOf: later);
    final expired = alertsLater
        .where((a) => a.kind == AlertKind.batchExpired);
    expect(expired, isNotEmpty);
    expect(expired.first.severity, AlertSeverity.critical);
    expect(expired.first.titleAr, contains('منتهية الصلاحية'));
  });

  test('التنبيهات: صندوق سالب وسعر صرف مفقود — حرج على السلامة المالية', () {
    final db = InMemoryDb();
    final cash = CashRegisterService(db);
    cash.createRegister(
      session: _manager,
      id: 'R-USD',
      name: 'صندوق الدولار',
      currencyCode: 'USD',
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 1, 1),
    );
    // سعر الصرف معتمد — لا تنبيه فقد.
    cash.setExchangeRate(
      session: _manager,
      fromCurrency: 'USD',
      toCurrency: 'SYP',
      rateMicro: 14500000000,
      at: _utc(2026, 1, 1),
    );
    // تعديل أبيض الصندوق إلى سالب — محاكاة خلل رقابي.
    db.cashRegisters['R-USD'] =
        db.cashRegisters['R-USD']!.withBalance(-5000);
    var alerts = AlertService(db).collect(asOf: _utc(2026, 1, 2));
    expect(
      alerts.any((a) =>
          a.kind == AlertKind.cashNegative && a.severity == AlertSeverity.critical),
      isTrue,
      reason: 'الصندوق السالب حرج دائماً',
    );
    expect(alerts.any((a) => a.kind == AlertKind.fxRateMissing), isFalse);

    // حذف سعر الصرف أبيض الخصائص — الفقد يظهر حرجاً فوراً.
    db.fxRates.remove('USD:SYP');
    alerts = AlertService(db).collect(asOf: _utc(2026, 1, 2));
    final fx = alerts.singleWhere((a) => a.kind == AlertKind.fxRateMissing);
    expect(fx.severity, AlertSeverity.critical);
    expect(fx.ref, 'USD:SYP');
    // الحرج أولاً في الترتيب الحتمي.
    expect(alerts.first.severity, AlertSeverity.critical);
  });

  test('التنبيهات: ذمة عميل متأخرة فوق 90 يوماً حرجة ومستحقات مورد تحذير',
      () {
    final core = _Core(InMemoryDb());
    final customer = core.customers.createCustomer(
      session: _manager,
      actor: _manager.userId,
      name: 'عميل متأخر',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    final at = _utc(2025, 10, 1); // أكثر من 90 يوماً قبل لحظة التقرير
    core.sales.sellCredit(
      session: _manager,
      items: const [(itemId: 'IT-1', qty: 8, unitPriceMinor: 1500)],
      customerId: customer.id,
      branchId: 1,
      warehouseId: 1,
      at: at,
    );
    // مستحقات مورد من قيد دائن مباشر على حساب المورد (نمط الإيداع على الذمة).
    core.cash.deposit(
      session: _manager,
      registerId: 'R1',
      amountMinor: 9000,
      memo: 'تمويل مقابل ذمة مورد',
      at: at,
    );
    final po = core.purchases.createPurchaseOrder(
      session: _keeper,
      supplierId: 'SUP-DUE',
      items: const [(itemId: 'IT-1', qty: 3, unitCostMinor: 3000)],
      currencyCode: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: at,
    );
    final approved = core.purchases.approvePurchaseOrder(
      session: _manager,
      poId: po.id,
      at: at,
    );
    core.purchases.receiveGoods(
      session: _keeper,
      poId: approved.id,
      at: at,
    );
    core.purchases.createSupplierInvoice(
      session: _manager,
      poId: approved.id,
      at: at,
    );

    final alerts =
        AlertService(core.db).collect(asOf: _utc(2026, 1, 5));
    final overdue = alerts
        .where((a) => a.kind == AlertKind.receivableOverdue);
    expect(overdue, isNotEmpty);
    expect(overdue.first.severity, AlertSeverity.critical,
        reason: 'دلالة فوق 90 يوماً ترفع الشدة إلى الحرج');
    expect(overdue.first.detailAr, contains('شدّد التحصيل'));
    final payable = alerts
        .where((a) => a.kind == AlertKind.payableDue && a.ref == 'SUP-DUE');
    expect(payable, isNotEmpty);
    expect(payable.first.severity, AlertSeverity.warning);
    expect(payable.first.valueMinor, 9000);
    // الحرج قبله التحذير — الترتيب الحتمي.
    final criticalIdx =
        alerts.indexWhere((a) => a.severity == AlertSeverity.critical);
    final warningIdx =
        alerts.indexWhere((a) => a.severity == AlertSeverity.warning);
    expect(criticalIdx, lessThan(warningIdx));
  });

  // ── 4) CSV للقوائم ──

  test('CSV: قائمة الدخل والميزانية والتدفقات بترويسات عربية وأسطر كاملة',
      () {
    final core = _Core(InMemoryDb());
    core.cash.deposit(
      session: _manager,
      registerId: 'R1',
      amountMinor: 100000,
      memo: 'رأس مال',
      at: _utc(2026, 2, 1),
    );
    core.sales.sellCash(
      session: _manager,
      items: const [(itemId: 'IT-1', qty: 20, unitPriceMinor: 1500)],
      registerId: 'R1',
      branchId: 1,
      warehouseId: 1,
      at: _utc(2026, 2, 2),
    );
    final from = _utc(2026, 2, 1);
    final to = _utc(2026, 2, 28);

    final income =
        IncomeStatement.of(core.db.journalEntries, from: from, to: to);
    expect(income.revenueMinor, 30000);
    expect(income.cogsMinor, 20000);
    expect(income.grossProfitMinor, 10000);
    final incomeCsv = income.csv();
    expect(incomeCsv.split('\n').first, contains('البند'));
    expect(incomeCsv, contains('صافي الربح'));

    final balance = BalanceSheet.of(
      core.db.journalEntries,
      asOf: to,
    );
    expect(balance.isBalanced, isTrue,
        reason: 'الأصول = الالتزامات + حقوق الملكية بعد كل العمليات');
    final balanceCsv = balance.csv();
    expect(balanceCsv, contains('إجمالي الأصول'));
    expect(balanceCsv, contains('إجمالي حقوق الملكية'));

    final flow = CashFlowStatement.of(core.db.journalEntries,
        from: from, to: to);
    final flowCsv = flow.csv();
    expect(flowCsv, contains('القسم'));
    expect(flowCsv, contains('صافي التغير النقدي'));
    expect(flowCsv, contains('رصيد الختام'));
  });

  // ── 5) أسلاك التطبيق ──

  test('التطبيق: لقطة التنبيهات فارغة على البذرة السليمة والخدمات موصولة',
      () async {
    final state = AppState();
    await state.initialize();
    expect(state.ready, isTrue);
    expect(state.bootError, isNull);
    // البذرة السليمة بلا تنبيهات: أصناف بلا حد طلب، صناديق موجبة، سعر صرف معتمد.
    expect(state.activeAlerts, isEmpty);
    // الخدمتان الجديدتان موصولتان وتقرآن النواة فعلاً.
    expect(
      state.payables.agedPayablesReport(asOf: DateTime.now().toUtc()).rows,
      isEmpty,
    );
    final cashFlow = CashFlowStatement.of(
      state.journalEntries,
      from: _utc(2000, 1, 1),
      to: DateTime.now().toUtc(),
    );
    expect(cashFlow.isCashBalanced, isTrue);
    // افتتاح الصندوقين قيود تمويل: 500000000 ل.س + 15000 دولار بالوحدة المصغرة.
    expect(cashFlow.financing.netMinor, 500000000 + 15000);
  });

  testWidgets('التطبيق: شاشة التقارير تعرض القوائم المالية الأربع وتفتح قائمة الدخل',
      (tester) async {
    // الإقلاع بتوقيت حقيقي عبر runAsync — نطاق FakeAsync يجمّد مؤقتات
    // initialize حتى مع Duration.zero (نمط بوابة الواجهة الموثق).
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ReportsScreen(state: state)),
    ));
    // القسم مطوٍّ افتراضياً (واجهة 2026) — التسمية التجارية ظاهرة
    // والأزرار تُبنى بعد التوسيع حصراً.
    expect(find.text('القوائم المالية'), findsOneWidget);
    expect(find.text('قائمة الدخل'), findsNothing,
        reason: 'القسم مطوٍّ — أزراره لا تُبنى قبل التوسيع');
    await tester.tap(find.text('القوائم المالية'));
    await tester.pumpAndSettle();
    expect(find.text('قائمة الدخل'), findsOneWidget);
    expect(find.text('الميزانية العمومية'), findsOneWidget);
    expect(find.text('التدفقات النقدية'), findsOneWidget);
    expect(find.text('أعمار الموردين'), findsOneWidget);

    await tester.ensureVisible(find.text('قائمة الدخل'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قائمة الدخل'));
    await tester.pumpAndSettle();
    expect(find.textContaining('صافي الربح'), findsOneWidget);
    expect(find.textContaining('مجمل الربح'), findsOneWidget);
    expect(find.text('تصدير CSV'), findsOneWidget);
  });

  testWidgets('التطبيق: لوحة القيادة تعرض بطاقة التنبيهات الذكية السليمة',
      (tester) async {
    // الإقلاع بتوقيت حقيقي عبر runAsync — نمط بوابة الواجهة الموثق.
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DashboardScreen(state: state, onOpenPos: () {}),
      ),
    ));
    expect(find.text('التنبيهات الذكية'), findsOneWidget);
    expect(find.text('لا تنبيهات'), findsOneWidget);
    expect(
      find.textContaining('كل شيء سليم'),
      findsOneWidget,
      reason: 'البذرة السليمة بلا أي تنبيه',
    );
  });
}
