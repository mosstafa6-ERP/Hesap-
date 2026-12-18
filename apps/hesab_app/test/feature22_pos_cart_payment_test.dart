/// بطاقة 6.1.0 — نقطة البيع الاحترافية 360×800: الباركود في الأعلى،
/// السلة بستة أعمدة، لوحة الأرقام، ونافذة الدفع متعددة الطرق.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/main.dart';
import 'package:hisab_core/hisab_core.dart';

/// إقلاع حقيقي كامل ثم فتح نقطة البيع على هاتف 360×800.
Future<AppState> _openPos(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final state = AppState();
  state.initialize();
  await tester.pumpWidget(HesabApp(appState: state));
  await tester.pump();
  await tester.pumpAndSettle();

  // سعر مفرد معيّن للصنف البذري حتى يكون الإجمالي محسوباً بدقة.
  state.db.run('seed-price', (_) {
    state.inventory.defineItem(
      session: state.session,
      itemId: 'IT-1',
      name: 'صنف البذرة الأول',
      currency: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: DateTime.now().toUtc(),
      retailPriceMinor: 15000, // 150.00 ل.س
    );
  });
  await tester.pumpAndSettle();

  // فتح نقطة البيع من زر البداية السريع في اللوحة.
  await tester.scrollUntilVisible(
    find.text('نقطة البيع'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.text('نقطة البيع'));
  await tester.pumpAndSettle();
  expect(find.text('باركود الصنف (امسح بالقارئ أو اكتب ثم Enter)'), findsOneWidget);
  return state;
}

void main() {
  group('نقطة البيع الاحترافية 6.1.0 — باركود وسلة ودفع متعدد على 360×800',
      () {
    testWidgets('الباركود في الأعلى يضيف للسلة ويحسب الإجمالي فوراً',
        (tester) async {
      final state = await _openPos(tester);

      // مسح الباركود البذري BC-100 → سطر IT-1 في السلة.
      await tester.enterText(
        find.widgetWithText(TextField, 'باركود الصنف (امسح بالقارئ أو اكتب ثم Enter)'),
        'BC-100',
      );
      await tester.tap(find.byTooltip('إضافة بالباركود'));
      await tester.pumpAndSettle();

      // السلة تعرض الصنف والوحدة والكمية والسعر والإجمالي.
      expect(find.textContaining('IT-1'), findsWidgets);
      expect(find.text('الإجمالي:'), findsOneWidget);
      // 1 × 150.00 = 150.00.
      expect(find.text('150.00'), findsWidgets);
      // رصيد الصندوق لم يتغير بعد — لم يُنفَّذ بيع بعد.
      expect(state.db.cashRegisters['R-SYP']!.balanceMinor, 500000000);
    });

    testWidgets('لوحة الأرقام تعدّل الكمية والسعر للسطر المحدد',
        (tester) async {
      await _openPos(tester);

      await tester.enterText(
        find.widgetWithText(TextField, 'باركود الصنف (امسح بالقارئ أو اكتب ثم Enter)'),
        'BC-100',
      );
      await tester.tap(find.byTooltip('إضافة بالباركود'));
      await tester.pumpAndSettle();

      // تحديد سطر السلة تحديداً (وليس حقل البيع اليدوي الذي يحمل IT-1 في
      // عنوانه) — مع تمريره لنطاق الرؤية أولاً لأنه أسفل زر التنفيذ.
      final rowFinder = find.textContaining('IT-1 — صنف البذرة الأول');
      await tester.scrollUntilVisible(
        rowFinder,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();

      // لوحة الأرقام أسفل السلة — تُمرَّر للرؤية ثم يُدخل «2» بوضع الكمية:
      // الكمية 12 (إلحاق) والإجمالي 1800.00 (12 × 150.00) لحظياً.
      final digitFinder = find.widgetWithText(OutlinedButton, '2');
      await tester.scrollUntilVisible(
        digitFinder,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(digitFinder);
      await tester.pumpAndSettle();

      expect(find.text('1800.00'), findsWidgets,
          reason: 'الإجمالي تحدّث لحظياً بعد إدخال لوحة الأرقام');
    });

    testWidgets('نافذة الدفع: نقدي كامل يبيع السلة ويحصّل الصندوق',
        (tester) async {
      final state = await _openPos(tester);

      await tester.enterText(
        find.widgetWithText(TextField, 'باركود الصنف (امسح بالقارئ أو اكتب ثم Enter)'),
        'BC-100',
      );
      await tester.tap(find.byTooltip('إضافة بالباركود'));
      await tester.pumpAndSettle();

      // زر «بيع/دفع» يفتح نافذة الدفع متعددة الطرق.
      await tester.tap(find.text('بيع/دفع'));
      await tester.pumpAndSettle();
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget);
      expect(find.textContaining('الإجمالي: 150.00'), findsOneWidget);

      // تأكيد الدفع النقدي → بيع فعلي حقيقي عبر النواة.
      await tester.tap(find.text('تأكيد الدفع'));
      await tester.pumpAndSettle();

      expect(find.textContaining('تم البيع'), findsOneWidget);
      expect(state.db.cashRegisters['R-SYP']!.balanceMinor, 500000000 + 15000);
      expect(state.db.salesInvoices, isNotEmpty);
      expect(state.db.salesInvoices.values.first.status, SalesInvoiceStatus.paid);
      // السلة فُرِّغت بعد النجاح.
      expect(find.text('الإجمالي:'), findsNothing);
      // سلسلة التدقيق سليمة.
      expect(state.db.audit.verify(), isTrue);
    });

    testWidgets('نافذة الدفع: الآجل يتطلب عميلاً ويرفض بلا عملاء برسالة واضحة',
        (tester) async {
      final state = await _openPos(tester);

      await tester.enterText(
        find.widgetWithText(TextField, 'باركود الصنف (امسح بالقارئ أو اكتب ثم Enter)'),
        'BC-100',
      );
      await tester.tap(find.byTooltip('إضافة بالباركود'));
      await tester.pumpAndSettle();

      // زر «آجل» يفتح نافذة الدفع بوضع الآجل.
      await tester.scrollUntilVisible(
        find.text('آجل'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('آجل'));
      await tester.pumpAndSettle();
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget);
      // لا عملاء مسجلين في البذرة — رسالة التوجيه ظاهرة.
      expect(find.textContaining('لا عملاء مسجلين'), findsOneWidget);

      // التأكيد يرفض برسالة عربية من طبقة التحقق (السلة تبقى).
      // الرسالة في سطر التغذية الراجعة وفي SnackBar معاً — findsWidgets.
      await tester.tap(find.text('تأكيد الدفع'));
      await tester.pumpAndSettle();
      expect(find.textContaining('البيع الآجل يتطلب اختيار العميل'), findsWidgets);
      expect(state.db.salesInvoices, isEmpty);
    });

    testWidgets('الأزرار السريعة الثمانية ظاهرة على الهاتف', (tester) async {
      await _openPos(tester);

      for (final action in const [
        'بيع/دفع',
        'تعليق الفاتورة',
        'مرتجع',
        'سند قبض',
        'سند صرف',
        'فتح درج النقدية',
        'آجل',
        'بطاقة/بنك',
      ]) {
        expect(find.text(action), findsOneWidget, reason: 'زر $action ظاهر');
      }
    });
  });
}
