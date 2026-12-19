/// بوابة توحيد الميزات 6.2.0+59 — «جمع الميزات في تطبيق واحد بلا تكرار»:
///
/// كل ميزة عاشت سابقاً في النواة والاختبارات حصراً صارت ملموسة من الشاشات
/// على هاتف 360×800:
/// 1. الحوكمة والنسخ (T19) قسم كامل يُفتح من اللوحة — لم تعد شاشة يتيمة.
/// 2. العملاء: كشف حساب وأعمار الذمم والإشعار الدائن والولاء (T14/T20).
/// 3. الأصول: تسجيل أصل وإهلاك شهري ومركز تكلفة وسند مصروف (T16).
/// 4. الأصناف: تصنيف بهامش قسم (T13) والتوليد الداخلي عبر الخدمة المختبرة.
/// 5. التقارير المتقدمة: ميزان مراجعة متوازن + أزرار الأبعاد (T18).
/// 6. الحسابات: الإقفال المالي — ملخص وإقفال الفترة الحية (T21).
/// 7. الإعدادات: المنصة كخدمة — إنشاء خطة وتسجيل مستأجر (الميزة 18).
/// 8. الوكيل الذكي: الأوامر المتقدمة تمر عبر AiAgentAdvancedService (T17).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/main.dart';

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// إقلاع حقيقي كامل: AppState → initialize عبر مشغلات الإطارات.
Future<AppState> _boot(WidgetTester tester) async {
  _phoneView(tester);
  final state = AppState();
  state.initialize();
  await tester.pumpWidget(HesabApp(appState: state));
  await tester.pump();
  await tester.pumpAndSettle();
  return state;
}

/// مفتاح الفترة الحية بصيغة YYYY-MM — فترة الإقلاع الفعلية.
String _currentPeriodKey() {
  final now = DateTime.now().toUtc();
  final m = now.month.toString().padLeft(2, '0');
  return '${now.year}-$m';
}

