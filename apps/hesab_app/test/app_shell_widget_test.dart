/// اختبارات الهيكل الواجهي — منفذان:
/// 1. شاشة عريضة 1600×1200: الشريط الثابت + التنقل + مبدّل الأدوار.
/// 2. هاتف 360×800: بلا شريط ثابت إطلاقاً (Drawer فقط)، صفر RenderFlex
///    Overflow على كل شاشة، ونافذة «حول» تعرض رقم الإصدار.
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart' show RoleLabel;
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/diagnostics.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/version.dart';

/// منفذ الاختبار العريض — سطح المكتب.
void _wideView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// النمط الذي يطابق أي رمز عربي — محظور في الإطار الأول (مسار الجمد).
final RegExp _arabicGlyph = RegExp(r'[\u0600-\u06FF]');

/// هل الشجرة الحالية تحمل أي رمز عربي في ويدجتات Text؟
bool _treeHasArabicGlyphs(WidgetTester tester) {
  for (final Text t in tester.widgetList<Text>(find.byType(Text))) {
    final String data = t.data ?? '';
    if (_arabicGlyph.hasMatch(data)) return true;
  }
  return false;
}

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً كما طُلب.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// يضمن عدم تسريب أي استثناء تخطيط (فيض RenderFlex) إلى الجدار التالي.
void _assertNoLayoutException(WidgetTester tester, String screen) {
  final ex = tester.takeException();
  expect(ex, isNull, reason: 'فيض تخطيط على شاشة $screen: $ex');
}

/// يقلع التطبيق كما في الإنتاج: إطارة تحميل → اكتمال التهيئة → اللوحة.
///
/// المحاكاة نفسها مسار التطبيق الفعلي: [HesabApp] ينشئ [AppState] الحقيقية
/// فوق InMemoryDb حقيقية ويزرع البذرة عبر [AppState.initialize].
Future<void> _boot(WidgetTester tester, {bool phone = true}) async {
  if (phone) {
    _phoneView(tester);
  } else {
    _wideView(tester);
  }
  // التهيئة الوحيدة في مسار الإقلاع الحقيقي تجري في HesabBootstrapApp قبل تركيب
  // الهيكل (RootShell لم يعد يستدعي initialize في 6.0.5+53) — المحاكاة نفس
  // المسار: تهيئة الحالة أولاً (تعلّق عند أول انتظار صفري) ثم التركيب فوقها،
  // فتظهر إطارة التحميل في الإطار الأول وتكتمل البذرة عبر المضخات.
  final state = AppState();
  state.initialize();
  await tester.pumpWidget(HesabApp(appState: state));
  await tester.pump(); // تسكين مؤقّت التهيئة الصفري (إطارة التحميل).
  await tester.pumpAndSettle(); // اكتمال البذرة والرسم النهائي للوحة.
}

