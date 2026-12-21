/// بوابة لوحة القيادة الجديدة وزر الرجوع — 6.4.1 على مقاس الهاتف المرجعي
/// 360×800 حصراً:
///
/// 1) اللوحة المركزية حسب الدور (Role-Aware): مؤشرات كل دور حصراً —
///    الكاشير بلا أرباح ولا تكاليف ولا مشتريات ولا إعدادات، وأمين المخزن
///    بلا أي مؤشر مالي، والمحاسب بالمستحقات والإقفال المالي — وشبكة
///    بطاقات الأقسام ليست على الشاشة الرئيسية إطلاقاً (نافذة «جميع
///    الأقسام» عند الطلب)، والتشخيص مخفي افتراضياً.
/// 2) زر الرجوع: من قسم فرعي يعيد لوحة القيادة ولا يخرج، من الـ Drawer
///    يغلقه حصراً، من نافذة Sheet يغلق النافذة حصراً، وعلى لوحة القيادة
///    يعرض تلميح «اضغط رجوع مرة أخرى للخروج» (نمط النقرتين).
///
/// قاعدة الملف: **لا pumpAndSettle إلا حيث لا مؤشرات لا نهائية** — الضخ
/// المحدود `pump(ms)` حتمي وآمن دائماً.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/diagnostics.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/version.dart';

/// مقاس الهاتف المرجعي — كل اختبارات هذه البوابة عليه حصراً.
const Size kPhoneSize = Size(360, 800);

/// حالة جاهزة فعلياً — التهيئة بتوقيت حقيقي عبر runAsync (نطاق FakeAsync
/// يجمّد مؤقتات initialize).
Future<AppState> _readyState(WidgetTester tester) async {
  final state = AppState();
  await tester.runAsync(() => state.initialize());
  return state;
}

/// ضخ محدود بدل pumpAndSettle — حتمي وآمن مع كل الحركات القصيرة.
Future<void> _frame(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 160));
  await tester.pump(const Duration(milliseconds: 160));
}

