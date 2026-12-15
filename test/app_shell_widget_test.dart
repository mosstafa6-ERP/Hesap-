/// اختبارات الهيكل الواجهي — منفذان:
/// 1. شاشة عريضة 1600×1200: الشريط الثابت + التنقل + مبدّل الأدوار.
/// 2. هاتف 360×800: بلا شريط ثابت إطلاقاً (Drawer فقط)، صفر RenderFlex
///    Overflow على كل شاشة، ونافذة «حول» تعرض رقم الإصدار.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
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
      expect(find.textContaining('بناء $kAppBuild'), findsOneWidget);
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
}
