/// بوابة الاختبارات الإلزامية 6.1.2+58 — عقد عدم التجمّد حرفياً:
///
/// 1. **شاشة الإقلاع الحية:** فتح HesabBootstrapApp على هاتف 360×800
///    يُظهر «جارٍ تشغيل حساب+» وسطر التشخيص (الخطوة + وقت الانتظار) ثم
///    لوحة القيادة الكاملة.
/// 2. **فشل خطوة:** حقن عطل في خطوة البذر يعرض شاشة الخطأ الحمراء باسم
///    الخطوة ونص الاستثناء وزرَي «إعادة المحاولة» و«الدخول بوضع آمن».
/// 3. **عدم تجمّد اللوجو:** خلال ≤ 6 ثوانٍ يكون العرض إما لوحة القيادة
///    أو شاشة الخطأ — لا بقاء على شاشة الإقلاع/اللوجو أبداً، وخطوة
///    علّاقة فعلياً تُقطع بمهلة الـ 6 ثوانٍ وتنتهي بشاشة الخطأ باسمها.
/// 4. **الوضع الآمن:** زر «الدخول بوضع آمن (Safe Mode)» يفتح لوحة
///    القيادة بقاعدة مبسطة فارغة بلا أي تهيئة ثقيلة.
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/diagnostics.dart';

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً كما طُلب.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// حفظ واستعادة معالجات الأخطاء العالمية حول كل اختبار إقلاع.
void _installErrorTearDowns() {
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
}

/// هل لوحة القيادة ظاهرة فعلاً في الشجرة المرسومة؟
bool _dashboardShown(WidgetTester tester) =>
    find.text('لوحة القيادة 2026').evaluate().isNotEmpty;

/// مضخات محدودة الزمن — تمشي ساعة الاختبار الوهمية وتتوقف فور ظهور
/// اللوحة، بلا pumpAndSettle ضد أي مؤشرات حية أو مؤقتات انتظار.
Future<void> _pumpUntilDashboard(
  WidgetTester tester, {
  int pumps = 61,
  Duration step = const Duration(milliseconds: 100),
}) async {
  for (var i = 0; i < pumps && !_dashboardShown(tester); i++) {
    await tester.pump(step);
  }
}

