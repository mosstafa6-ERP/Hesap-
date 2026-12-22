/// بوابة إصلاحات 6.4.1 — الإصلاحات المؤكدة الخمسة على مقاس الهاتف المرجعي
/// 360×800 حصراً:
///
/// 1) سعر الصرف «15000» ينجح بلا خطأ: كانت الأنماط `\\d` مزدوجة الشرطة
///    داخل raw string فتطابق الشرطة لا الأرقام — بعد الإصلاح ينجح تحويل
///    بنسبة 15000 بلا «سعر غير صالح».
/// 2) لا نصوص تقنية على الشاشة: رفض الصلاحية رسالة عربية قصيرة
///    («هذا الإجراء متاح للمدير فقط») بلا اسم استثناء ولا اسم صلاحية،
///    وأزرار غير المصرَّح مخفية عن واجهته (زر تحديث سعر الصرف للمدير
///    حصراً)، وقواعد الحوكمة الثابتة داخل «تشخيص متقدم» حصراً.
/// 3) شريط التشخيص مخفي افتراضياً ويظهر من مفتاح «تشخيص متقدم» فقط
///    (أو عرض مؤقت بالضغط المطول يختفي وحده بعد ثماني ثوانٍ)، ويقرأ
///    الجلسة الحية فيعيد البناء عند تغيير الدور.
/// 4) SnackBar النجاح أخضر حصراً — «حُدّث سعر الصرف» نجاح لا خطأ.
/// 5) بطاقة «أول تشغيل» مع زر إغلاق (×) تختفي بعد الإغلاق ولا تعود.
///
/// قاعدة الملف: لا pumpAndSettle — ضخ محدد حتمي، وإلغاء مؤقّت التشخيص
/// المؤقت في التهيئة والتنظيف فلا مؤقّتات معلّقة بعد أي اختبار.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/diagnostics.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/version.dart';
import 'package:hesab_app/widgets/app_ui.dart' show snackIsOk;

/// مقاس الهاتف المرجعي — كل اختبارات هذه البوابة عليه حصراً.
const Size kPhoneSize = Size(360, 800);

/// حالة جاهزة فعلياً — التهيئة بتوقيت حقيقي عبر runAsync.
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

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = kPhoneSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// النصوص التقنية المحظورة على كل شاشة تاجر — لا ظهور إطلاقاً.
const List<String> kForbiddenTechnicalTexts = [
  'PermissionDeniedException',
  'manageCashRegisters',
  'الرفض في طبقة الخدمة',
  'فاحص الأسرار',
  'قواعد الحوكمة الثابتة',
];

void _expectNoTechnicalTexts(WidgetTester tester) {
  for (final t in kForbiddenTechnicalTexts) {
    expect(find.textContaining(t), findsNothing,
        reason: 'نص تقني محظور على واجهة التاجر: «$t»');
  }
}

