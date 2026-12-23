/// بوابة تلميع الواجهة إلى مستوى 2026 — 7.2.0+76 (اختبارات إلزامية).
///
/// هذه البوابة تُثبت الدليل البصري والسلوكي للتلميع كاملاً:
/// 1. **ذهبي ×16:** ثماني شاشات رئيسية × (فاتح + ليلي) — بخط NotoSansArabic
///    الحقيقي المحمّل من أصول التطبيق نفسه فالأشكال قابلة للتكرار حرفياً.
/// 2. POS أثناء التحديث يعرض Skeletons فعلاً — لا SizedBox فارغ أبداً.
/// 3. حالة الفراغ الموحدة تظهر بلا بيانات وزر «ابدأ البيع» يفتح الإدخال.
/// 4. زر «تنفيذ البيع» معطّل بصرياً وفعلياً (disabled=true) أثناء التنفيذ.
/// 5. Pull-to-refresh يستدعي state.refresh() ويرفع ختم التحديث فعلاً.
/// 6. الوضع الليلي مطبق على الثماني بلا استثناء رسم وسطوع خلفية داكن.
/// 7. زر الرجوع النظامي يغلق نافذة الدفع حصراً ولا يخرج من التطبيق.
/// 8. لا RenderFlex Overflow على 360×800 في الحالتين لكل الشاشات المعدلة.
library;

import 'dart:async';
import 'dart:io' show File;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/core/auth/session_store.dart' show MemoryKv;
import 'package:hesab_app/main.dart'
    show RootShell, buildHesabDarkTheme, buildHesabLightTheme;
import 'package:hesab_app/screens/accounts_screen.dart';
import 'package:hesab_app/screens/ai_chat_screen.dart';
import 'package:hesab_app/screens/cash_registers_screen.dart';
import 'package:hesab_app/screens/customers_screen.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/screens/fixed_assets_screen.dart';
import 'package:hesab_app/screens/governance_screen.dart';
import 'package:hesab_app/screens/hr_screen.dart';
import 'package:hesab_app/screens/invoices_screen.dart';
import 'package:hesab_app/screens/items_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hesab_app/screens/purchases_screen.dart';
import 'package:hesab_app/screens/reports_screen.dart';
import 'package:hesab_app/screens/settings_screen.dart';
import 'package:hesab_app/screens/suppliers_screen.dart';
import 'package:hesab_app/screens/warehouse_transfer_screen.dart';
import 'package:hesab_app/widgets/app_empty_state.dart';
import 'package:hesab_app/widgets/skeleton.dart';

import 'fixtures/test_harness.dart';

/// مقاس الهاتف المرجعي — فيزيائي 1080×1920 بكثافة 3.0 = منطقي 360×800.
const Size kPhonePhysical = Size(1080, 1920);
const double kPhoneDpr = 3.0;

/// الشاشات الثماني الرئيسية للصور الذهبية — بالترتيب الثابت.
final Map<String, Widget Function(AppState state)> kGoldenScreens =
    <String, Widget Function(AppState state)>{
  'dashboard': (s) =>
      DashboardScreen(state: s, onOpenPos: () {}, onOpenSection: (_) {}),
  'pos': (s) => PosScreen(state: s),
  'items': (s) => ItemsScreen(state: s),
  'invoices': (s) => InvoicesScreen(state: s),
  'purchases': (s) => PurchasesScreen(state: s),
  'customers': (s) => CustomersScreen(state: s),
  'reports': (s) => ReportsScreen(state: s),
  'settings': (s) => SettingsScreen(state: s),
};

/// كل الشاشات المعدلة في هذا الإصدار — لفحص اللافيض في الحالتين.
final Map<String, Widget Function(AppState state)> kPolishedScreens =
    <String, Widget Function(AppState state)>{
  ...kGoldenScreens,
  'suppliers': (s) => SuppliersScreen(state: s),
  'cash_registers': (s) => CashRegistersScreen(state: s),
  'accounts': (s) => AccountsScreen(state: s),
  'governance': (s) => GovernanceScreen(state: s),
  'hr': (s) => HrScreen(state: s),
  'fixed_assets': (s) => FixedAssetsScreen(state: s),
  'warehouse_transfer': (s) => WarehouseTransferScreen(state: s),
  'ai_agent': (s) => AiChatScreen(state: s),
};