void main() {
  group('عقد عدم التجمّد 6.1.2+58 — شاشة الإقلاع الحية والمهلات والوضع الآمن',
      () {
    testWidgets('الاختبار الإلزامي 1: شاشة الإقلاع تُظهر «جارٍ تشغيل حساب+» '
        'وسطر التشخيص ثم لوحة القيادة على 360×800', (tester) async {
      _phoneView(tester);
      _installErrorTearDowns();

      await tester.pumpWidget(const HesabBootstrapApp());
      // pump واحد بعد التركيب: الإطار الأول ASCII قُدّم، وشاشة الإقلاع
      // الحية (المرحلة 2) صارت هي الشجرة المرسومة للفاحص.
      await tester.pump();

      // شاشة الإقلاع الحية: النص العربي الصريح + المؤشر + سطر التشخيص
      // (الخطوة الحالية + وقت الانتظار) — تستمع إلى AppState عبر
      // ListenableBuilder فتتحدث مع كل خطوة.
      expect(find.text('جارٍ تشغيل حساب+...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('الخطوة الحالية:'), findsOneWidget);
      expect(find.textContaining('وقت الانتظار'), findsOneWidget);
      expect(find.byType(BootProgressScreen), findsOneWidget);

      // اكتمال التهيئة الحقيقية → لوحة القيادة الكاملة لا فراغ أبداً.
      await _pumpUntilDashboard(tester);
      expect(_dashboardShown(tester), isTrue,
          reason: 'اللوحة ظهرت من مسار الإقلاع الحقيقي على 360×800');
      expect(find.text('صندوق الليرة'), findsOneWidget,
          reason: 'بذرة الإقلاع اكتملت داخل مسار الإقلاع نفسه');
      expect(find.byType(BootProgressScreen), findsNothing,
          reason: 'شاشة الإقلاع تُستبدل باللوحة فور اكتمال التهيئة');
      expect(tester.takeException(), isNull);
    });

    testWidgets('الاختبار الإلزامي 2: فشل خطوة البذر يعرض شاشة الخطأ '
        'باسم الخطوة ونص الاستثناء وزرَي النجاة', (tester) async {
      _phoneView(tester);
      _installErrorTearDowns();

      await tester.pumpWidget(HesabBootstrapApp(
        appState: AppState(bootFaultForTest: 'seed'),
      ));
      await tester.pump(); // بعد الإطار الأول: شاشة الإقلاع الحية.
      // شاشة الإقلاع الحية أولاً — لا تجمّد ولا شاشة ساكنة.
      expect(find.text('جارٍ تشغيل حساب+...'), findsOneWidget);

      await _pumpUntilDashboard(tester); // اللوحة لن تظهر — عطل مقصود.
      await tester.pump(const Duration(milliseconds: 100));

      // شاشة الخطأ الحمراء العربية: اسم الخطوة الفاشلة + نص الاستثناء +
      // الزران معاً — لا شاشة بيضاء ولا بقاء على الإقلاع أبداً.
      expect(find.byType(BootProgressScreen), findsNothing);
      expect(find.textContaining('الخطوة الفاشلة'), findsOneWidget,
          reason: 'اسم الخطوة الفاشلة ظاهر على الشاشة');
      expect(find.textContaining('بذر البيانات الأولية'), findsWidgets,
          reason: 'خطوة البذر هي الفاشلة المسمّاة (في العنوان وفي نص الاستثناء)');
      expect(find.textContaining('عطل مقصود للاختبار'), findsOneWidget,
          reason: 'نص الاستثناء الأصلي ظاهر كاملاً');
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('الدخول بوضع آمن (Safe Mode)'), findsOneWidget);
      expect(_dashboardShown(tester), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الاختبار الإلزامي 3: خلال ≤ 6 ثوانٍ يكون العرض لوحة '
        'القيادة أو شاشة الخطأ — لا لوجو جامد أبداً (نجاح)', (tester) async {
      _phoneView(tester);
      _installErrorTearDowns();

      await tester.pumpWidget(const HesabBootstrapApp());
      // مضخات محدودة ≤ 6.1 ثانية وهمية: اللوحة تظهر قبل انتهاء المهلة.
      await _pumpUntilDashboard(tester);

      expect(_dashboardShown(tester), isTrue,
          reason: 'الإقلاع الناجح يصل اللوحة خلال ≤ 6 ثوانٍ');
      // لا شاشة إقلاع ولا لوجو جامد ولا شاشة خطأ بعد النجاح.
      expect(find.byType(BootProgressScreen), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الاختبار الإلزامي 3-ب: خطوة علّاقة فعلياً تُقطع بمهلة '
        'الـ 6 ثوانٍ وتنتهي بشاشة الخطأ باسم الخطوة — لا تجمّد أبدي',
        (tester) async {
      _phoneView(tester);
      _installErrorTearDowns();

      // خطوة db-open علّاقة فعلياً (تأخير محقون 10 ثوانٍ > المهلة 6).
      await tester.pumpWidget(HesabBootstrapApp(
        appState: AppState(
          bootStepDelayForTest: const Duration(seconds: 10),
        ),
      ));
      await tester.pump(); // بعد الإطار الأول: شاشة الإقلاع الحية.
      expect(find.text('جارٍ تشغيل حساب+...'), findsOneWidget);

      // المشي ساعة الاختبار ثانيةً ثانية حتى ثماني ثوانٍ: المهلة تُطلق
      // عند الثانية السادسة فتُقطع الخطوة وتظهر شاشة الخطأ فوراً.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 1));
      }

      expect(find.byType(FatalErrorScreen), findsOneWidget,
          reason: 'تجاوز المهلة 6 ثوانٍ → شاشة الخطأ لا تجمّد أبدي');
      expect(find.textContaining('انتهت المهلة القصوى'), findsOneWidget,
          reason: 'نص تجاوز المهلة ظاهر على الشاشة');
      expect(find.textContaining('فتح مخزن البيانات'), findsWidgets,
          reason: 'اسم الخطوة العلّاقة مسمّى (في العنوان وفي نص المهلة)');
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('الدخول بوضع آمن (Safe Mode)'), findsOneWidget);
      expect(find.byType(BootProgressScreen), findsNothing,
          reason: 'لا بقاء على شاشة الإقلاع بعد المهلة');
      expect(_dashboardShown(tester), isFalse);
      // تفريغ المؤقت الداخلي المهجور (تأخير الحقن 10 ثوانٍ يكمل طريقه
      // بلا أي أثر على الواجهة — دلالة timeout في Dart نفسها) حتى لا
      // يبقى مؤقت معلّق بعد تدمير الشجرة في نهاية الاختبار.
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('الاختبار الإلزامي 4: زر الوضع الآمن يفتح لوحة القيادة '
        'بقاعدة مبسطة فارغة بلا أي تهيئة ثقيلة', (tester) async {
      _phoneView(tester);
      _installErrorTearDowns();

      await tester.pumpWidget(HesabBootstrapApp(
        appState: AppState(bootFaultForTest: 'seed'),
      ));
      await tester.pump(); // بعد الإطار الأول: شاشة الإقلاع الحية.
      await _pumpUntilDashboard(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('الدخول بوضع آمن (Safe Mode)'), findsOneWidget);

      // الدخول بالوضع الآمن: بذرة مبسطة بلا تهيئة ثقيلة → اللوحة فوراً.
      await tester.tap(find.text('الدخول بوضع آمن (Safe Mode)'));
      await _pumpUntilDashboard(tester);

      expect(_dashboardShown(tester), isTrue,
          reason: 'الوضع الآمن يفتح اللوحة — المستخدم لا يبقى عالقاً أبداً');
      // القاعدة المبسطة: فارغة من البذرة الثقيلة وبها رسالة الحالة الصريحة.
      expect(find.text('صندوق الليرة'), findsNothing,
          reason: 'الوضع الآمن بلا بذرة ثقيلة — قاعدة فارغة مبسطة');
      expect(find.text('لا توجد صناديق نقدية بعد'), findsOneWidget,
          reason: 'الحالة الفارغة الصريحة بدل أي جسم فارغ');
      expect(find.byType(BootProgressScreen), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('زر إعادة المحاولة يعيد خطوات الإقلاع فعلياً فوق الحالة '
        'الحيّة (والعطل المحقون باقٍ فتبقى شاشة الخطأ بسلوك محدد)',
        (tester) async {
      _phoneView(tester);
      _installErrorTearDowns();

      await tester.pumpWidget(HesabBootstrapApp(
        appState: AppState(bootFaultForTest: 'db-open'),
      ));
      await tester.pump(); // بعد الإطار الأول: شاشة الإقلاع الحية.
      await _pumpUntilDashboard(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(FatalErrorScreen), findsOneWidget);

      await tester.tap(find.text('إعادة المحاولة'));
      await _pumpUntilDashboard(tester);
      await tester.pump(const Duration(milliseconds: 100));

      // العطل المحقون باقٍ داخل الحالة نفسها → شاشة الخطأ تعاد بنفس
      // الالتقاط (لا استثناء هارب ولا شاشة بيضاء في أي محاولة).
      expect(find.byType(FatalErrorScreen), findsOneWidget);
      expect(find.textContaining('فتح مخزن البيانات'), findsWidgets,
          reason: 'اسم الخطوة الفاشلة يعاد بنفس الالتقاط في كل محاولة');
      expect(tester.takeException(), isNull);
    });
  });
}