void main() {
  setUp(() {
    // العزل: التشخيص مخفي في بداية كل اختبار ومؤقّته ملغى.
    cancelDiagnosticsAutoHide();
    kDiagnosticsVisible.value = false;
  });
  tearDown(() {
    cancelDiagnosticsAutoHide();
    kDiagnosticsVisible.value = false;
  });

  group('الإصلاح 1 — سعر الصرف 15000 ينجح بلا «سعر غير صالح»', () {
    testWidgets('تحويل بعملتين بنسبة 15000 ينجح للمدير', (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // فتح شاشة الصناديق والعملات.
      state.selectSection(AppSection.cashRegisters);
      await _frame(tester);

      // زر التحويل ظاهر للمدير ويُفتح النافذة.
      await tester.tap(find.byKey(const ValueKey('transfer-button')));
      await _frame(tester);
      await _frame(tester);

      // حقول النافذة: المبلغ بنسبة سعر الصرف 15000 حرفياً.
      final fields = find.byType(TextField);
      expect(fields, findsNWidgets(2),
          reason: 'نافذة التحويل تحمل حقلي المبلغ والسعر');
      await tester.enterText(fields.first, '100');
      await tester.enterText(fields.last, '15000');
      await _frame(tester);

      // تنفيذ التحويل — يجب أن ينجح بلا «سعر غير صالح».
      await tester.tap(find.widgetWithText(ElevatedButton, 'تحويل'));
      await _frame(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining('سعر غير صالح'), findsNothing,
          reason: 'نمط \\d المزدوج كان يرفض 15000 خطأً — بعد الإصلاح ينجح');
      expect(find.textContaining('تم التحويل'), findsOneWidget,
          reason: 'التحويل بنسبة 15000 نجح فعلاً');
      expect(tester.takeException(), isNull);
    });
  });

  group('الإصلاح 2 — رسائل عربية مفهومة وأزرار RBAC مخفية', () {
    testWidgets('رفض الصلاحية رسالة عربية قصيرة بلا اسم استثناء',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      state.switchRole(Role.accountant);
      final result = state.runOp('fx-denied-for-test', () {
        // المحاسب يحاول اعتماد سعر صرف — صلاحية المدير حصراً في الخدمة.
        state.cash.setExchangeRate(
          session: state.session,
          fromCurrency: 'USD',
          toCurrency: 'SYP',
          rateMicro: 15000000000,
          at: DateTime.now().toUtc(),
        );
        return 'لن يصل هذا أبداً';
      });
      expect(result.ok, isFalse);
      expect(result.message, 'هذا الإجراء متاح للمدير فقط',
          reason: 'رسالة عربية قصيرة مفهومة');
      expect(result.message.contains('PermissionDeniedException'), isFalse);
      expect(result.message.contains('manageCashRegisters'), isFalse);
      expect(result.message.contains('طبقة الخدمة'), isFalse);
    });

    testWidgets('زر تحديث سعر الصرف مخفي للمحاسب وظاهر للمدير',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);

      // المحاسب: زر «تحديث» يختفي ويُستبدل بتلميح واضح.
      state.switchRole(Role.accountant);
      await tester.pumpWidget(HesabApp(appState: state));
      state.selectSection(AppSection.settings);
      await _frame(tester);
      expect(find.byKey(const ValueKey('fx-update-button')), findsNothing,
          reason: 'زر التحديث لا يظهر لمن لا يملك manageCashRegisters');
      expect(find.text('التحديث للمدير حصراً'), findsOneWidget,
          reason: 'تلميح عربي واضح بدل زر يرفضه بعد النقر');
      _expectNoTechnicalTexts(tester);

      // المدير: الزر ظاهر ويفتح نافذة التحديث.
      state.switchRole(Role.manager);
      await _frame(tester);
      expect(find.byKey(const ValueKey('fx-update-button')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fx-update-button')));
      await _frame(tester);
      expect(find.text('تحديث سعر الصرف دولار → ليرة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('أزرار إدارة الصناديق تظهر للمدير حصراً في شاشة الصناديق',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);

      // المحاسب: لا إنشاء ولا تحويل ولا تعطيل — والإيداع/السحب متاحان
      // (صلاحية settlePayment تشمل المحاسب).
      state.switchRole(Role.accountant);
      await tester.pumpWidget(HesabApp(appState: state));
      state.selectSection(AppSection.cashRegisters);
      await _frame(tester);
      expect(find.text('صندوق جديد'), findsNothing);
      expect(find.text('تحويل بعملتين'), findsNothing);
      expect(find.text('تعطيل'), findsNothing);
      expect(find.text('إيداع'), findsWidgets);
      expect(find.text('سحب'), findsWidgets);
      _expectNoTechnicalTexts(tester);

      // الكاشير: لا إيداع ولا سحب ولا أي إدارة — كشف القراءة فقط.
      state.switchRole(Role.cashier);
      await _frame(tester);
      expect(find.text('صندوق جديد'), findsNothing);
      expect(find.text('إيداع'), findsNothing);
      expect(find.text('سحب'), findsNothing);
      expect(find.text('كشف'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('الإصلاح 3 — شريط التشخيص مخفي افتراضياً ومفتاحه من الإعدادات', () {
    testWidgets('مخفي افتراضياً — ويظهر من مفتاح «تشخيص متقدم» فقط',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // مخفي افتراضياً على اللوحة.
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
      expect(find.textContaining('صناديق:'), findsNothing);

      // فتح الإعدادات — المفتاح مغلق افتراضياً والشريط باقٍ مخفياً.
      state.selectSection(AppSection.settings);
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);

      // تفعيل «تشخيص متقدم» — البطاقة أسفل القائمة فنُمرّ إليها أولاً،
      // والنقر على مفتاح Switch داخلها يجعل الشريط يظهر فوراً.
      // بناء ListView كسول: سحبة يدوية لأقصى الأسفل تُخرج البطاقات
      // السفلية (الإشعارات والتشخيص وSaaS) إلى نافذة البناء فوراً.
      await tester.drag(find.byType(ListView).first, const Offset(0, -1500));
      await _frame(tester);
      final diagCard = find.byKey(
        const ValueKey('settings-diagnostics'),
        skipOffstage: false,
      );
      await tester.ensureVisible(diagCard);
      await _frame(tester);
      await tester.tap(find.descendant(
        of: diagCard,
        matching: find.byType(Switch),
      ));
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget,
          reason: 'الشريط يظهر من مفتاح الإعدادات حصراً');

      // القراءة الحية للجلسة: تبديل الدور يحدّث الشريط فوراً بلا دور قديم
      // (الشريط وبطاقة الجلسة في الإعدادات معاً — كلاهما يعرض الدور الحي).
      state.switchRole(Role.accountant);
      await _frame(tester);
      expect(find.textContaining('الدور: محاسب'), findsWidgets,
          reason: 'الشريط يقرأ الجلسة الحية ولا يعرض دوراً متجاوزاً');
      expect(find.textContaining('الدور: مدير'), findsNothing);

      // إعادة المفتاح للإغلاق — الشريط يختفي من كل الشاشات
      // (النقر على المفتاح نفسه بعد التمرير إليه).
      final diagCardOff = find.byKey(
        const ValueKey('settings-diagnostics'),
        skipOffstage: false,
      );
      await tester.ensureVisible(diagCardOff);
      await _frame(tester);
      await tester.tap(find.descendant(
        of: diagCardOff,
        matching: find.byType(Switch),
      ));
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الضغط المطول على العنوان عرض مؤقت يختفي وحده',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      final title = find.descendant(
        of: find.byType(AppBar),
        matching: find.text('لوحة القيادة 2026'),
      );
      await tester.longPress(title);
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);

      // المؤقّت المؤقت: بعد ثماني ثوانٍ يختفي الشريط وحده — فلا يبقى
      // ظاهراً بالخطأ بعد ضغطة عارضة على العنوان.
      await tester.pump(const Duration(seconds: 8));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('البناء $kAppBuild'), findsNothing,
          reason: 'العرض بالضغط المطول مؤقت ويختفي تلقائياً');
      expect(tester.takeException(), isNull);
    });
  });

  group('الإصلاح 4 — SnackBar النجاح أخضر حصراً', () {
    testWidgets('تحديث سعر الصرف 15000 من الإعدادات يظهر بنجاح أخضر',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      state.selectSection(AppSection.settings);
      await _frame(tester);

      // فتح نافذة التحديث وكتابة 15000 واعتمادها.
      await tester.tap(find.byKey(const ValueKey('fx-update-button')));
      await _frame(tester);
      final rateField = find.byType(TextField);
      expect(rateField, findsOneWidget);
      await tester.enterText(rateField, '15000');
      await _frame(tester);
      // زر الاعتماد مركّب بأيقونة (نوعه الخاص) — النقر على نصه مباشرة.
      await tester.tap(find.text('اعتماد'));
      await _frame(tester);
      await tester.pump(const Duration(milliseconds: 400));

      // الرسالة نجاح — واللون أخضر حصراً لا أحمر.
      expect(find.textContaining('حُدّث سعر الصرف'), findsOneWidget);
      final snack = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snack.backgroundColor, Colors.green.shade700,
          reason: 'نجاح تحديث السعر أخضر حصراً — لا أحمر');
      // والسعر الجديد معتمد فعلاً في المتجر.
      expect(state.fxRateUsdToSypMicro, 15000 * 1000000);
      expect(tester.takeException(), isNull);
    });

    testWidgets('استنتاج snackIsOk يعترف بـ«حُدّث» نجاحاً', (tester) async {
      expect(snackIsOk('حُدّث سعر الصرف: 1\$ = 15000 ل.س'), isTrue);
      expect(snackIsOk('هذا الإجراء متاح للمدير فقط'), isFalse);
    });
  });

  group('الإصلاح 5 — بطاقة أول تشغيل تُغلق بـ× ولا تعود', () {
    testWidgets('الزر × يخفي البطاقة حصراً في الجلسة', (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      // أول تشغيل فعلي: الجلسة والبذرة أُنشئتا في هذا الإقلاع.
      expect(
        state.firstRunSessionCreated || state.firstRunSeedCreated,
        isTrue,
      );
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // البطاقة ظاهرة مع زر الإغلاق.
      expect(find.byKey(const ValueKey('first-run-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('first-run-dismiss')), findsOneWidget);

      // الإغلاق — تختفي ولا تعود على اللوحة نفسها.
      await tester.tap(find.byKey(const ValueKey('first-run-dismiss')));
      await _frame(tester);
      expect(find.byKey(const ValueKey('first-run-card')), findsNothing,
          reason: 'بعد الإغلاق لا تعود البطاقة في الجلسة');
      expect(state.firstRunCardDismissed, isTrue);

      // التنقل خارج وداخل اللوحة — لا عودة للبطاقة.
      state.selectSection(AppSection.pos);
      await _frame(tester);
      state.selectSection(AppSection.dashboard);
      await _frame(tester);
      expect(find.byKey(const ValueKey('first-run-card')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('لا نصوص تقنية في شاشات التاجر — اللوحة والإعدادات والحوكمة', () {
    testWidgets('جولة كاملة على الشاشات بلا أي مصطلح تقني', (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // لوحة القيادة.
      _expectNoTechnicalTexts(tester);
      // الإعدادات (SaaS بلا رموز إنجليزية).
      state.selectSection(AppSection.settings);
      await _frame(tester);
      _expectNoTechnicalTexts(tester);
      expect(find.textContaining('(active)'), findsNothing,
          reason: 'حالة الاشتراك بالعربية لا باسم التعداد');
      // بناء كسول: سحبة لأقصى الأسفل تبني بطاقة SaaS السفلية قبل
      // مطابقة نصها الحرفي.
      await tester.drag(find.byType(ListView).first, const Offset(0, -1500));
      await _frame(tester);
      expect(find.text('لا مستأجرين مسجلين بعد'), findsOneWidget);
      // الحوكمة — قواعد الحوكمة الثابتة مخفية عن التاجر.
      state.selectSection(AppSection.governance);
      await _frame(tester);
      _expectNoTechnicalTexts(tester);
      // الصناديق — سطر التحويل إلى ل.س على سطرين واضحين بلا حذف:
      // 150.00 دولار بسعر 14500 = 2,175,000.00 ل.س مجمعة بالآلاف.
      state.selectSection(AppSection.cashRegisters);
      await _frame(tester);
      _expectNoTechnicalTexts(tester);
      expect(find.textContaining('= 2,175,000.00 ل.س'), findsOneWidget,
          reason: 'السطر الثاني واضح كاملاً بمجموعات الآلاف — لا حذف');
      expect(find.textContaining('150.00 \$'), findsWidgets,
          reason: 'السطر الأول بالرمز المفهوم للتاجر');
      expect(tester.takeException(), isNull);
    });
  });
}
