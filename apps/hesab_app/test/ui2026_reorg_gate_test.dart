/// بوابة واجهة 2026 — إعادة التنظيم عبر نوافذ عند الطلب على الهاتف
/// 360×800: التنقل السفلي، الشريط التشخيصي المخفي افتراضياً وضغط
/// العنوان المطول، الشريط السفلي الثابت ونافذة الدفع في نقطة البيع،
/// شاشة الأصناف بلا صف كبسولات ونافذة تفاصيل الصنف، وأقسام التقارير
/// المطوية — كلها بلا أي RenderFlex Overflow وبلا أي لمس للنواة.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/diagnostics.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/screens/items_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hesab_app/screens/reports_screen.dart';
import 'package:hesab_app/version.dart';

/// مقاس الهاتف المرجعي — كل اختبارات هذه البوابة عليه حصراً.
const Size kPhoneSize = Size(360, 800);

/// حالة جاهزة فعلياً — التهيئة بتوقيت حقيقي عبر runAsync (نمط بوابة
/// الواجهة الموثق: نطاق FakeAsync يجمّد مؤقتات initialize).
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

void main() {
  setUp(() {
    // العزل: مفتاح التشخيص يبدأ مخفياً في كل اختبار وينتهي مخفياً.
    kDiagnosticsVisible.value = false;
  });
  tearDown(() {
    kDiagnosticsVisible.value = false;
  });

  group('واجهة 2026 — الهيكل والتنقل على 360×800', () {
    testWidgets('شريط تنقل سفلي بأقسام اليوم والشريط التشخيصي مخفي افتراضياً',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // شريط التشخيص لا يشغل مساحة دائمة أعلى الشاشة.
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);
      expect(find.textContaining('صناديق:'), findsNothing);

      // التنقل السفلي Material 3 بأقسام العمل اليومي + «المزيد» —
      // «الفواتير» تُبحث داخل الشريط حصراً (بطاقة اللوحة تحمل نفس الاسم).
      final nav = find.byType(NavigationBar);
      expect(nav, findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('الرئيسية')),
          findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('البيع')),
          findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('المخزون')),
          findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('الفواتير')),
          findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text('المزيد')),
          findsOneWidget);

      // الضغط المطول على عنوان الـ AppBar = مفتاح الشريط التشخيصي.
      final appbarTitle = find.descendant(
        of: find.byType(AppBar),
        matching: find.text('لوحة القيادة 2026'),
      );
      await tester.longPress(appbarTitle);
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);
      expect(find.textContaining('صناديق:'), findsOneWidget);

      // الضغط المطول ثانية يخفيه ويعيد المساحة.
      await tester.longPress(appbarTitle);
      await _frame(tester);
      expect(find.textContaining('البناء $kAppBuild'), findsNothing);

      expect(tester.takeException(), isNull,
          reason: 'الهيكل كامل بلا أي استثناء رسم');
    });
  });

  group('واجهة 2026 — نقطة البيع على 360×800', () {
    testWidgets('الشريط السفلي الثابت وزر «تنفيذ البيع» يفتح نافذة الدفع',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(
        MaterialApp(home: PosScreen(state: state)),
      );
      await _frame(tester);

      // الشريط السفلي الثابت — الإجمالي وزر التنفيذ ظاهران بلا تمرير.
      expect(find.byKey(const ValueKey('pos-checkout')), findsOneWidget);
      expect(find.text('تنفيذ البيع'), findsOneWidget);
      expect(find.textContaining('الإجمالي'), findsOneWidget);

      // لا صف أزرار ثانوية دائم — قائمة «المزيد» بدله.
      expect(find.byKey(const ValueKey('pos-more-menu')), findsOneWidget);
      expect(find.text('سند قبض'), findsNothing,
          reason: 'الأزرار الثانوية في قائمة المزيد لا في جسم الشاشة');

      // قائمة المزيد تفتح نافذة إدخال صنف يدوي.
      await tester.tap(find.byKey(const ValueKey('pos-more-menu')));
      await _frame(tester);
      expect(find.text('إدخال صنف يدوي'), findsOneWidget);
      await tester.tap(find.text('إدخال صنف يدوي'));
      await _frame(tester);

      // إدخال صنف فعلي عبر نافذة الإدخال (IT-1 × 2 بسعر 150.25) —
      // الحقول تُبحث بتسمياتها داخل النافذة لا بالترتيب في الشجرة.
      await tester.enterText(
        find.widgetWithText(TextField, 'معرّف الصنف (مثال IT-1)'),
        'IT-1',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'الكمية'),
        '2',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'سعر الوحدة (150.25)'),
        '150.25',
      );
      await tester.tap(find.byKey(const ValueKey('manual-add-cart')));
      await _frame(tester);

      // السلة تحمل البند والشريط الثابت يعرض إجماليه (300.50 → 30050) —
      // المبلغ في سطر السلة وملخص السلة والشريط معاً (findsWidgets).
      expect(find.textContaining('IT-1'), findsOneWidget);
      expect(find.textContaining('300.50'), findsWidgets);

      // إنهاء الـ SnackBar العائم قبل النقر: الضخ الأول يجعل مؤقت
      // الانصراف ينضج والثاني يكمل حركة الخروج حتى يُزال من الشجرة.
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 600));

      // زر «تنفيذ البيع» يفتح نافذة الدفع (Checkout Bottom Sheet).
      final invoicesBefore = state.invoices.length;
      await tester.tap(find.byKey(const ValueKey('pos-checkout')));
      await _frame(tester);
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget);
      expect(find.text('تأكيد الدفع'), findsOneWidget);
      // الإجمالي يظهر في نافذة الدفع وفي الشريط الثابت وبطاقة السطر معاً.
      expect(find.textContaining('الإجمالي: 300.50'), findsOneWidget);
      expect(find.textContaining('300.50'), findsWidgets);

      // تأكيد الدفع النقدي ينفّذ البيع عبر النواة حصراً — والضخ
      // الإضافي يضمن اكتمال انزلاق النافذة ودخول الـ SnackBar معاً.
      await tester.tap(find.text('تأكيد الدفع'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 450));
      expect(state.invoices.length, invoicesBefore + 1,
          reason: 'البيع عبر sellCash داخل runOp — لا مسار مختصر');
      expect(
        state.invoices.map((i) => i.totalMinor).contains(30050),
        isTrue,
        reason: '2 × 150.25 = 300.50 بالوحدة المصغرة 30050',
      );
      // المبلغ يظهر في: الـ SnackBar + الشريط الثابت + بطاقة فواتير اليوم
      // الجديدة معاً (findsWidgets).
      expect(find.textContaining('300.50'), findsWidgets);
      expect(find.textContaining('تم البيع'), findsOneWidget,
          reason: 'التغذية الراجعة الموحدة SnackBar نجاح');

      expect(tester.takeException(), isNull,
          reason: 'نافذة الدفع فتحت وأغلقت بلا أي Overflow');
    });
  });

  group('واجهة 2026 — الأصناف على 360×800', () {
    testWidgets('لا صف كبسولات والنقر على صنف يفتح نافذة تفاصيله',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(
        MaterialApp(home: ItemsScreen(state: state)),
      );
      await _frame(tester);

      // لا صف كبسولات طويل — الأزرار الفرعية ليست في جسم الشاشة.
      expect(find.text('بطاقة الكلفة'), findsNothing);
      expect(find.text('حركة المادة'), findsNothing);
      expect(find.text('طباعة باركود'), findsNothing);
      expect(find.text('تصنيف بهامش'), findsNothing);

      // شريط بحث + FAB إضافة صنف + بطاقة الصنف من البذرة.
      expect(find.byKey(const ValueKey('items-add-fab')), findsOneWidget);
      expect(find.byKey(const ValueKey('items-search')), findsOneWidget);
      expect(find.byKey(const ValueKey('item-card-IT-1')), findsOneWidget);

      // البحث الفوري يفلتر القائمة عرضياً فقط — بالمعرّف والاسم معاً.
      await tester.enterText(
          find.byKey(const ValueKey('items-search')), 'IT-1');
      await _frame(tester);
      expect(find.byKey(const ValueKey('item-card-IT-1')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('items-search')), '');
      await _frame(tester);

      // النقر على الصنف يفتح Sheet التفاصيل بأزراره الفرعية السبعة.
      await tester.tap(find.byKey(const ValueKey('item-card-IT-1')));
      await _frame(tester);
      expect(find.text('بطاقة الكلفة'), findsOneWidget);
      expect(find.text('حركة المادة'), findsOneWidget);
      expect(find.text('جرد / موازين'), findsOneWidget);
      expect(find.text('طباعة باركود'), findsOneWidget);
      expect(find.text('تصنيف بهامش ربح'), findsOneWidget);

      // الإغلاق بنقر زر الإغلاق بلا أي استثناء رسم.
      await tester.tap(find.byIcon(Icons.close));
      await _frame(tester);
      expect(find.text('بطاقة الكلفة'), findsNothing);
      expect(tester.takeException(), isNull,
          reason: 'نافذة التفاصيل فتحت وأغلقت بلا Overflow');
    });
  });

  group('واجهة 2026 — التقارير على 360×800', () {
    testWidgets('الأقسام مطوية ولا تفيض وفتح تقرير يفتح Sheet بتصديره',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(
        MaterialApp(home: ReportsScreen(state: state)),
      );
      await _frame(tester);

      // ثلاثة أقسام مطوية بتسميات تجارية بلا ملاحظات مطوّرين.
      expect(find.byType(ExpansionTile), findsNWidgets(3));
      expect(find.text('القوائم المالية'), findsOneWidget);
      expect(find.text('الربحية والمصالحة'), findsOneWidget);
      expect(find.text('الضريبة والمراجعة'), findsOneWidget);
      expect(find.text('قائمة الدخل'), findsNothing,
          reason: 'القسم مطوٍّ — أزراره لا تُبنى قبل التوسيع');

      // توسيع القوائم المالية وفتح قائمة الدخل — Sheet بتصدير CSV.
      // pumpAndSettle آمنة هنا: شاشة التقارير بلا مؤشرات لا نهائية.
      await tester.tap(find.text('القوائم المالية'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('قائمة الدخل'));
      await tester.tap(find.text('قائمة الدخل'));
      await tester.pumpAndSettle();
      expect(find.textContaining('صافي الربح'), findsOneWidget);
      expect(find.text('تصدير CSV'), findsOneWidget);
      expect(find.text('مشاركة'), findsOneWidget);

      // الإغلاق نظيف بلا أي استثناء رسم — لا Overflow على 360×800.
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      expect(find.textContaining('صافي الربح'), findsNothing);
      expect(tester.takeException(), isNull,
          reason: 'أقسام التقارير ونوافذها بلا أي Overflow');
    });
  });

  group('واجهة 2026 — الأغطية الموحدة على 360×800', () {
    testWidgets('AppSheet تفتح بمقبض سحب وعنوان وتغلق بلا Overflow',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(
        MaterialApp(home: PosScreen(state: state)),
      );
      await _frame(tester);

      // نافذة درج النقدية — غلاف AppSheet الموحد.
      await tester.tap(find.byKey(const ValueKey('pos-more-menu')));
      await _frame(tester);
      await tester.tap(find.text('فتح درج النقدية'));
      await _frame(tester);
      // عنوان النافذة بالاسم الكامل — عنصر القائمة يحمل 'درج النقدية'
      // أيضاً قبل إغلاقه.
      expect(find.textContaining('أرصدة الصناديق'), findsOneWidget);
      expect(find.text('إغلاق الدرج'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // الإغلاق يزيل النافذة كاملة.
      await tester.tap(find.text('إغلاق الدرج'));
      await _frame(tester);
      expect(find.text('إغلاق الدرج'), findsNothing);
      expect(tester.takeException(), isNull,
          reason: 'الغلاف الموحد مفتوح/مغلق بلا أي Overflow');
    });

    testWidgets('الشاشة الرئيسية: زر الإجراءات السريعة يفتح قائمة واحدة',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      expect(
          find.byKey(const ValueKey('dashboard-quick-actions')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('dashboard-quick-actions')));
      await _frame(tester);
      // العنوان في الترويسة وزر الـ FAB خلف النافذة بنفس النص —
      // معاً findsWidgets.
      expect(find.text('إجراءات سريعة'), findsWidgets);
      expect(find.text('بيع سريع — نقطة البيع'), findsOneWidget);

      // زر الإغلاق يُبحث داخل النافذة حصراً — بطاقة «أول تشغيل» على
      // اللوحة تحمل زر إغلاق (×) خاصاً بها بنفس الأيقونة.
      await tester.tap(find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byIcon(Icons.close),
      ));
      await _frame(tester);
      expect(find.text('بيع سريع — نقطة البيع'), findsNothing);
      expect(tester.takeException(), isNull,
          reason: 'نافذة الإجراءات السريعة بلا أي Overflow');
    });
  });
}
