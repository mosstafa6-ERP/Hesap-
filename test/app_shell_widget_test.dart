/// اختبارات الهيكل الواجهي — منفذان:
/// 1. شاشة عريضة 1600×1200: الشريط الثابت + التنقل + مبدّل الأدوار.
/// 2. هاتف 360×800: بلا شريط ثابت إطلاقاً (Drawer فقط)، صفر RenderFlex
///    Overflow على كل شاشة، ونافذة «حول» تعرض رقم الإصدار.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab/main.dart' as root_entry;
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/diagnostics.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/version.dart';

/// منفذ الاختبار العريض — سطح المكتب.
void _wideView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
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
  await tester.pumpWidget(const HesabApp());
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
      expect(find.textContaining('الفرع الرئيسي'), findsOneWidget);

      // (ب) بطاقات KPI حقيقية من InMemoryDb حقيقية مهيأة كبذرة التطبيق نفسه
      //     (لا Mocks): صندوقا الليرة والدولار بأرصدتهما الافتتاحية.
      expect(find.text('صندوق الليرة'), findsOneWidget);
      expect(find.text('صندوق الدولار'), findsOneWidget);
      expect(find.text('5000000.00'), findsOneWidget);
      expect(find.text('150.00'), findsOneWidget);
      // البذرة موجودة → بطاقة الحالة الفارغة غائبة حصراً.
      expect(find.text('لا توجد صناديق نقدية بعد'), findsNothing);

      // (ج) زر نقطة البيع الضخم موجود ومرئي داخل حدود الهاتف تماماً
      //     (لا مُدفوعاً خارج الشاشة ولا مخفياً).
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
      // تعارض مقصود عبر الخدمة الحقيقية: صندوق بنفس معرّف البذرة قبل الإقلاع.
      final conflicted = AppState();
      conflicted.db.run('pre-conflict', (db) {
        conflicted.cash.createRegister(
          session: conflicted.session,
          id: 'R-SYP',
          name: 'تعارض مقصود للاختبار',
          currencyCode: 'SYP',
          openingBalanceMinor: 100,
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
      });
      await tester.pumpWidget(HesabApp(appState: conflicted));
      await tester.pump();
      await tester.pumpAndSettle();

      // حالة الخطأ الصريحة بدل الفراغ الصامت الذي ظهر على الهاتف سابقاً.
      expect(find.text('تعذّر تهيئة النظام'), findsOneWidget);
      expect(find.textContaining('حدث خطأ أثناء تجهيز البيانات'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      _assertNoLayoutException(tester, 'شاشة الخطأ (هاتف)');

      // إعادة المحاولة تعمل: التعارض باقٍ فتبقى الرسالة (سلوك محدد)،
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

      // فتح الـ Drawer ثم إغلاقه بنقرة الحاجب: MaterialApp بلا لغة يرسم
      // الـ Drawer من اليسار (LTR) — فالحاجب على يمين الشاشة.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.text(kAppName), findsOneWidget); // القائمة ظاهرة فوق الجسم
      await tester.tapAt(const Offset(345, 600)); // نقرة على الحاجب يميناً
      await tester.pumpAndSettle();

      // بعد الإغلاق: كامل محتوى اللوحة عاد مكانه داخل حدود الشاشة.
      expect(find.text(kAppName), findsNothing); // القائمة أُغلقت
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);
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
      await tester.tap(find.byTooltip('Open navigation menu'));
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
        await tester.tap(find.byTooltip('Open navigation menu'));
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
      await tester.tap(find.byTooltip('Open navigation menu'));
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
      await tester.tap(find.byTooltip('Open navigation menu'));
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
      await _boot(tester);
      _assertNoLayoutException(tester, 'شريط التشخيص (هاتف)');

      // الشريط مبني من AppState الحقيقية المهيأة كبذرة التطبيق: صناديقان
      // (الليرة والدولار) وصفر فواتير قبل أي بيع، والإقلاع جاهز بدور مدير.
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);
      expect(find.textContaining('الحالة: جاهز'), findsOneWidget);
      expect(find.textContaining('الدور: مدير'), findsOneWidget);
      expect(find.textContaining('صناديق: 2'), findsOneWidget);
      expect(find.textContaining('فواتير: 0'), findsOneWidget);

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
      await tester.tap(find.byTooltip('Open navigation menu'));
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
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('لوحة القيادة 2026').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('صناديق: 2'), findsOneWidget);
      expect(find.textContaining('فواتير: 1'), findsOneWidget);
      _assertNoLayoutException(tester, 'الشريط بعد البيع (هاتف)');
    });

    testWidgets('لوحة الخطأ العربية تُعرض بدل الشاشة الرمادية عند فشل رسم أي ويدجت',
        (tester) async {
      // محاكاة ما يحدث عند استثناء أثناء البناء: ErrorWidget.builder يُدعى
      // بنسخته الجديدة — النص العربي الكامل ظاهر لا فراغ/رمادي.
      final previousHandler = FlutterError.onError;
      final originalBuilder = ErrorWidget.builder;
      addTearDown(() {
        // إعادة ضبط المعالجات حتى لا تتسرب للجدار التالي.
        kLastUiError.value = null;
        FlutterError.onError = previousHandler;
        ErrorWidget.builder = originalBuilder;
      });

      installDiagnostics();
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

  group('نقطة الإقلاع الجذرية — مسار APK الفعلي حرفياً', () {
    testWidgets(
        'الجذر lib/main.dart يركّب التشخيص ويرسم لوحة القيادة كاملة على الهاتف 360×800',
        (tester) async {
      final originalBuilder = ErrorWidget.builder;
      final originalHandler = FlutterError.onError;
      addTearDown(() {
        ErrorWidget.builder = originalBuilder;
        FlutterError.onError = originalHandler;
        kLastUiError.value = null;
      });

      _phoneView(tester);
      // الاستدعاء الذي ينفذه APK الهاتف حرفياً: bootRootApp من lib/main.dart.
      root_entry.bootRootApp();
      await tester.pump(); // تركيب الشجرة وإطارة التحميل.

      // التشخيص رُكِّب فعلاً من نقطة الإقلاع الجذرية — نفس الواجهة تُرجع
      // لوحة الخطأ العربية بدل الشاشة الرمادية/الفارغة على الجهاز الحقيقي.
      final probe = FlutterErrorDetails(
        exception: StateError('فحص تركيب التشخيص من الجذر'),
        library: 'test',
      );
      expect(ErrorWidget.builder(probe), isA<DiagnosticErrorPanel>());

      await tester.pump(); // تسكين مؤقّت التهيئة الصفري.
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
      _assertNoLayoutException(tester, 'الجذر — إقلاع APK الفعلي (هاتف)');
    });
  });
}