/// ضبط الهيكل على مقاس الهاتف المرجعي مع إعادة الضبط بعد الاختبار.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = kPhoneSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// استدعاء زر الرجوع النظامي عبر Navigator.maybePop — نفس المسار الذي
/// يستدعيه زر الرجوع الفعلي على الهاتف مع PopScope في RootShell. الضخ
/// الممتد يسمح لاكتمال حركة خروج أي نافذة مفتوحة (حركة الخروج في هذا
/// الإصدار أطول من حركة الدخول) فلا يبقى أي أثر للنافذة بعد الرجوع.
Future<void> _pressBack(WidgetTester tester) async {
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  await nav.maybePop();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

/// نقر عنصر قابل للنقر قد يقع أسفل نطاق الـ FAB العائم: تمرير المحتوى
/// إلى نهايته أولاً (الهامش السفلي 84 يبعد العنصر عن نطاق الـ FAB) ثم
/// إظهاره ثم النقر.
Future<void> _tapClearOfFab(
  WidgetTester tester,
  Finder target, {
  Finder? scrollable,
}) async {
  final scroller = scrollable ?? find.byType(SingleChildScrollView).first;
  await tester.drag(scroller, const Offset(0, -900));
  await tester.pump(const Duration(milliseconds: 200));
  await tester.ensureVisible(target);
  await tester.pump(const Duration(milliseconds: 200));
  await tester.tap(target, warnIfMissed: false);
  await tester.pump(const Duration(milliseconds: 160));
}

void main() {
  setUp(() {
    // العزل: مفتاح التشخيص يبدأ مخفياً في كل اختبار وينتهي مخفياً.
    kDiagnosticsVisible.value = false;
  });
  tearDown(() {
    kDiagnosticsVisible.value = false;
  });

  group('لوحة القيادة المركزية — مؤشرات كل دور حصراً على 360×800', () {
    testWidgets('المدير: 4 مؤشراته وحدها وبلا شبكة أقسام والتشخيص مخفي',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // مؤشرات المدير الأربعة ظاهرة.
      expect(find.text('مبيعات اليوم'), findsOneWidget);
      expect(find.text('أرباح اليوم'), findsOneWidget);
      expect(find.text('أرصدة الصناديق'), findsOneWidget);
      expect(find.text('تنبيهات المخزون'), findsOneWidget);

      // شبكة بطاقات الأقسام ليست على الشاشة الرئيسية إطلاقاً —
      // الأقسام من الـ Drawer أو نافذة «جميع الأقسام» عند الطلب.
      expect(find.text('التشغيل اليومي'), findsNothing);
      expect(find.text('الجهات والأصناف'), findsNothing);
      expect(find.text('المال والتقارير'), findsNothing);
      expect(find.text('الإدارة والحوكمة'), findsNothing);

      // التشخيص مخفي افتراضياً — لا شريط ولا بطاقة سوداء داخل اللوحة.
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
      expect(find.textContaining('تشخيص الإقلاع'), findsNothing);
      expect(find.textContaining('صناديق:'), findsNothing);

      // بطاقة التنبيهات الذكية + الإجراءات السريعة + FAB المدير.
      expect(find.text('التنبيهات الذكية'), findsOneWidget);
      expect(find.text('نقطة البيع'), findsWidgets);
      expect(find.text('المزيد/الأقسام'), findsOneWidget);
      expect(find.text('إجراءات سريعة'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull,
          reason: 'لوحة المدير بلا أي استثناء رسم على 360×800');
    });

    testWidgets('الكاشير: مؤشراته الثلاثة حصراً — لا أرباح ولا مشتريات',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      state.switchRole(Role.cashier);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // مؤشرات الكاشير الثلاثة.
      expect(find.text('مبيعاتي اليوم'), findsOneWidget);
      expect(find.text('الوردية والصندوق'), findsOneWidget);
      expect(find.text('فواتيري اليوم'), findsOneWidget);

      // المحجوب عن الكاشير حرفياً: أرباح، أرصدة صناديق، مشتريات،
      // إعدادات، تنبيهات ذمم ومخزون عامة.
      expect(find.text('أرباح اليوم'), findsNothing);
      expect(find.text('أرصدة الصناديق'), findsNothing);
      expect(find.text('المشتريات'), findsNothing);
      expect(find.text('الإعدادات'), findsNothing);
      expect(find.text('التنبيهات الذكية'), findsNothing);
      expect(find.text('ذمم الموردين'), findsNothing);

      // أزرار الكاشير: نقطة البيع ضخمة + ورديتي + فواتيري + FAB بيع سريع.
      expect(find.text('نقطة البيع — بيع سريع'), findsOneWidget);
      expect(find.text('ورديتي'), findsOneWidget);
      expect(find.text('فواتيري'), findsOneWidget);
      expect(find.text('بيع سريع'), findsOneWidget);
      expect(tester.takeException(), isNull,
          reason: 'لوحة الكاشير بلا أي استثناء رسم على 360×800');
    });

    testWidgets('المحاسب: المستحقات والإقفال المالي وبلا أرباح اليوم',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      state.switchRole(Role.accountant);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // مؤشرات المحاسب الأربعة.
      expect(find.text('مبيعات اليوم'), findsOneWidget);
      expect(find.text('ذمم الموردين'), findsOneWidget);
      expect(find.text('المستحقات الآجلة'), findsOneWidget);
      expect(find.text('الإقفال المالي'), findsOneWidget);

      // أرباح اليوم ليست من مؤشرات المحاسب.
      expect(find.text('أرباح اليوم'), findsNothing);

      // أزرار المحاسب الأربعة.
      expect(find.text('الحسابات'), findsOneWidget);
      expect(find.text('الصناديق'), findsOneWidget);
      expect(find.text('قيد/تقرير سريع'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('أمين المخزن: مؤشرات مخزون حصراً وبلا أي مبيعات أو أرباح',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      state.switchRole(Role.warehouseKeeper);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // مؤشرات أمين المخزن الأربعة.
      expect(find.text('أصناف تحت حد الطلب'), findsOneWidget);
      expect(find.text('الصلاحية المراقَبة'), findsOneWidget);
      expect(find.text('أوامر شراء بانتظار الاستلام'), findsOneWidget);
      expect(find.text('تحويلات اليوم'), findsOneWidget);

      // لا مؤشر مالي إطلاقاً لهذا الدور.
      expect(find.text('أرباح اليوم'), findsNothing);
      expect(find.text('مبيعات اليوم'), findsNothing);
      expect(find.text('أرصدة الصناديق'), findsNothing);

      // أزراره الثلاثة.
      expect(find.text('الأصناف والمخزون'), findsOneWidget);
      expect(find.text('المشتريات والاستلام'), findsOneWidget);
      expect(find.text('التحويلات'), findsOneWidget);
      expect(find.text('استلام سريع'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('المشتريات محجوبة عن الكاشير عبر canSee نفسها',
        (tester) async {
      final state = await _readyState(tester);
      state.switchRole(Role.cashier);
      expect(state.canSee(AppSection.purchases), isFalse);
      expect(state.canSee(AppSection.reports), isFalse);
      expect(state.canSee(AppSection.pos), isTrue);
      expect(state.canSee(AppSection.invoices), isTrue);
    });
  });

  group('نافذة جميع الأقسام — الأقسام عند الطلب حصراً', () {
    testWidgets('زر «المزيد/الأقسام» يفتح النافذة ويغلق بعد الاختيار',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      await _tapClearOfFab(
        tester,
        find.byKey(const ValueKey('dashboard-all-sections')),
      );
      await _frame(tester);
      await _frame(tester);
      // النافذة تحمل المجموعات الأربع مرشّحة RBAC.
      expect(find.text('جميع الأقسام'), findsOneWidget);
      expect(find.text('التشغيل اليومي'), findsOneWidget);
      expect(find.text('الجهات والأصناف'), findsOneWidget);
      expect(find.text('المال والتقارير'), findsOneWidget);
      expect(find.text('الإدارة والحوكمة'), findsOneWidget);

      // اختيار «الأصناف» داخل النافذة يفتح القسم ويغلق النافذة.
      final tile = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('الأصناف'),
      ).first;
      await tester.ensureVisible(tile);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(tile, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 600));
      expect(state.selectedSection, AppSection.items,
          reason: 'النقر على الأصناف في النافذة يفتح القسم');
      expect(find.text('جميع الأقسام'), findsNothing,
          reason: 'النافذة تُغلق بعد اختيار القسم');
    });
  });

  group('زر الرجوع — لا خروج من التطبيق أبداً داخل قسم أو نافذة', () {
    testWidgets('من قسم فرعي: الرجوع يعيد لوحة القيادة ولا يخرج',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // فتح قسم فرعي (الأصناف) من نافذة جميع الأقسام.
      await _tapClearOfFab(
        tester,
        find.byKey(const ValueKey('dashboard-all-sections')),
      );
      await _frame(tester);
      await _frame(tester);
      final tile = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('الأصناف'),
      ).first;
      await tester.ensureVisible(tile);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(tile, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 600));
      expect(state.selectedSection, AppSection.items);

      // زر الرجوع النظامي → لوحة القيادة، والتطبيق حي لا يخرج.
      await _pressBack(tester);
      expect(state.selectedSection, AppSection.dashboard,
          reason: 'الرجوع من قسم فرعي يعيد لوحة القيادة');
      expect(find.byType(AppBar), findsOneWidget,
          reason: 'التطبيق حي — لا خروج');
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('زر الرجوع الظاهر في AppBar يعيد لوحة القيادة أيضاً',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      await _tapClearOfFab(
        tester,
        find.byKey(const ValueKey('dashboard-all-sections')),
      );
      await _frame(tester);
      await _frame(tester);
      final tile = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('الأصناف'),
      ).first;
      await tester.ensureVisible(tile);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(tile, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 600));
      expect(state.selectedSection, AppSection.items);

      // زر الرجوع الظاهر في AppBar (leading arrow_back) — يُبحث داخل
      // الـ AppBar حصراً (أيقونة سهم الرجوع موجودة في أزرار أخرى).
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.arrow_back),
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.arrow_back),
        ),
      );
      await _frame(tester);
      expect(state.selectedSection, AppSection.dashboard);
      // وفي لوحة القيادة يختفي زر الرجوع من الـ AppBar ويبقى زر القائمة.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.arrow_back),
        ),
        findsNothing,
      );
      expect(find.byIcon(Icons.menu), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الـ Drawer مفتوح: الرجوع يغلقه حصراً ولا يخرج',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      final scaffold =
          tester.firstState<ScaffoldState>(find.byType(Scaffold));
      expect(scaffold.isDrawerOpen, isFalse);

      await tester.tap(find.byIcon(Icons.menu));
      await _frame(tester);
      await _frame(tester);
      expect(scaffold.isDrawerOpen, isTrue,
          reason: 'الـ Drawer فُتح بزر القائمة');

      // زر الرجوع النظامي يغلق الـ Drawer حصراً — القسم كما هو ولا خروج.
      await _pressBack(tester);
      expect(scaffold.isDrawerOpen, isFalse,
          reason: 'الرجوع أغلق الـ Drawer فقط');
      expect(state.selectedSection, AppSection.dashboard,
          reason: 'القسم لم يتغير');
      expect(find.byType(AppBar), findsOneWidget,
          reason: 'التطبيق حي — لا خروج');
      expect(tester.takeException(), isNull);
    });

    testWidgets('نافذة Sheet مفتوحة: الرجوع يغلقها حصراً ولا يغيّر القسم',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      state.switchRole(Role.cashier);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // فتح نافذة «ورديتي» — الزر يُنقر بعيداً عن نطاق الـ FAB العائم.
      await _tapClearOfFab(
        tester,
        find.byKey(const ValueKey('qa-my-shift')),
      );
      await _frame(tester);
      await _frame(tester);
      expect(find.text('ورديتي اليوم'), findsOneWidget,
          reason: 'نافذة الوردية مفتوحة');
      expect(find.text('الصندوق الحالي'), findsOneWidget);

      // زر الرجوع النظامي يغلق النافذة حصراً.
      await _pressBack(tester);
      expect(find.text('ورديتي اليوم'), findsNothing,
          reason: 'الرجوع أغلق الـ Sheet فقط');
      expect(state.selectedSection, AppSection.dashboard,
          reason: 'القسم لم يتغير ولا خروج');
      expect(find.byType(AppBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('على لوحة القيادة: الرجوع يعرض تلميح النقرتين ولا يخرج',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // نقرة الرجوع الأولى على لوحة القيادة → تلميح فقط ولا خروج.
      // (الـ SnackBar العائم لا ينضج مؤقّته داخل نطاق الاختبار في هذا
      // الإصدار — فلا يُفحص اختفاؤه بعد المهلة حصراً وجود التلميح نفسه.)
      await _pressBack(tester);
      expect(find.textContaining('اضغط رجوع مرة أخرى للخروج'), findsOneWidget,
          reason: 'نمط النقرتين — تلميح صريح');
      expect(find.byType(AppBar), findsOneWidget,
          reason: 'التطبيق حي — لا خروج بعد نقرة واحدة');
      expect(state.selectedSection, AppSection.dashboard);
      expect(tester.takeException(), isNull);
    });
  });
}
