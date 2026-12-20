/// بوابة الربحية والمصالحة وشعارات الوكيل الذكي — ERP 2026 (طبقة النواة
/// والواجهة معاً من البداية للنهاية):
///
/// 1) الأسلاك: الخدمات الثلاث الجديدة (الربحية/المصالحة/الشعارات) موصولة
///    بالحالة وتقرأ النواة الفعلية، ولقطة الشعارات مخزنة كالتنبيهات حصراً.
/// 2) شاشة التقارير: قسم «الربحية والمصالحة» بثلاثة أزرار تفتح نوافذ
///    فعلية — الربحية بلا مبيعات، والمصالحة كل فحوصها متوافقة على البذرة،
///    والجرد الفعلي باختيار الصندوق وإدخال العدّ إلى نتيجة معلنة.
/// 3) لوحة القيادة: شعارات الوكيل الذكي على الشاشة — الحالة السليمة نصها
///    الصريح، وبعد إفناء مخزون صنف كاملاً تظهر شارة «نفاد مخزون» حرجة
///    والنقر عليها يفتح إشعاراتها الفعلية.
/// 4) التكامل المالي: بيع يملأ ربحية الأصناف والمصالحة تبقى متوافقة —
///    لا انفصام مصطنع من الدورة الحية نفسها.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/screens/reports_screen.dart';

const _manager = UserSession(
  userId: 'مالك-النظام',
  role: Role.manager,
  branchId: 1,
);

