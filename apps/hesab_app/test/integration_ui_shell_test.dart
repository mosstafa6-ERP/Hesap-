/// اختبارات تكامل الهيكل الواجهي — كل ملفات main/widgets/screens تعمل معاً:
/// RootShell + AppSidebar + DiagnosticBar + الشاشات الست عشرة + لوحة القيادة
/// وبطاقاتها + حجب RBAC + نافذة «حول» + شاشات الإقلاع الثلاث.
///
/// قاعدة إلزامية في هذا الملف: **لا pumpAndSettle إطلاقاً** — بعض الشاشات
/// تحمل مؤشرات دوّارة لا نهائية فيتعلّق الانتظار اللانهائي (مهلة افتراضية
/// 10 دقائق). الضخ المحدود `pump(ms)` حتمي وآمن دائماً.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/diagnostics.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/version.dart';
import 'package:hesab_app/widgets/app_sidebar.dart';

/// حالة جاهزة فعلياً — التهيئة تُشغّل بتوقيت حقيقي عبر `runAsync` لأن جسم
/// testWidgets يعمل في نطاق FakeAsync: مؤقتات initialize (حتى Duration.zero)
/// لا تتقدم إلا بالضخ، فـ`await initialize()` المباشر قبل أول ضخ قفل تام.
Future<AppState> _readyState(WidgetTester tester) async {
  final state = AppState();
  await tester.runAsync(() => state.initialize());
  return state;
}

/// إطاران بعد كل تفاعل — تكفي لإتمام أي حركة واجهة قصيرة دون انتظار لانهائي.
Future<void> _frame(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 150));
}