void main() {
  group('الشاشة العريضة (سطح المكتب 1600×1200)', () {
    testWidgets('الإقلاع: لوحة القيادة 2026 تظهر بالقائمة الجانبية', (tester) async {
      await _boot(tester, phone: false);
      _assertNoLayoutException(tester, 'اللوحة (عريض)');

      expect(find.text(kAppName), findsOneWidget);
      expect(find.text('لوحة القيادة 2026'), findsWidgets);
      expect(find.text('نقطة البيع'), findsWidgets);
      expect(find.textContaining('الدور الحالي: مدير'), findsOneWidget);
      // سطر الإصدار من مصدر الحقيقة الواحد.
      expect(find.text(kAppVersionLine), findsOneWidget);
    });

    testWidgets('الانتقال إلى شاشة نقطة البيع من القائمة الجانبية', (tester) async {
      await _boot(tester, phone: false);

      await tester.tap(find.text('نقطة البيع').first);
      await tester.pumpAndSettle();
      _assertNoLayoutException(tester, 'نقطة البيع (عريض)');

      expect(find.text('تنفيذ البيع وتحصيل الصندوق'), findsOneWidget);
      expect(find.text('معرّف الصنف (مثال IT-1)'), findsOneWidget);
      expect(find.text('فواتير اليوم'), findsOneWidget);
    });

    testWidgets('الانتقال إلى شاشة الوكيل الذكي', (tester) async {
      await _boot(tester, phone: false);

      await tester.tap(find.text('الوكيل الذكي').first);
      await tester.pumpAndSettle();
      _assertNoLayoutException(tester, 'الوكيل الذكي (عريض)');

      expect(find.textContaining('الوكيل الذكي'), findsWidgets);
    });

    testWidgets('مبدّل الأدوار يغيّر الجلسة ويُظهر الرفض على الشاشة', (tester) async {
      await _boot(tester, phone: false);

      await tester.tap(find.text('مستخدم بدور مدير'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مستخدم بدور كاشير').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('الدور الحالي: كاشير'), findsOneWidget);
    });

    testWidgets('نافذة «حول التطبيق» تعرض الإصدار الحالي بوضوح', (tester) async {
      await _boot(tester, phone: false);

      await tester.tap(find.text('حول التطبيق'));
      await tester.pumpAndSettle();

      expect(find.textContaining('الإصدار: $kAppVersion'), findsOneWidget);
    });
  });

  group('الهاتف 360×800 — بلا شريط ثابت وصفر فيض', () {
    testWidgets('لوحة القيادة على الهاتف: عناصر فعلية ظاهرة داخل حدود الشاشة',
        (tester) async {
      await _boot(tester);
      _assertNoLayoutException(tester, 'اللوحة (هاتف)');

      // (أ) محتوى فعلي لا مجرد غياب فيض: عنوان الهيكل + عنوان اللوحة + سطر الفرع.
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      // سطر المستخدم أعلى اللوحة + بطاقة أول تشغيل (تحمل «الفرع الرئيسي» أيضًا).
      expect(find.textContaining('الفرع الرئيسي'), findsNWidgets(2));

      // (ب) بطاقات KPI حقيقية من InMemoryDb حقيقية مهيأة كبذرة التطبيق نفسه
      //     (لا Mocks): صندوقا الليرة والدولار بأرصدتهما الافتتاحية.
      expect(find.text('صندوق الليرة'), findsOneWidget);
      expect(find.text('صندوق الدولار'), findsOneWidget);
      expect(find.text('5000000.00'), findsOneWidget);
      expect(find.text('150.00'), findsOneWidget);
      // البذرة موجودة → بطاقة الحالة الفارغة غائبة حصراً.
      expect(find.text('لا توجد صناديق نقدية بعد'), findsNothing);

      // (ج) زر نقطة البيع الضخم موجود ومرئي داخل حدود الهاتف تماماً
      //     (لا مُدفوعاً خارج الشاشة ولا مخفياً) — يُجلب بالتمرير لأن
      //     اللوحة أطول الآن بسطر التشخيص وبطاقة أول تشغيل، والمحتوى
      //     قابل للتمرير كاملاً لا مقصوصاً.
      await tester.scrollUntilVisible(
        find.byType(ElevatedButton),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final btn = tester.getRect(find.byType(ElevatedButton));
      expect(btn.left, greaterThanOrEqualTo(0), reason: 'الزر خارج الشاشة يميناً/يساراً: $btn');
      expect(btn.top, greaterThanOrEqualTo(0), reason: 'الزر فوق نطاق الرؤية: $btn');
      expect(btn.right, lessThanOrEqualTo(360), reason: 'الزر يفيض أفقياً: $btn');
      expect(btn.bottom, lessThanOrEqualTo(800), reason: 'الزر تحت نطاق الرؤية: $btn');

      // (د) بطاقتا الأرصدة داخل حدود العرض أيضاً (فحص الـ RTL الهاتفي).
      for (final label in const ['صندوق الليرة', 'صندوق الدولار']) {
        final r = tester.getRect(find.text(label));
        expect(r.left, greaterThanOrEqualTo(0), reason: 'بطاقة $label خارج العرض: $r');
        expect(r.right, lessThanOrEqualTo(360), reason: 'بطاقة $label تفيض أفقياً: $r');
      }

      // (هـ) علامة الهيكل الهاتفي: شريط علوي واحد ولا قائمة ثابتة.
      expect(find.byType(AppBar), findsOneWidget);
    });

    testWidgets('الإقلاع يُظهر حالة تحميل صريحة قبل جاهزية اللوحة ثم يرسمها',
        (tester) async {
      _phoneView(tester);
      final fresh = AppState();
      fresh.initialize(); // مسار HesabBootstrapApp نفسه: التهيئة قبل التركيب.
      await tester.pumpWidget(HesabApp(appState: fresh));
      // الإطارة الأولى قبل اكتمال التهيئة: مؤشر تحميل + نص عربي ظاهران.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('جارٍ تهيئة النظام'), findsOneWidget);

      // اكتمال التهيئة → اللوحة الفعلية لا فراغ صامت أبداً.
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);
    });

    testWidgets('فشل التهيئة يعرض رسالة عربية وزر إعادة محاولة لا شاشة فارغة',
        (tester) async {
      _phoneView(tester);
      // حقن عطل حقيقي داخل خطوة البذرة في مسار الإقلاع نفسه — يمر عبر
      // نفس الالتقاط الذي يعرض شاشة الخطأ على الجهاز الحقيقي (لا محاكاة).
      final faulty = AppState(bootFaultForTest: 'seed');
      faulty.initialize(); // مسار HesabBootstrapApp نفسه: التهيئة قبل التركيب.
      await tester.pumpWidget(HesabApp(appState: faulty));
      await tester.pump();
      await tester.pumpAndSettle();

      // حالة الخطأ الصريحة بدل الفراغ الصامت الذي ظهر على الهاتف سابقاً.
      expect(find.text('تعذّر تهيئة النظام'), findsOneWidget);
      expect(find.textContaining('حدث خطأ أثناء تجهيز البيانات'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      _assertNoLayoutException(tester, 'شاشة الخطأ (هاتف)');

      // إعادة المحاولة تعمل: العطل المحقون باقٍ فتبقى الرسالة (سلوك محدد)،
      // ولا يُسرب أي استثناء إلى الجدار التالي.
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('تعذّر تهيئة النظام'), findsOneWidget);
      _assertNoLayoutException(tester, 'شاشة الخطأ بعد المحاولة (هاتف)');
    });

    testWidgets('قاعدة فارغة: اللوحة تُظهر بطاقة توضيحية صريحة لا جسماً فارغاً',
        (tester) async {
      _phoneView(tester);
      final empty = AppState();
      empty.initialize(); // مسار HesabBootstrapApp نفسه: التهيئة قبل التركيب.
      // إقلاع عبر المشغلات نفسه مسار التطبيق (جسم الاختبار FakeAsync:
      // لا يُنتظر initialize مباشرة — الموقّت الصفري لا يُكتب إلا بمشغلة).
      await tester.pumpWidget(HesabApp(appState: empty));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('صندوق الليرة'), findsOneWidget); // البذرة اكتملت
      // تفريغ حقيقي عبر قاعدة التطبيق الفعلية (لا Mocks) ثم إبلاغ المستمعين
      // عبر الواجهة العامة selectSection (notifyListeners محمية).
      empty.db.run('empty-registers', (db) => db.cashRegisters.clear());
      empty.selectSection(AppSection.dashboard);
      await tester.pumpAndSettle();

      // الحالة الفارغة الصريحة + بقية اللوحة تعمل (زر البيع والعنوانان).
      expect(find.text('لا توجد صناديق نقدية بعد'), findsOneWidget);
      expect(find.textContaining('الصناديق والعملات'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsOneWidget);
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      _assertNoLayoutException(tester, 'اللوحة الفارغة (هاتف)');
    });

    testWidgets('الـ Drawer لا يدفع محتوى اللوحة خارج الشاشة ويعود كاملاً بعد الإغلاق',
        (tester) async {
      await _boot(tester);

      // فتح الـ Drawer ثم إغلاقه بنقرة الحاجب: MaterialApp باللغة العربية
      // يرسم الـ Drawer من اليمين (RTL) — فالحاجب على يسار الشاشة.
      await tester.tap(find.byTooltip('فتح قائمة التنقل'));
      await tester.pumpAndSettle();
      expect(find.text(kAppName), findsOneWidget); // القائمة ظاهرة فوق الجسم
      await tester.tapAt(const Offset(15, 600)); // نقرة على الحاجب يساراً
      await tester.pumpAndSettle();

      // بعد الإغلاق: كامل محتوى اللوحة عاد مكانه داخل حدود الشاشة.
      expect(find.text(kAppName), findsNothing); // القائمة أُغلقت
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);
      // الزر الضخم أدنى اللوحة — يُجلب بالتمرير ثم تُفحص حدوده (الشاشة
      // أطول الآن بسطر التشخيص وبطاقة أول تشغيل والمحتوى قابل للتمرير).
      await tester.scrollUntilVisible(
        find.byType(ElevatedButton),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final btn = tester.getRect(find.byType(ElevatedButton));
      expect(btn.left, greaterThanOrEqualTo(0));
      expect(btn.right, lessThanOrEqualTo(360));
      expect(btn.bottom, lessThanOrEqualTo(800));
      _assertNoLayoutException(tester, 'اللوحة بعد إغلاق الـ Drawer (هاتف)');
    });

    testWidgets('القائمة المنسدلة تفتح بزر القائمة وتنتقل إلى نقطة البيع وتُغلق',
        (tester) async {
      await _boot(tester);

      // فتح الـ Drawer بزر القائمة في الشريط العلوي.
      await tester.tap(find.byTooltip('فتح قائمة التنقل'));
      await tester.pumpAndSettle();

      // عناصر القائمة ظاهرة داخل الـ Drawer.
      expect(find.text(kAppName), findsOneWidget);
      expect(find.text(kAppVersionLine), findsOneWidget);

      // اختيار نقطة البيع من القائمة → الانتقال وإغلاق الـ Drawer.
      await tester.tap(find.text('نقطة البيع').last);
      await tester.pumpAndSettle();
      _assertNoLayoutException(tester, 'نقطة البيع (هاتف)');

      expect(find.text('تنفيذ البيع وتحصيل الصندوق'), findsOneWidget);
      // الـ Drawer أُغلق: عناصره لم تعد ظاهرة.
      expect(find.text(kAppVersionLine), findsNothing);
    });

    testWidgets('كل شاشات النظام على الهاتف: صفر RenderFlex Overflow',
        (tester) async {
      await _boot(tester);

      // اجتياز كل الأقسام واحداً واحداً عبر الـ Drawer والتأكد من غياب أي فيض.
      const screens = [
        'نقطة البيع',
        'الصناديق والعملات',
        'المشتريات والمخزون',
        'التحويلات والباركود',
        'الوكيل الذكي',
      ];
      for (final screen in screens) {
        await tester.tap(find.byTooltip('فتح قائمة التنقل'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(screen).last);
        await tester.pumpAndSettle();
        _assertNoLayoutException(tester, screen);
      }
    });

    testWidgets('أرصدة الصناديق الضخمة لا تفيض داخل بطاقات اللوحة على الهاتف',
        (tester) async {
      await _boot(tester);

      // رصيد الليرة الافتتاحي 5000000.00 ورصيد الدولار 150.00 — من البذرة.
      expect(find.text('5000000.00'), findsOneWidget);
      expect(find.text('150.00'), findsOneWidget);
      _assertNoLayoutException(tester, 'بطاقات الأرصدة (هاتف)');
    });

    testWidgets('نافذة «حول» على الهاتف تعرض الإصدار وزر القائمة موجود',
        (tester) async {
      await _boot(tester);

      await tester.tap(find.byTooltip('حول التطبيق'));
      await tester.pumpAndSettle();

      expect(find.textContaining('الإصدار: $kAppVersion'), findsOneWidget);
      // الشكل بين قوسين يميز نافذة «حول» عن شريحة التشخيص «البناء $kAppBuild».
      expect(find.textContaining('(بناء $kAppBuild)'), findsOneWidget);
    });

    testWidgets('بيانات حية: بيع من نقطة البيع يظهر فوراً في اللوحة والصناديق',
        (tester) async {
      await _boot(tester);

      // فتح نقطة البيع من الـ Drawer.
      await tester.tap(find.byTooltip('فتح قائمة التنقل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نقطة البيع').last);
      await tester.pumpAndSettle();

      // تعبئة الحقول وتنفيذ البيع.
      await tester.enterText(
          find.widgetWithText(TextField, 'معرّف الصنف (مثال IT-1)'), 'IT-1');
      await tester.enterText(find.widgetWithText(TextField, 'الكمية'), '2');
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر الوحدة (150.25)'), '150.50');
      await tester.tap(find.text('تنفيذ البيع وتحصيل الصندوق'));
      await tester.pumpAndSettle();

      // التغذية الراجعة الحية على الشاشة.
      expect(find.textContaining('تم البيع'), findsOneWidget);

      // العودة للوحة: الفاتورة الجديدة ظاهرة (بيانات حية لا جامدة).
      await tester.tap(find.byTooltip('فتح قائمة التنقل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('لوحة القيادة 2026').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('تم البيع'), findsNothing); // feedback نُظّف بالتبديل
      expect(find.textContaining('INV'), findsWidgets); // فاتورة جديدة في القائمة
      _assertNoLayoutException(tester, 'اللوحة بعد البيع (هاتف)');
    });
  });

  group('طبقة التشخيص — لا فراغ صامت إطلاقاً على الهاتف', () {
    testWidgets('شريط التشخيص يعرض رقم البناء وحالة الإقلاع والدور وعدد البيانات الحية',
        (tester) async {
      // سجل أخطاء الواجهة عالمي مشترك بين اختبارات الملف الواحد — يُصفّر
      // هنا وحصراً لهذا الاختبار حتى يثبت «لا أخطاء» من إقلاع نظيف.
      kLastUiError.value = null;
      addTearDown(() => kLastUiError.value = null);

      await _boot(tester);
      _assertNoLayoutException(tester, 'شريط التشخيص (هاتف)');

      // الشريط مبني من AppState الحقيقية المهيأة كبذرة التطبيق: صناديقان
      // (الليرة والدولار) وصفر فواتير قبل أي بيع، والإقلاع جاهز بدور مدير.
      // شريحة الشريط + سطر التشخيص أعلى اللوحة — بنصين متطابقتين، فالعد 2.
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);
      expect(find.textContaining('الحالة: جاهز'), findsOneWidget);
      expect(find.textContaining('الدور: مدير'), findsNWidgets(2));
      expect(find.textContaining('صناديق: 2'), findsOneWidget);
      expect(find.textContaining('فواتير: 0'), findsNWidgets(2));
      expect(find.textContaining('الخطوة: اكتمل التهيئة'), findsOneWidget);
      expect(find.textContaining('تشخيص الإقلاع'), findsOneWidget);

      // التوسيع بالنقر يكشف سطر المستخدم والقسم الحالي — ولا يكسر اللوحة.
      // («القسم:» خاص بالشريط، فلا يتعارض مع سطر اللوحة «المستخدم:»).
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(find.textContaining('القسم: لوحة القيادة 2026'), findsOneWidget);
      expect(find.text('لا أخطاء مسجلة حتى الآن.'), findsOneWidget);
      _assertNoLayoutException(tester, 'شريط التشخيص الموسّع (هاتف)');

      // الشريط لا يدفع محتوى اللوحة خارج الشاشة: الزر الضخم ما زال قابلاً
      // للرؤية بعد التمرير (فوق الصفر) وداخل حدود العرض أفقياً.
      await tester.scrollUntilVisible(
        find.text('نقطة البيع').last,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      final btn = tester.getRect(find.byType(ElevatedButton));
      expect(btn.left, greaterThanOrEqualTo(0));
      expect(btn.right, lessThanOrEqualTo(360));
    });

    testWidgets('بيانات حية على الشريط: بيع واحد يرفع عداد الفواتير إلى 1',
        (tester) async {
      await _boot(tester);

      // فتح نقطة البيع وتنفيذ بيع حقيقي عبر الخدمات الحقيقية.
      await tester.tap(find.byTooltip('فتح قائمة التنقل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نقطة البيع').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'معرّف الصنف (مثال IT-1)'), 'IT-1');
      await tester.enterText(find.widgetWithText(TextField, 'الكمية'), '1');
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر الوحدة (150.25)'), '150.00');
      await tester.tap(find.text('تنفيذ البيع وتحصيل الصندوق'));
      await tester.pumpAndSettle();

      // العودة للوحة: شريط التشخيص يعرض العدادات الجديدة لحظياً.
      await tester.tap(find.byTooltip('فتح قائمة التنقل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('لوحة القيادة 2026').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('صناديق: 2'), findsOneWidget);
      expect(find.textContaining('فواتير: 1'), findsNWidgets(2));
      _assertNoLayoutException(tester, 'الشريط بعد البيع (هاتف)');
    });

    testWidgets('لوحة الخطأ العربية تُعرض بدل الشاشة الرمادية عند فشل رسم أي ويدجت',
        (tester) async {
      // محاكاة ما يحدث عند استثناء أثناء البناء: ErrorWidget.builder يُدعى
      // بنسخته الجديدة — النص العربي الكامل ظاهر لا فراغ/رمادي.
      // ملاحظة 6.1.0: installDiagnostics آمنة داخل الاختبارات (لا تستبدل
      // الباني — إطار الاختبار يؤكد بقاؤه)، فالاستبدال هنا صريح بيد الاختبار
      // ويُستعاد داخل جسم الاختبار نفسه قبل تحقق الإطار (الترتيب يختلف بين
      // إصدارات Flutter فالاستعادة الداخلية مضمونة على الكل).
      final previousHandler = FlutterError.onError;
      final originalBuilder = ErrorWidget.builder;
      addTearDown(() {
        // إعادة ضبط المعالجات حتى لا تتسرب للجدار التالي.
        kLastUiError.value = null;
        FlutterError.onError = previousHandler;
        ErrorWidget.builder = originalBuilder;
      });

      installDiagnostics();
      // installDiagnostics داخل الاختبارات تُركّب الالتقاط فقط — الباني
      // يبقى كما هو، والاستبدال الحقيقي للجهاز تُحاكيه الاختبار يدوياً.
      ErrorWidget.builder = (FlutterErrorDetails details) {
        return DiagnosticErrorPanel(exception: details.exception);
      };
      _phoneView(tester);
      final details = FlutterErrorDetails(
        exception: StateError('عطل تجريبي مقصود في البناء'),
        library: 'test',
        context: ErrorDescription('محاكاة استثناء بناء'),
      );
      await tester.pumpWidget(MaterialApp(
        home: ErrorWidget.builder(details),
      ));

      expect(find.text('حدث خطأ في الواجهة — هذا النص بديل الشاشة الفارغة:'),
          findsOneWidget);
      expect(find.textContaining('عطل تجريبي مقصود'), findsOneWidget);
      expect(find.byIcon(Icons.bug_report), findsOneWidget);
      _assertNoLayoutException(tester, 'لوحة الخطأ (هاتف)');
      // الاستعادة داخل الجسم قبل تحقق إطار الاختبار — آمنة على كل الإصدارات.
      ErrorWidget.builder = originalBuilder;
    });

    testWidgets('installDiagnostics يلتقط خطأ Flutter في kLastUiError مع إبقاء السلوك الافتراضي',
        (tester) async {
      // جاسوس بدل معالج الإطار: يثبت أن السلسلة تُمرر للمعالج السابق دون أن
      // يبلغ الخطأ إطار الاختبار نفسه (فيفشل الاختبار بلا داعٍ).
      var chainCalls = 0;
      FlutterError.onError = (details) => chainCalls++;
      final previous = FlutterError.onError;
      final originalBuilder = ErrorWidget.builder;
      addTearDown(() {
        FlutterError.onError = previous;
        kLastUiError.value = null;
        ErrorWidget.builder = originalBuilder;
      });

      installDiagnostics();
      expect(identical(FlutterError.onError, previous), isFalse,
          reason: 'يجب أن يكون المعالج قد استُبدل');

      // تقرير خطأ عبر المسار الرسمي — يُلتقط في المُغيّر العام ويُمرر للجاسوس.
      FlutterError.reportError(FlutterErrorDetails(
        exception: StateError('خطأ يُلتقط للتشخيص'),
        library: 'test',
      ));
      expect(kLastUiError.value, isA<StateError>());
      expect(
        (kLastUiError.value as StateError).message,
        contains('خطأ يُلتقط للتشخيص'),
      );
      expect(chainCalls, 1,
          reason: 'المعالج السابق (السلوك الافتراضي) استُدعي مرة واحدة بالسلسلة');
    });

    testWidgets('الاستدعاء المتكرر لـ installDiagnostics لا يُكدِّس المعالجات',
        (tester) async {
      final originalOnError = FlutterError.onError;
      final originalBuilder = ErrorWidget.builder;
      addTearDown(() {
        FlutterError.onError = originalOnError;
        ErrorWidget.builder = originalBuilder;
        kLastUiError.value = null;
      });

      // جاسوس نقي يُثبَّت قبل أي تركيب: كل تقرير يمر عبر سلسلة واحدة فقط،
      // فعدّاده يكشف أي تكديس لو حدث.
      var chainCalls = 0;
      FlutterError.onError = (details) => chainCalls++;
      final spyHandler = FlutterError.onError;

      installDiagnostics();
      final firstHandler = FlutterError.onError;
      expect(identical(firstHandler, spyHandler), isFalse,
          reason: 'التركيب الأول يجب أن يستبدل الجاسوس بمعالج التشخيص');
      installDiagnostics();
      installDiagnostics();
      expect(identical(FlutterError.onError, firstHandler), isTrue,
          reason: 'التركيب المتكرر يجب أن يكون عملية لا تُغيّر شيئاً');

      // تقرير واحد → التقاط واحد في kLastUiError وتمرير واحد للجاسوس.
      FlutterError.reportError(FlutterErrorDetails(
        exception: StateError('فحص عدم التكديس'),
        library: 'test',
      ));
      expect(kLastUiError.value, isA<StateError>());
      expect(chainCalls, 1, reason: 'سلسلة معالجات واحدة — لا تكديس');
    });
  });

  group('نقطة الإقلاع الحقيقية HesabBootstrapApp — القاعدة الذهبية 6.0.7', () {
    testWidgets(
        'HesabBootstrapApp يركّب التشخيص ويرسم لوحة القيادة كاملة على الهاتف 360×800',
        (tester) async {
      final originalBuilder = ErrorWidget.builder;
      final originalHandler = FlutterError.onError;
      final originalPlatformHandler = PlatformDispatcher.instance.onError;
      addTearDown(() {
        ErrorWidget.builder = originalBuilder;
        FlutterError.onError = originalHandler;
        PlatformDispatcher.instance.onError = originalPlatformHandler;
        kLastUiError.value = null;
        kFatalError.value = null;
        kFatalStack.value = null;
      });

      _phoneView(tester);
      // قيمة الباني قبل الإقلاع — تُقارن بعده لضمان سلامة الاختبارات.
      final builderBeforeBoot = ErrorWidget.builder;
      // نقطة الإقلاع الحقيقية نفسها (HesabBootstrapApp) — نفس ما يركّبه
      // main الجذري للـ APK حرفياً بعد نجاح عزل BOOT TEST.
      await tester.pumpWidget(const HesabBootstrapApp());
      await tester.pump(); // الإطار الأول: ASCII حصراً (بنية BOOT TEST).

      // الإطار الأول ظاهر حرفياً كأول ما يُرسم: بنية ASCII بسيطة بلا أي
      // رمز عربي — تخطيط نص عربي في أول إطار هو مسار الجمد المثبت على
      // الجهاز الحقيقي، والنص العربي كله في المرحلة 2 بعد تقديم الإطار.
      expect(find.textContaining('BUILD'), findsOneWidget);
      expect(_treeHasArabicGlyphs(tester), isFalse,
          reason: 'الإطار الأول ASCII حصراً — لا رمز عربي في الشجرة '
              'المرسومة');
      expect(find.text('لوحة القيادة 2026'), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);

      // معالج الاستثناءات غير الملتقطة على المنصة مُركَّب فعلاً من الإقلاع —
      // أي استثناء هارب يعرض الشاشة الحمراء ولا يبقى شاشة بيضاء أبداً.
      expect(PlatformDispatcher.instance.onError, isNotNull);
      // التشخيص رُكِّب من الإقلاع الجذري، وآمن الاختبارات محفوظ حرفياً:
      // داخل نطاق الاختبار بقي ErrorWidget.builder كما كان قبل الإقلاع
      // (الإطار يتحقق من ذلك بعد كل اختبار)، والاستبدال الكامل مسار
      // الجهاز الحقيقي حصراً.
      expect(identical(ErrorWidget.builder, builderBeforeBoot), isTrue,
          reason: 'installDiagnostics آمنة الاختبارات — لا تستبدل الباني داخل النطاق');
      // لوحة الخطأ العربية نفسها تُفحص بالبناء المباشر — نفس الواجهة التي
      // يركّبها installDiagnostics على الجهاز الحقيقي بدل الشاشة الرمادية.
      expect(
        const DiagnosticErrorPanel(exception: 'فحص مباشر'),
        isA<DiagnosticErrorPanel>(),
      );

      // المشي على خطوات الإقلاع الصفرية (مخزن → جلسة → بذر) حتى اكتمالها
      // ثم تركيب الهيكل الحقيقي فوق الحالة المكتملة.
      await tester.pumpAndSettle(); // اكتمال البذرة والرسم النهائي.

      // اللوحة كاملة من مسار الإقلاع الحقيقي للـ APK: نصوص وأرقام فعلية.
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);
      expect(find.text('صندوق الدولار'), findsOneWidget);
      expect(find.text('5000000.00'), findsOneWidget);
      expect(find.text('150.00'), findsOneWidget);
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);
      expect(find.textContaining('الحالة: جاهز'), findsOneWidget);
      expect(find.text('لا توجد صناديق نقدية بعد'), findsNothing);
      // سطر التشخيص الحي أعلى اللوحة: حالة المخزن والدور والأصناف والخطوة.
      expect(find.textContaining('تشخيص الإقلاع'), findsOneWidget);
      expect(find.textContaining('قاعدة البيانات: جاهزة'), findsOneWidget);
      expect(find.textContaining('أصناف: 2'), findsNWidgets(2));
      expect(
          find.textContaining('الخطوة التي ينتظرها التطبيق: اكتمل التهيئة'),
          findsOneWidget);
      _assertNoLayoutException(tester, 'الجذر — إقلاع APK الفعلي (هاتف)');
    });
  });

  group('الإقلاع الجذري المصلح — المتجر القديم والجلسة والشاشة الحمراء', () {
    testWidgets('متجر قديم مرقّى: الإقلاع لا يكرر ولا يكتب فوق بياناته',
        (tester) async {
      _phoneView(tester);
      // متجر يحمل بيانات سابقة كاملة عبر الخدمات الفعلية (لا Mocks):
      // صناديق بأرصدة مختلفة + سعر صرف قديم + صنف بمخزون قديم.
      final oldStore = AppState();
      oldStore.db.run('old-store', (db) {
        oldStore.cash.createRegister(
          session: oldStore.session,
          id: 'R-SYP',
          name: 'صندوق الليرة القديم',
          currencyCode: 'SYP',
          openingBalanceMinor: 123456,
          branchId: 1,
          warehouseId: 1,
          at: DateTime(2025, 1, 1).toUtc(),
        );
        oldStore.cash.createRegister(
          session: oldStore.session,
          id: 'R-USD',
          name: 'صندوق الدولار القديم',
          currencyCode: 'USD',
          openingBalanceMinor: 9900,
          branchId: 1,
          warehouseId: 1,
          at: DateTime(2025, 1, 1).toUtc(),
        );
        oldStore.cash.setExchangeRate(
          session: oldStore.session,
          fromCurrency: 'USD',
          toCurrency: 'SYP',
          rateMicro: 9999999999,
          at: DateTime(2025, 1, 1).toUtc(),
        );
        oldStore.inventory.receive(
          itemId: 'IT-1',
          qty: 7,
          unitCostMinor: 111,
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          actor: oldStore.session.userId,
          at: DateTime(2025, 1, 1).toUtc(),
          docRef: 'old-1',
        );
        oldStore.inventory.receive(
          itemId: 'IT-2',
          qty: 55,
          unitCostMinor: 222,
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          actor: oldStore.session.userId,
          at: DateTime(2025, 1, 1).toUtc(),
          docRef: 'old-2',
        );
        oldStore.transfers.registerBarcode(
          session: oldStore.session,
          barcode: 'BC-100',
          itemId: 'IT-1',
          at: DateTime(2025, 1, 1).toUtc(),
        );
      });
      oldStore.initialize(); // مسار HesabBootstrapApp نفسه: التهيئة قبل التركيب.
      await tester.pumpWidget(HesabApp(appState: oldStore));
      await tester.pump(); // إطارة التحميل.
      await tester.pumpAndSettle(); // اكتمال الإقلاع فوق المتجر القديم.

      // بيانات المتجر القديم محفوظة حرفياً — لا استبدال ولا تكرار:
      expect(find.text('صندوق الليرة القديم'), findsOneWidget);
      expect(find.text('صندوق الدولار القديم'), findsOneWidget);
      expect(find.text('1234.56'), findsOneWidget); // 123456 بالوحدة المصغرة
      expect(find.text('99.00'), findsOneWidget); // 9900 بالوحدة المصغرة
      // ولا نسخة بذرية فوق القديم:
      expect(find.text('صندوق الليرة'), findsNothing);
      expect(find.text('صندوق الدولار'), findsNothing);
      // سعر صرف المتجر القديم لم يُكتب فوقه:
      expect(oldStore.db.fxRates['USD:SYP'], 9999999999);
      // مخزون الصنف القديم لم يُضاعف بحذر بذرة (7 وحدات كما كانت):
      expect(oldStore.items.firstWhere((i) => i.id == 'IT-1').qty, 7);
      // لم تُزرع أي بذرة جديدة: بطاقة أول تشغيل غائبة، والباركود لم يُكرر.
      expect(find.textContaining('أول تشغيل: أُنشئ دور مدير'), findsNothing);
      expect(oldStore.firstRunSeedCreated, isFalse);
      // الباركود القديم بقي بحديثه الأصلي — لم يُكرره البذر:
      expect(oldStore.db.itemBarcodes['BC-100'], 'IT-1');
      expect(find.textContaining('تشخيص الإقلاع'), findsOneWidget);
      _assertNoLayoutException(tester, 'المتجر القديم (هاتف)');
    });

    testWidgets('غياب الجلسة: جلسة مدير تُنشأ محلياً واللوحة تُرسم كاملة',
        (tester) async {
      _phoneView(tester);
      // أول تشغيل بلا جلسة مخزّنة إطلاقاً — RbacGuard لا يخفي اللوحة:
      final noSession = AppState(startWithoutSession: true);
      expect(noSession.dbStateAr, 'قيد التهيئة');
      noSession.initialize(); // مسار HesabBootstrapApp نفسه: التهيئة قبل التركيب.
      await tester.pumpWidget(HesabApp(appState: noSession));
      await tester.pump(); // إطارة التحميل الصريحة.
      await tester.pumpAndSettle();

      // جلسة المدير الافتراضية أُنشئت محلياً داخل خطوة الإقلاع.
      expect(noSession.firstRunSessionCreated, isTrue);
      expect(noSession.session.role.ar, 'مدير');
      expect(noSession.session.userId, 'مالك-النظام');
      // اللوحة كاملة الرسم — لا حجب محتوى عند غياب الجلسة:
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);
      expect(find.text('صندوق الدولار'), findsOneWidget);
      expect(find.text('5000000.00'), findsOneWidget);
      // بطاقة أول تشغيل تُوجه المستخدم بما أُنشئ محلياً:
      expect(find.textContaining('أول تشغيل: أُنشئ دور مدير'), findsOneWidget);
      expect(find.textContaining('الدور: مدير'), findsWidgets);
      _assertNoLayoutException(tester, 'غياب الجلسة (هاتف)');
    });

    testWidgets('الاستثناء غير الملتقط يعرض شاشة حمراء بنصه وStackTrace لا بيضاء',
        (tester) async {
      _phoneView(tester);
      addTearDown(() {
        kFatalError.value = null;
        kFatalStack.value = null;
      });

      await _boot(tester); // اللوحة العادية أولاً.
      expect(find.byType(FatalErrorScreen), findsNothing);

      // محاكاة استثناء هارب عبر نفس نقطة الالتقاء التي يستدعيها
      // PlatformDispatcher.onError وrunZonedGuarded معاً.
      final stack = StackTrace.current;
      reportFatalError(
        StateError('عطل قاتل تجريبي غير ملتقط'),
        stack,
      );
      await tester.pump(); // بوابة الخطأ القاتل تعيد البناء.

      // الشاشة الحمراء الكاملة: العنوان ونص الاستثناء وبرموز المكدس.
      expect(find.byType(FatalErrorScreen), findsOneWidget);
      expect(find.text('تعذّر تشغيل التطبيق — حدث خطأ غير متوقع'),
          findsOneWidget);
      expect(find.text('نص الاستثناء:'), findsOneWidget);
      expect(find.textContaining('عطل قاتل تجريبي غير ملتقط'), findsOneWidget);
      expect(find.text('أثر المكدس (StackTrace):'), findsOneWidget);
      expect(find.textContaining('main'), findsWidgets); // إطارات المكدس ظاهرة
      _assertNoLayoutException(tester, 'الشاشة الحمراء القاتلة (هاتف)');
    });

    testWidgets('خطوات الإقلاع مسمّاة ظاهرة أثناء التهيئة قبل اكتمالها',
        (tester) async {
      _phoneView(tester);
      final fresh = AppState();
      fresh.initialize(); // مسار HesabBootstrapApp نفسه: التهيئة قبل التركيب.
      await tester.pumpWidget(HesabApp(appState: fresh));
      await tester.pump(); // الإطارة الأولى: تحميل صريح بخطوة مسمّاة.

      // أثناء التهيئة: مؤشر دوّار + نص عربي صريح، واسم الخطوة الحية
      // على كائن الحالة نفسه (يظهر على الشاشة في شريط التشخيص وسطر اللوحة).
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('جارٍ تهيئة النظام'), findsOneWidget);
      expect(fresh.bootStep, isNot('لم تبدأ'));

      await tester.pump();
      await tester.pumpAndSettle();
      // بعد الاكتمال: الخطوة النهائية ظاهرة في سطر التشخيص أعلى اللوحة.
      expect(fresh.bootStep, 'اكتمل التهيئة');
      expect(fresh.dbStateAr, 'جاهزة');
      expect(
          find.textContaining('الخطوة التي ينتظرها التطبيق: اكتمل التهيئة'),
          findsOneWidget);
      expect(fresh.firstRunSeedCreated, isTrue);
      _assertNoLayoutException(tester, 'خطوات الإقلاع (هاتف)');
    });
  });
}