void main() {
  // ── 1) أسلاك الحالة والخدمات ──

  test('الحالة: الخدمات الثلاث موصولة والبذرة السليمة بلا شارات ولا انفصام',
      () async {
    final state = AppState();
    await state.initialize();
    expect(state.ready, isTrue);
    expect(state.bootError, isNull);
    // الشعارات: لقطة مخزنة وحالة سلامة صريحة على البذرة السليمة.
    expect(state.activeBadges.isSafe, isTrue);
    expect(state.activeBadges.badges, isEmpty);
    expect(state.activeBadges.statusAr, contains('سليمة'));
    // المصالحة: كل الفحوص متوافقة على البذرة — الصناديق والذمم والميزان.
    final recon =
        state.reconciliation.run(asOf: DateTime.now().toUtc());
    expect(recon.isAllMatched, isTrue,
        reason: 'البذرة السليمة: لا انفصام مصطنع إطلاقاً');
    // الربحية: بلا مبيعات بعد — تقرير فارغ محتم ولا رمية أبداً.
    final profit = state.profitability
        .of(currencyCode: 'SYP', asOf: DateTime.now().toUtc());
    expect(profit.rows, isEmpty);
    expect(profit.totalGrossProfitMinor, 0);
  });

  test('التكامل المالي: بيع يملأ الربحية والمصالحة تبقى متوافقة ودفترها سليم',
      () async {
    final state = AppState();
    await state.initialize();
    // بيع نقدي حقيقي عبر runOp — مسار الواجهة نفسه بمعاملة ذرّية.
    final result = state.runOp('gate-sale', () {
      state.sales.sellCash(
        session: _manager,
        items: const [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      return 'تم';
    });
    expect(result.ok, isTrue, reason: result.message);
    // الربحية: الصنف البيع الوحيد بربحه الدقيق — لقطة التكلفة 900.
    final profit = state.profitability
        .of(currencyCode: 'SYP', asOf: DateTime.now().toUtc());
    expect(profit.rows, isNotEmpty);
    final row = profit.rows.firstWhere((r) => r.itemId == 'IT-1');
    expect(row.soldQty, 10);
    expect(row.grossRevenueMinor, 15000);
    expect(row.netCogsMinor, 9000);
    expect(row.grossProfitMinor, 6000);
    // المصالحة: الدورة الحية لا تصنع انفصاماً أبداً.
    final recon =
        state.reconciliation.run(asOf: DateTime.now().toUtc());
    expect(recon.isAllMatched, isTrue, reason: '${recon.mismatches}');
    expect(recon.checks.map((c) => c.id),
        containsAll(['cash-R-SYP', 'inventory-ledger', 'trial-balance']));
  });

  test('الشعارات: إفناء مخزون صنف يولّد شارة نفاد حرجة بإشعاراتها', () async {
    final state = AppState();
    await state.initialize();
    final result = state.runOp('gate-drain', () {
      state.sales.sellCash(
        session: _manager,
        items: const [(itemId: 'IT-2', qty: 80, unitPriceMinor: 700)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      return 'تم';
    });
    expect(result.ok, isTrue, reason: result.message);
    final summary = state.activeBadges;
    expect(summary.isSafe, isFalse);
    expect(summary.criticalCount, 1);
    expect(summary.totalNotifications, 1);
    final badge = summary.badges.single;
    expect(badge.kind, AlertKind.outOfStock);
    expect(badge.severity, AlertSeverity.critical);
    expect(badge.labelAr, 'نفاد مخزون');
    expect(badge.notifications.single.ref, 'IT-2');
    expect(badge.sampleRef, 'IT-2');
  });

  // ── 2) شاشة التقارير: القسم الجديد ونوافذه ──

  testWidgets('شاشة التقارير: قسم الربحية والمصالحة يفتح نافذة الربحية',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ReportsScreen(state: state)),
    ));
    // القسم مطوٍّ افتراضياً (واجهة 2026) — العنوان ظاهر والأزرار
    // تُبنى بعد التوسيع حصراً.
    expect(find.text('الربحية والمصالحة'), findsOneWidget);
    expect(find.text('ربحية الأصناف'), findsNothing,
        reason: 'القسم مطوٍّ — أزراره لا تُبنى قبل التوسيع');
    await tester.tap(find.text('الربحية والمصالحة'));
    await tester.pumpAndSettle();
    expect(find.text('ربحية الأصناف'), findsOneWidget);
    expect(find.text('المصالحة'), findsOneWidget);
    expect(find.text('جرد فعلي'), findsOneWidget);

    // القسم أسفل طية العرض على 800×600 — إظهاره قبل النقر حصراً.
    await tester.ensureVisible(find.text('ربحية الأصناف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ربحية الأصناف'));
    await tester.pumpAndSettle();
    expect(find.textContaining('لا فواتير بيع بعد'), findsOneWidget,
        reason: 'البذرة بلا مبيعات — رسالة حالة صريحة لا فراغ');
  });

  testWidgets('شاشة التقارير: الربحية بعد بيع تعرض الصنف بأرقامه الفعلية',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    state.runOp('gate-sale-ui', () {
      state.sales.sellCash(
        session: _manager,
        items: const [(itemId: 'IT-1', qty: 5, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      return 'تم';
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ReportsScreen(state: state)),
    ));
    await tester.tap(find.text('الربحية والمصالحة'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ربحية الأصناف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ربحية الأصناف'));
    await tester.pumpAndSettle();
    // البذرة تحمل أسماء عربية — السطر يعرف بالمعرّف حصراً.
    expect(find.textContaining('IT-1'), findsOneWidget);
    expect(find.textContaining('الإجمالي'), findsOneWidget);
    expect(find.text('تصدير CSV'), findsOneWidget,
        reason: 'الربحية قابلة للتصدير كما القوائم المالية');
  });

  testWidgets('شاشة التقارير: نافذة المصالحة تعرض فحوصاً كلها متوافقة',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ReportsScreen(state: state)),
    ));
    await tester.tap(find.text('الربحية والمصالحة'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('المصالحة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المصالحة'));
    await tester.pumpAndSettle();
    expect(find.textContaining('المصالحة الكاملة'), findsOneWidget,
        reason: 'البذرة السليمة: نص التوافق الكامل صريح');
    // بقية الفحوص تحت تمرير النافذة — محتواها كامل يُثبت في اختبار
    // الأسلاك على مستوى الخدمة (كل الفحوص بأسمائها).
    expect(find.text('تصدير CSV'), findsOneWidget,
        reason: 'المصالحة قابلة للتصدير CSV كما القوائم المالية');
  });

  testWidgets('شاشة التقارير: الجرد الفعلي باختيار الصندوق والعدّ يعلن العجز',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ReportsScreen(state: state)),
    ));
    await tester.tap(find.text('الربحية والمصالحة'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('جرد فعلي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('جرد فعلي'));
    await tester.pumpAndSettle();
    expect(find.text('الصندوق'), findsOneWidget);
    expect(find.text('العدّ الفعلي (وحدة كاملة)'), findsOneWidget);
    // عدّ أقل من الرصيد الحي (500000000) بعجز 1000 — النتيجة معلنة الاتجاه.
    await tester.enterText(
        find.byType(TextField), '499999000');
    await tester.tap(find.text('مصالحة'));
    await tester.pumpAndSettle();
    expect(find.text('نتيجة الجرد الفعلي'), findsOneWidget);
    expect(find.textContaining('عجز فعلي'), findsOneWidget);
    expect(find.textContaining('مصالحة الدفتر الكاملة'), findsOneWidget);
  });

  // ── 3) لوحة القيادة: شعارات الوكيل الذكي على الشاشة ──

  testWidgets('لوحة القيادة: الحالة السليمة تعرض سطر السلامة بلا شارات',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DashboardScreen(state: state, onOpenPos: () {}),
      ),
    ));
    expect(find.text('التنبيهات الذكية'), findsOneWidget);
    expect(find.textContaining('كل المؤشرات سليمة'), findsOneWidget,
        reason: 'شارة السلامة الصريحة للوكيل على البذرة السليمة');
  });

  testWidgets('لوحة القيادة: شارة النفاد تظهر حرجة والنقر يفتح إشعاراتها',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    // إفناء مخزون IT-2 كاملاً — شارة النفاد تولد فوراً.
    state.runOp('gate-drain-ui', () {
      state.sales.sellCash(
        session: _manager,
        items: const [(itemId: 'IT-2', qty: 80, unitPriceMinor: 700)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      return 'تم';
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DashboardScreen(state: state, onOpenPos: () {}),
      ),
    ));
    expect(find.textContaining('نفاد مخزون'), findsWidgets,
        reason: 'الشارة على اللوحة وعنوان التنبيه في القائمة معاً');
    // النقر على الشارة يفتح نافذة الإشعارات الفعلية.
    await tester.tap(find.text('نفاد مخزون 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('إشعارات: نفاد مخزون'), findsOneWidget);
    expect(find.textContaining('IT-2'), findsWidgets,
        reason: 'الإشعار المرتبط بالشارة يعرض مرجعه الفعلي');
    expect(find.text('إغلاق'), findsOneWidget);
  });
}