/// تحميل الخط العربي الحقيقي كخط Roboto الأساسي في بيئة الاختبار —
/// يُقرأ من القرص مباشرة (يعمل من الجذر ومن حزمة التطبيق معاً —
/// rootBundle لا يرى أصول حزمة التطبيق عند التشغيل من الجذر).
Future<void> _loadRealArabicFont() async {
  final candidates = [
    File('apps/hesab_app/assets/fonts/NotoSansArabic-Regular.ttf'),
    File('assets/fonts/NotoSansArabic-Regular.ttf'),
  ];
  final file = candidates.firstWhere(
    (f) => f.existsSync(),
    orElse: () => throw StateError('خط NotoSansArabic غير موجود على القرص'),
  );
  final bytes = file.readAsBytesSync();
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  final loader = FontLoader('Roboto')..addFont(Future.value(data));
  await loader.load();
}

void main() {
  final h = TestHarness();
  var fontsLoaded = false;

  /// ضخ شاشة على مقاس الهاتف المرجعي داخل MaterialApp بالثيم المطلوب.
  Future<void> pumpPhone(
    WidgetTester tester,
    Widget Function(AppState) build, {
    bool dark = false,
    bool settle = true,
  }) async {
    tester.view.physicalSize = kPhonePhysical;
    tester.view.devicePixelRatio = kPhoneDpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await h.setUpForWidgets(tester);
    if (!fontsLoaded) {
      await tester.runAsync(_loadRealArabicFont);
      fontsLoaded = true;
    }
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildHesabLightTheme(),
        darkTheme: buildHesabDarkTheme(),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: Scaffold(
          // غلاف Scaffold يوفر أصل Material للشاشات بلا Scaffold داخلي
          // (الوكيل الذكي) — نفس نمط البوابة الاستجابية المثبتة.
          body: AnimatedBuilder(
            animation: h.state,
            builder: (_, __) => build(h.state),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  group('الصور الذهبية — ثماني شاشات × (فاتح + ليلي) = 16 صورة', () {
    for (final entry in kGoldenScreens.entries) {
      testWidgets('ذهبية ${entry.key} — فاتح', (tester) async {
        await pumpPhone(tester, entry.value);
        expect(tester.takeException(), isNull,
            reason: 'الشاشة ${entry.key} ترسم بلا استثناء في الفاتح');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${entry.key}_light.png'),
        );
      });

      testWidgets('ذهبية ${entry.key} — ليلي', (tester) async {
        await pumpPhone(tester, entry.value, dark: true);
        expect(tester.takeException(), isNull,
            reason: 'الشاشة ${entry.key} ترسم بلا استثناء في الليلي');
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/${entry.key}_dark.png'),
        );
      });
    }
  });

  group('الهياكل العظمية أثناء التحميل — لا فراغ صامت', () {
    testWidgets('POS أثناء التحديث يعرض Skeletons فعلاً (لا SizedBox فارغ)',
        (tester) async {
      await pumpPhone(tester, (s) => PosScreen(state: s));
      // لا هياكل قبل التحديث.
      expect(find.byType(SkeletonList), findsNothing);
      // بدء التحديث الحي — نافذة 300 مللي ثانية قابلة للقياس.
      unawaited(h.state.refresh());
      await tester.pump(const Duration(milliseconds: 80));
      expect(h.state.refreshing, isTrue,
          reason: 'علم التحديث مرفوع فعلاً خلال النافذة');
      // الهياكل ظاهرة فعلاً: قائمة وبطاقات وأسطر — لا فراغ ولا SizedBox.
      expect(find.byType(SkeletonList), findsOneWidget);
      expect(find.byType(SkeletonCard), findsWidgets);
      expect(find.byType(SkeletonLine), findsWidgets);
      // اكتمال التحديث — الهياكل تختفي والبيانات تعود كما هي.
      await tester.pumpAndSettle();
      expect(h.state.refreshing, isFalse);
      expect(find.byType(SkeletonList), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('لوحة القيادة أثناء التحديث تُظهر بطاقات هيكلية بدل المحتوى',
        (tester) async {
      await pumpPhone(
          tester,
          (s) => DashboardScreen(
              state: s, onOpenPos: () {}, onOpenSection: (_) {}));
      unawaited(h.state.refresh());
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byType(SkeletonCard), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.byType(SkeletonCard), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('حالة الفراغ الموحدة AppEmptyState', () {
    testWidgets('سلة POS الفارغة: الحالة الموحدة + زر «ابدأ البيع» يعمل',
        (tester) async {
      await pumpPhone(tester, (s) => PosScreen(state: s));
      expect(find.byType(AppEmptyState), findsWidgets,
          reason: 'السلة الفارغة تعرض الحالة الموحدة لا سطراً نصياً فقط');
      expect(find.text('السلة فارغة'), findsWidgets);
      expect(find.text('ابدأ البيع'), findsOneWidget);
      // زر الإجراء يفتح نافذة الإدخال اليدوي فعلاً — لا زر ميت.
      await tester.tap(find.byKey(const ValueKey('pos-cart-empty-start')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('إدخال صنف يدوي'), findsOneWidget,
          reason: '«ابدأ البيع» فتح نافذة الإدخال اليدوي فعلاً');
      expect(tester.takeException(), isNull);
    });

    testWidgets('فواتير فارغة: الحالة الموحدة تحمل زر الإضافة بمفتاحه القائم',
        (tester) async {
      await pumpPhone(tester, (s) => InvoicesScreen(state: s));
      expect(find.byType(AppEmptyState), findsWidgets);
      // المفتاح التاريخي add-invoice-empty باقٍ على زر الإجراء الموحد
      // فكل الاختبارات القائمة تعمل حرفياً.
      expect(find.byKey(const ValueKey('add-invoice-empty')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('منع النقر المزدوج على البيع — الزر معطّل أثناء التنفيذ', () {
    testWidgets('تنفيذ البيع: disabled=true أثناء نافذة التنفيذ ثم النافذة تفتح',
        (tester) async {
      await pumpPhone(tester, (s) => PosScreen(state: s));
      // إضافة صنف بالباركود (BC-D1 من الأرضية) حتى لا يرفض التنفيذ فارغاً.
      await tester.enterText(find.byType(TextField).first, 'BC-D1');
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      final checkout = find.byKey(const ValueKey('pos-checkout'));
      await tester.ensureVisible(checkout);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(checkout, warnIfMissed: false);
      // خلال نافذة 150 مللي ثانية: الزر معطّل فعلياً (disabled=true).
      await tester.pump(const Duration(milliseconds: 50));
      final button =
          tester.widget<FilledButton>(find.byKey(const ValueKey('pos-checkout')));
      expect(button.onPressed, isNull,
          reason: 'زر تنفيذ البيع معطّل بصرياً وفعلياً أثناء التنفيذ');
      expect(h.state.db.salesInvoices.length, 0,
          reason: 'لا بيع مكرر خلال نافذة التنفيذ');
      // بعد النافذة: نافذة الدفع تُفتح مرة واحدة حصراً.
      await tester.pumpAndSettle();
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Pull-to-refresh — يعيد تحميل البيانات فعلاً', () {
    /// لفتة سحب متعددة الخطوات — تعطي RefreshIndicator وقت التسليح
    /// (تراكم التجاوز) فتُستدعى onRefresh فعلاً كما على الجهاز.
    Future<void> _pullDown(WidgetTester tester, Finder target) async {
      final gesture = await tester.startGesture(tester.getCenter(target));
      await gesture.moveBy(const Offset(0, 100));
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.moveBy(const Offset(0, 150));
      await tester.pump(const Duration(milliseconds: 60));
      await gesture.up();
      await tester.pump();
    }

    testWidgets('السحب للأسفل في الأصناف يستدعي refresh ويرفع الختم',
        (tester) async {
      await pumpPhone(tester, (s) => ItemsScreen(state: s));
      final before = h.state.refreshStamp;
      expect(before, 0, reason: 'لا تحديث قبل السحب');
      await _pullDown(tester, find.byType(ListView).first);
      // تسوية كاملة: RefreshIndicator يطلق onRefresh بعد أنيميشن snap
      // (150 مللي ثانية) فلا تأكيد قبل اكتمالها.
      await tester.pumpAndSettle();
      expect(h.state.refreshStamp, greaterThan(before),
          reason: 'السحب أطلق refresh فعلاً (الختم تصاعد)');
      expect(h.state.refreshing, isFalse, reason: 'الدورة اكتملت');
      expect(tester.takeException(), isNull);
    });

    testWidgets('السحب في الفواتير (حالة الفراغ القابلة للسحب) يعيد التحميل',
        (tester) async {
      await pumpPhone(tester, (s) => InvoicesScreen(state: s));
      final before = h.state.refreshStamp;
      // الفواتير فارغة في الأرضية — الحالة الموحدة نفسها قابلة للسحب
      // (AlwaysScrollableScrollPhysics داخل AppEmptyState).
      await _pullDown(tester, find.byType(SingleChildScrollView).first);
      await tester.pumpAndSettle();
      expect(h.state.refreshStamp, greaterThan(before));
      expect(tester.takeException(), isNull);
    });
  });

  group('الوضع الليلي — مطبق على كل الشاشات بلا استثناء رسم', () {
    for (final entry in kPolishedScreens.entries) {
      testWidgets('ليلي: ${entry.key} يرسم بخلفية داكنة بلا استثناء',
          (tester) async {
        await pumpPhone(tester, entry.value, dark: true);
        expect(tester.takeException(), isNull,
            reason: 'الشاشة ${entry.key} ترسم بلا استثناء في الليلي');
        // الثيم الحي فعلاً داكن — لا وضع فاتح متسلل ولا نص أبيض على
        // خلفية بيضاء: خلفية الـ Scaffold (أو خلفية الثيم للشاشات بلا
        // Scaffold كالوكيل الذكي) داكنة السطوع.
        final scaffoldFinder = find.byType(Scaffold);
        final BuildContext ctx = scaffoldFinder.evaluate().isNotEmpty
            ? tester.element(scaffoldFinder.first)
            : tester.element(find.byType(AnimatedBuilder).first);
        final theme = Theme.of(ctx);
        expect(theme.brightness, Brightness.dark,
            reason: 'ثيم ${entry.key} في الليلي داكن فعلاً');
        final bg = scaffoldFinder.evaluate().isNotEmpty
            ? tester.widget<Scaffold>(scaffoldFinder.first).backgroundColor ??
                theme.scaffoldBackgroundColor
            : theme.scaffoldBackgroundColor;
        expect(bg.computeLuminance(), lessThan(0.5),
            reason: 'خلفية ${entry.key} في الليلي داكنة فعلاً');
      });
    }

    testWidgets('تفضيل الثيم يُحفظ محلياً ويُستعاد (system→dark→استعادة)',
        (tester) async {
      // محاكاة الجهاز: مخزن قيم آمن مشترك بين إقلاعين — نفس مسار
      // SecureStorageKv على المنصة لكن بحتمية ذاكرة الاختبار.
      final kv = MemoryKv();
      final first = AppState(secureKvForTest: kv);
      await tester.runAsync(() => first.initialize());
      expect(first.themeModePref, 'system',
          reason: 'الافتراضي حسب النظام');
      await first.setThemeModePref('dark');
      expect(first.themeModePref, 'dark');
      // استعادة في إقلاع جديد فوق المخزن نفسه — الحفظ المحلي فعلي
      // لا ذاكرة جلسة فقط.
      final second = AppState(secureKvForTest: kv);
      await tester.runAsync(() => second.initialize());
      await second.loadThemeModePref();
      expect(second.themeModePref, 'dark',
          reason: 'التفضيل المحفوظ يُستعاد في إقلاع جديد');
      // والقيمة غير الصالحة تُرفض والافتراضي يبقى.
      await first.setThemeModePref('invalid');
      expect(first.themeModePref, 'dark',
          reason: 'القيم خارج الثلاثة المسموحة تُرفض');
      first.dispose();
      second.dispose();
    });
  });

  group('زر الرجوع في النوافذ السفلية — يغلقها حصراً ولا يخرج من التطبيق', () {
    testWidgets('رجوع النظام يغلق نافذة الدفع ويبقى على نقطة البيع',
        (tester) async {
      tester.view.physicalSize = kPhonePhysical;
      tester.view.devicePixelRatio = kPhoneDpr;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await h.setUpForWidgets(tester);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildHesabLightTheme(),
          darkTheme: buildHesabDarkTheme(),
          home: RootShell(appState: h.state),
        ),
      );
      await tester.pumpAndSettle();
      // الانتقال إلى نقطة البيع عبر الحالة (نفس مسار القائمة الجانبية).
      h.state.selectSection(AppSection.pos);
      await tester.pumpAndSettle();
      // إضافة صنف ثم فتح نافذة الدفع.
      await tester.enterText(find.byType(TextField).first, 'BC-D1');
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      final checkout = find.byKey(const ValueKey('pos-checkout'));
      await tester.ensureVisible(checkout);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(checkout, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget,
          reason: 'نافذة الدفع مفتوحة فعلاً');
      // رجوع النظام — نفس مسار زر الرجوع الفعلي.
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      await nav.maybePop();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      // النافذة أُغلقت فقط — التطبيق ما زال على نقطة البيع ولم يخرج.
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsNothing,
          reason: 'زر الرجوع أغلق النافذة فقط');
      expect(find.text('نقطة البيع'), findsWidgets,
          reason: 'التطبيق ما زال حياً على نقطة البيع — لا خروج');
      expect(tester.takeException(), isNull);
    });
  });

  group('لا RenderFlex Overflow على 360×800 — فاتح وليلي للشاشات المعدلة', () {
    for (final entry in kPolishedScreens.entries) {
      for (final dark in [false, true]) {
        testWidgets(
            '${entry.key} — ${dark ? 'ليلي' : 'فاتح'} بلا فيض',
            (tester) async {
          await pumpPhone(tester, entry.value, dark: dark);
          expect(tester.takeException(), isNull,
              reason: 'شاشة ${entry.key} بلا RenderFlexOverflow '
                  'على 360×800 في ${dark ? 'الليلي' : 'الفاتح'}');
        });
      }
    }
  });
}