void main() {
  group('توحيد الميزات 6.2.0+59 — كل ميزة ملموسة من شاشتها على 360×800', () {
    testWidgets('1: قسم الحوكمة والنسخ يفتح من اللوحة ويظهر بطاقاته كاملة',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.governance);
      await tester.pumpAndSettle();

      // البطاقات العلوية ظاهرة دون تمرير.
      expect(find.text('الحوكمة والنسخ'), findsWidgets);
      expect(find.text('حالة الفوترة الإلكترونية (ZATCA)'), findsOneWidget);
      expect(find.text('النسخ الاحتياطي والاستعادة'), findsOneWidget);
      expect(find.text('سجل التدقيق (آخر الصفوف)'), findsOneWidget);

      // البطاقات السفلى داخل ListView الكسول — تمرير حتى الظهور.
      await tester.scrollUntilVisible(
        find.text('الأدوار والصلاحيات'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('الأدوار والصلاحيات'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('قواعد الحوكمة الثابتة'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('قواعد الحوكمة الثابتة'), findsOneWidget);
      expect(find.text('فحص نص بالفاحص'), findsOneWidget);
      expect(find.textContaining('الحزم الموثوقة'), findsOneWidget);
      expect(find.textContaining('صانع/مدقق'), findsOneWidget);
      expect(find.textContaining('سيادة البيانات'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('2: فاحص الأسرار يفحص نصاً نظيفاً فيعلن صفر أسرار',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.governance);
      await tester.pumpAndSettle();

      // زر الفاحص في البطاقة السفلى — تمرير حتى البناء ثم ضمان الظهور
      // الكامل داخل الإطار (بناء القائمة الكسول يسبق الظهور الفعلي).
      await tester.scrollUntilVisible(
        find.text('فحص نص بالفاحص'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(find.text('فحص نص بالفاحص'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('فحص نص بالفاحص'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'name: زبون\namount: 150');
      await tester.tap(find.text('فحص'));
      await tester.pumpAndSettle();

      expect(find.text('صفر أسرار — النص سليم (القاعدة 5).'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('3: كشف حساب العميل وأعمار الذمم وأزرار الولاء ظاهرة وتعمل',
        (tester) async {
      final state = await _boot(tester);
      final added = state.runOp('customer-add', () {
        final c = state.customersService.createCustomer(
          session: state.session,
          actor: state.session.userId,
          name: 'زبون التجربة',
          currency: 'SYP',
          creditLimitMinor: 1000000,
        );
        return 'أُضيف العميل «${c.name}» (${c.id})';
      });
      expect(added.ok, isTrue);
      state.selectSection(AppSection.customers);
      await tester.pumpAndSettle();

      // الأزرار الجديدة الأربعة ظاهرة.
      expect(find.text('إضافة عميل'), findsOneWidget);
      expect(find.text('أعمار الذمم'), findsOneWidget);
      expect(find.text('قاعدة الولاء'), findsOneWidget);
      expect(find.text('عرض موسمي'), findsOneWidget);

      // كشف الحساب من بطاقة العميل — رصيد افتتاحي صفر.
      await tester.tap(find.text('كشف حساب'));
      await tester.pumpAndSettle();
      expect(find.textContaining('الرصيد الافتتاحي'), findsOneWidget);
      expect(find.textContaining('الرصيد الختامي'), findsOneWidget);
      await tester.tap(find.text('إغلاق').last);
      await tester.pumpAndSettle();

      // أعمار الذمم — لا ذمم قائمة على متجر نظيف.
      await tester.tap(find.text('أعمار الذمم'));
      await tester.pumpAndSettle();
      expect(find.textContaining('لا ذمم قائمة'), findsOneWidget);
      await tester.tap(find.text('إغلاق').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('4: تسجيل أصل ثابت من الشاشة بقيد متوازن ثم إهلاكه شهرياً',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.fixedAssets);
      await tester.pumpAndSettle();

      expect(find.text('تسجيل أصل'), findsOneWidget);
      expect(find.text('إهلاك شهري'), findsOneWidget);
      expect(find.text('مركز تكلفة'), findsOneWidget);
      expect(find.text('سند مصروف'), findsOneWidget);

      await tester.tap(find.text('تسجيل أصل'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'ثلاجة عرض');
      await tester.enterText(find.byType(TextField).at(1), 'equipment');
      await tester.enterText(find.byType(TextField).at(2), '1200000');
      await tester.enterText(find.byType(TextField).at(3), '24');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(find.textContaining('سُجّل الأصل FA-'), findsOneWidget);
      expect(find.text('ثلاجة عرض (FA-000001)'), findsOneWidget);

      // الإهلاك الشهري للأصل نفسه.
      await tester.tap(find.text('إهلاك شهري'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'FA-000001');
      await tester.tap(find.text('ترحيل'));
      await tester.pumpAndSettle();
      expect(find.textContaining('رُحّل إهلاك الشهر'), findsOneWidget);
      expect(
        state.db.depreciationRuns.keys.any((k) => k.startsWith('FA-000001:')),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('5: ميزان المراجعة من شاشة التقارير متوازن من القيود الحية',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.reports);
      await tester.pumpAndSettle();

      // أزرار التقارير المتقدمة الستة.
      expect(find.text('ميزان المراجعة'), findsOneWidget);
      expect(find.text('التقرير الضريبي'), findsOneWidget);
      expect(find.text('مبيعات الفروع'), findsOneWidget);
      expect(find.text('مخزون المستودعات'), findsOneWidget);
      expect(find.text('انتهاء الدفعات'), findsOneWidget);
      expect(find.text('مقارنة الفترات'), findsOneWidget);

      await tester.tap(find.text('ميزان المراجعة'));
      await tester.pumpAndSettle();
      expect(find.textContaining('الإجمالي'), findsOneWidget);
      expect(find.textContaining('متوازن'), findsOneWidget);
      // بذرة الرصيد الافتتاحي تُنتج قيداً متوازناً فعلياً.
      expect(state.db.journalEntries, isNotEmpty);
      await tester.tap(find.text('إغلاق').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('6: الإقفال المالي — حركة نتيجة ثم إقفال الفترة بقيد متوازن',
        (tester) async {
      final state = await _boot(tester);
      // حركة نتيجة حقيقية: مركز تكلفة وسند مصروف (إيجار) في الشهر الحي —
      // الإقفال يرفض فترة بلا حركة نتيجة من النواة حصراً.
      final prepared = state.runOp('prep-close', () {
        final cc = state.expensesService.createCostCenter(
          session: state.session,
          name: 'مركز الفرع الرئيسي',
          at: DateTime.now().toUtc(),
        );
        final v = state.expensesService.createExpenseVoucher(
          session: state.session,
          category: 'rent',
          amountMinor: 500000,
          registerId: 'R-SYP',
          costCenterId: cc.id,
          memo: 'إيجار الشهر الحي',
          at: DateTime.now().toUtc(),
        );
        return 'سُجّل سند المصروف ${v.id}';
      });
      expect(prepared.ok, isTrue);
      state.selectSection(AppSection.accounts);
      await tester.pumpAndSettle();

      expect(find.text('الإقفال المالي للفترة'), findsOneWidget);
      expect(find.text('ملخص الفترة'), findsOneWidget);
      expect(find.text('إقفال الفترة'), findsOneWidget);
      expect(find.text('إعادة الفتح'), findsOneWidget);

      await tester.enterText(find.byType(TextField), _currentPeriodKey());
      await tester.tap(find.text('ملخص الفترة'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ملخص الفترة ${_currentPeriodKey()}'),
          findsOneWidget);
      await tester.tap(find.text('إغلاق').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('إقفال الفترة'));
      await tester.pumpAndSettle();
      expect(find.textContaining('أُقفلت الفترة ${_currentPeriodKey()}'),
          findsOneWidget);
      expect(state.periods.closedPeriods.contains(_currentPeriodKey()), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('7: المنصة كخدمة — إنشاء خطة وتسجيل مستأجر من الإعدادات',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.settings);
      await tester.pumpAndSettle();

      expect(find.text('المنصة كخدمة (SaaS)'), findsOneWidget);
      expect(find.text('إنشاء خطة'), findsOneWidget);
      expect(find.text('تسجيل مستأجر'), findsOneWidget);

      await tester.tap(find.text('إنشاء خطة'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'PLAN-BASIC');
      await tester.enterText(find.byType(TextField).at(1), 'الخطة الأساسية');
      await tester.enterText(find.byType(TextField).at(2), '100000');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(find.textContaining('أُنشئت الخطة'), findsOneWidget);
      expect(state.db.saasPlans.containsKey('PLAN-BASIC'), isTrue);

      await tester.tap(find.text('تسجيل مستأجر'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'متجر العلوي');
      await tester.enterText(find.byType(TextField).at(1), 'PLAN-BASIC');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.textContaining('سُجّل المستأجر'), findsOneWidget);
      expect(state.db.saasTenants.values.any((t) => t.name == 'متجر العلوي'),
          isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('8: تصنيف بهامش قسم من شاشة الأصناف يُنشئ التصنيف فعلياً',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.items);
      await tester.pumpAndSettle();

      expect(find.text('تصنيف بهامش'), findsOneWidget);
      await tester.tap(find.text('تصنيف بهامش'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'CAT-DAIRY');
      await tester.enterText(find.byType(TextField).at(1), 'قسم الألبان');
      await tester.enterText(find.byType(TextField).at(2), '25');
      // ربط الصنف فارغ — إنشاء التصنيف حصراً.
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      expect(find.textContaining('أُنشئ التصنيف CAT-DAIRY'), findsOneWidget);
      expect(state.db.categories.containsKey('CAT-DAIRY'), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('9: الوكيل الذكي ينفذ الأوامر المتقدمة عبر الخدمة المتقدمة',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.aiAgent);
      await tester.pumpAndSettle();

      // أمر متقدم (T17) — أعمار الذمم.
      await tester.enterText(find.byType(TextField), 'أعمار الذمم');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('أعمار الذمم'), findsOneWidget);
      expect(find.textContaining('ذمم'), findsWidgets);
      // النتيجة من الخدمة المتقدمة: رسالة أعمار لا «أمر غير مفهوم».
      expect(find.textContaining('أمر غير مفهوم'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