void main() {
  group('لوحة القيادة — تغطية الأقسام كاملة', () {
    test('بطاقات الشبكة تغطي كل الأقسام عدا لوحة القيادة نفسها', () {
      final cardSections = kDashboardCards.map((c) => c.section).toSet();
      final expected = AppSection.values.toSet()..remove(AppSection.dashboard);
      expect(cardSections, equals(expected));
      expect(kDashboardCards.length, 15);
      // بطاقة «الوكيل الذكي» موجودة بعد إصلاح التكامل.
      expect(
        kDashboardCards.map((c) => c.section),
        contains(AppSection.aiAgent),
      );
      // كل بطاقة عنوان غير فارغ.
      for (final card in kDashboardCards) {
        expect(card.title.length, greaterThanOrEqualTo(3));
      }
    });

    test('عناوين الأقسام الستة عشر غير فارغة ولا تتكرر', () {
      final titles = AppSection.values.map((s) => s.titleAr).toList();
      expect(titles, everyElement(isNotEmpty));
      expect(titles.toSet().length, titles.length);
      final icons = AppSection.values.map((s) => s.iconChar).toList();
      expect(icons, everyElement(isNotEmpty));
    });

    test('البطاقة الأولى هي المبيعات وآخر بطاقة هي الوكيل الذكي', () {
      expect(kDashboardCards.first.section, AppSection.pos);
      expect(kDashboardCards.last.section, AppSection.aiAgent);
    });
  });

  group('الهيكل الجذري — التنقل بين الشاشات الست عشرة', () {
    testWidgets('كل قسم يفتح من الشريط الجانبي بلا أي استثناء',
        (tester) async {
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      for (final section in AppSection.values) {
        // التمرير حتى البلاطة إن كانت أسفل القائمة ثم النقر عليها.
        final tile = find.text(section.titleAr).first;
        await tester.ensureVisible(tile);
        await _frame(tester);
        await tester.tap(tile, warnIfMissed: false);
        await _frame(tester);
        expect(tester.takeException(), isNull,
            reason: 'شاشة ${section.titleAr} فشلت في الرسم');
        expect(state.selectedSection, section,
            reason: 'النقر على ${section.titleAr} لم يبدّل القسم');
      }
    });

    testWidgets('الهاتف الضيق: شريط علوي + Drawer منسدل بنفس الأقسام',
        (tester) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // تحت نقطة الكسر: لا شريط ثابت — شريط علوي بعنوان القسم وزر قائمة.
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byIcon(Icons.menu), findsOneWidget);
      // الشريط الجانبي كسول البناء — لا يظهر إلا بعد فتح الـ Drawer.
      expect(find.byType(AppSidebar), findsNothing);
      expect(find.byType(Drawer), findsNothing);

      // فتح الـ Drawer: الشريط الجانبي يُبنى الآن بداخله بكل بلاطات الأقسام.
      await tester.tap(find.byIcon(Icons.menu));
      await _frame(tester);
      expect(find.byType(Drawer), findsOneWidget);
      expect(find.byType(AppSidebar), findsOneWidget);
      // بلاطات الـ Drawer قائمة لَيّة البناء (ListView) — القسم البعيد
      // لا يُبنى إلا عند التمرير إليه، فنمرر لكل قسم حتى يظهر ثم نتحقق
      // (منذ 6.4.0 لا شبكة بطاقات على اللوحة تُبقي كل العناوين مبنية).
      final drawerScrollable = find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(Scrollable),
      ).first;
      for (final section in AppSection.values) {
        final tile = find.descendant(
          of: find.byType(Drawer),
          matching: find.text(section.titleAr),
        );
        await tester.scrollUntilVisible(
          tile.first,
          -120,
          scrollable: drawerScrollable,
        );
        await _frame(tester);
        expect(tile, findsWidgets,
            reason: 'القسم ${section.titleAr} يجب أن يظهر في الـ Drawer');
      }

      // اختيار قسم من الـ Drawer يغلقه وينتقل للشاشة — البلاطة تُبحث داخل
      // الـ Drawer حصراً («نقطة البيع» تظهر أيضاً في زر اللوحة الطولي).
      // القائمة لَيّة البناء: نعود بالتمرير إلى بلاطة نقطة البيع أولاً
      // لأن ما تبعد عن مساحة الـ cache يُبنى ويُفك عند التمرير فقط.
      final posTile = find.descendant(
        of: find.byType(Drawer),
        matching: find.text(AppSection.pos.titleAr),
      );
      // نعود بالتمرير اليدوي إلى بلاطة نقطة البيع حتى تُبنى من جديد
      // (ما تبعد عن الـ cache يُفك عند التمرير فلا يجدته dragUntilVisible).
      for (var i = 0;
          i < 30 &&
              !tester.any(posTile);
          i++) {
        await tester.drag(drawerScrollable, const Offset(0, 200));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(tester.any(posTile), isTrue,
          reason: 'بلاطة نقطة البيع تُبنى بعد العودة بالتمرير');
      await _frame(tester);
      await tester.tap(posTile.first, warnIfMissed: false);
      await _frame(tester);
      expect(state.selectedSection, AppSection.pos,
          reason: 'النقر على بلاطة نقطة البيع لم يبدّل القسم');
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.text(AppSection.pos.titleAr), findsWidgets);
    });

    testWidgets('حجب RBAC في الشريط: الكاشير يرى ثلاثة أقسام حصراً',
        (tester) async {
      final state = await _readyState(tester);
      state.switchRole(Role.cashier);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      final allowed = AppSection.values.where(state.canSee).toList();
      // 7.0.0+74: الإعدادات انسحبت من سطح الكاشير — الرئيسية + البيع +
      // الفواتير حصراً (مطلب المهمة: لا إعدادات ولا حوكمة ولا HR).
      expect(allowed.toSet(), {
        AppSection.dashboard,
        AppSection.pos,
        AppSection.invoices,
      });
      for (final section in allowed) {
        expect(find.text(section.titleAr), findsWidgets);
      }
      // الأقسام المحجوبة لا تُعرض أصلاً في الشريط.
      expect(find.text(AppSection.hr.titleAr), findsNothing);
      expect(find.text(AppSection.governance.titleAr), findsNothing);
      expect(find.text(AppSection.suppliers.titleAr), findsNothing);
      expect(find.text(AppSection.settings.titleAr), findsNothing);
    });

    test('مصفوفة canSee مكتملة لكل دور × قسم ولا ترمي أبداً', () {
      for (final role in Role.values) {
        final state = AppState(initialRole: role);
        for (final section in AppSection.values) {
          expect(() => state.canSee(section), returnsNormally,
              reason: 'canSee غير معرّفة للدور ${role.ar}');
        }
      }
    });

    testWidgets('نافذة «حول» تعرض رقم الإصدار والبناء الصحيحين',
        (tester) async {
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      await tester.tap(find.text('حول التطبيق'));
      await _frame(tester);

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.textContaining('الإصدار: $kAppVersion (بناء $kAppBuild)'),
        findsOneWidget,
      );
    });
  });

  group('الشريط التشخيصي وطبقة التشخيص', () {
    testWidgets('الشريط التشخيصي مخفي افتراضياً ويظهر بمفتاحه بكل بياناته',
        (tester) async {
      // عزل صريح: مفتاح التشخيص يبدأ مخفياً حصراً حتى بعد أي فشل سابق.
      kDiagnosticsVisible.value = false;
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // المخفي افتراضياً بعد استقرار الإقلاع — لا مساحة دائمة أعلى الشاشة.
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
      expect(find.textContaining('صناديق:'), findsNothing);
      expect(find.textContaining('فواتير:'), findsNothing);

      // المفتاح الموحد (الإعدادات/الضغط المطول) يظهره بكل بياناته.
      kDiagnosticsVisible.value = true;
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);
      expect(find.textContaining('الحالة:'), findsOneWidget);
      expect(find.textContaining('صناديق:'), findsOneWidget);
      // سطر تشخيص اللوحة يعود بالمفتاح نفسه — أصناف/فواتير يظهران فيه
      // وفي الشريط معاً (findsWidgets).
      expect(find.textContaining('أصناف:'), findsWidgets);
      expect(find.textContaining('فواتير:'), findsWidgets);

      // النقر يبدّل التفصيل: سطر المستخدم والقسم يظهران بعد التوسيع.
      await tester.tap(find.byIcon(Icons.expand_more));
      await _frame(tester);
      expect(find.textContaining('المستخدم:'), findsWidgets);
      expect(find.textContaining('القسم:'), findsOneWidget);

      // إخفاؤه من جديد يعيد المساحة فوراً.
      kDiagnosticsVisible.value = false;
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
    });

    testWidgets('الضغط المطول على عنوان الـ AppBar يُظهر الشريط التشخيصي',
        (tester) async {
      tester.view.physicalSize = const Size(600, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // عزل صريح — يبدأ مخفياً حتى لو ترك اختبار سابق المفتاح ظاهراً.
      kDiagnosticsVisible.value = false;
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
      // ضغط مطول على عنوان الشريط العلوي = مفتاح العرض الموحد — العنوان
      // يُبحث داخل الـ AppBar حصراً (عنوان اللوحة H1 يحمل نفس النص).
      final appbarTitle = find.descendant(
        of: find.byType(AppBar),
        matching: find.text(AppSection.dashboard.titleAr),
      );
      await tester.longPress(appbarTitle);
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);
      expect(find.textContaining('صناديق:'), findsOneWidget);

      // ضغط مطول ثانٍ يخفيه.
      await tester.longPress(appbarTitle);
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
    });

    test('installErrorCapture لا يُكدّس المعالجات ولا يرمي أبداً', () {
      expect(installErrorCapture, returnsNormally);
      expect(installErrorCapture, returnsNormally);
      expect(installErrorCapture, returnsNormally);
    });

    testWidgets('لوحة الخطأ العربية البديلة تعرض نص الاستثناء',
        (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Material(
            child: DiagnosticErrorPanel(
              exception: StateError('عطل اختبار مؤكد'),
            ),
          ),
        ),
      );
      expect(find.textContaining('حدث خطأ في الواجهة'), findsOneWidget);
      expect(find.textContaining('عطل اختبار مؤكد'), findsOneWidget);
    });
  });

  group('شاشات الإقلاع الثلاث — التكامل الحي', () {
    testWidgets('شاشة التقدم تستمع لـ AppState وتعرض الخطوة الحية',
        (tester) async {
      final state = AppState();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Material(
            child: BootProgressScreen(state: state),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('جارٍ تشغيل حساب+...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('الخطوة الحالية'), findsOneWidget);
      expect(find.textContaining('وقت الانتظار'), findsOneWidget);
    });

    testWidgets('الشاشة الحمراء الكاملة تعرض الأزرار واسم الخطوة الفاشلة',
        (tester) async {
      var retried = false;
      var safeMode = false;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Material(
            child: FatalErrorScreen(
              error: StateError('فشل اختباري'),
              stackTrace: StackTrace.current,
              failedStep: 'بذر البيانات الأولية للفرع الرئيسي',
              onRetry: () => retried = true,
              onSafeMode: () => safeMode = true,
            ),
          ),
        ),
      );

      expect(find.text('تعذّر تشغيل التطبيق — حدث خطأ غير متوقع'),
          findsOneWidget);
      expect(find.textContaining('الخطوة الفاشلة'), findsOneWidget);
      expect(find.textContaining('فشل اختباري'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('boot-retry-button')));
      await tester.tap(find.byKey(const ValueKey('boot-safe-mode-button')));
      expect(retried, isTrue);
      expect(safeMode, isTrue);
    });

    testWidgets('شاشة الخطأ بلا مستدعيات لا تعرض الأزرار', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: Material(
            child: FatalErrorScreen(
              error: 'بوابة وقت التشغيل',
              stackTrace: null,
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('boot-retry-button')), findsNothing);
      expect(find.byKey(const ValueKey('boot-safe-mode-button')), findsNothing);
      expect(find.textContaining('بوابة وقت التشغيل'), findsOneWidget);
    });

    test('الثوابت الحرفية لمسار الإقلاع ASCII متسقة مع الإصدار', () {
      expect(kAsciiBootTitle, contains('HESAB+'));
      expect(kAsciiBootTitle, contains('BUILD $kAppBuild'));
      expect(kAsciiBootStatus, contains('BOOT PATH OK'));
    });
  });
}
