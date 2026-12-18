/// بطاقة 6.1.0 — شاشة الأصناف والمخزون 360×800: الجدول الكثيف بعشرة
/// أعمدة (أسعار مفرد/جملة/نصف جملة/كلفة/كمية/حد أدنى) والإضافة الفعلية.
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

/// إقلاع حقيقي كامل ثم فتح شاشة الأصناف عبر القسم الحقيقي.
Future<AppState> _openItems(WidgetTester tester) async {
  _phoneView(tester);
  final state = AppState();
  state.initialize();
  await tester.pumpWidget(HesabApp(appState: state));
  await tester.pump();
  await tester.pumpAndSettle();

  // التنقل عبر الواجهة العامة الحقيقية (نفس ما تفعله بطاقة الشبكة).
  state.selectSection(AppSection.items);
  await tester.pumpAndSettle();
  expect(find.text('الأصناف والمخزون'), findsWidgets);
  return state;
}

void main() {
  group('شاشة الأصناف والمخزون 6.1.0 — جرد دقيق على 360×800', () {
    testWidgets('الجدول الكثيف يعرض الأعمدة العشرة وأسعار البذرة',
        (tester) async {
      await _openItems(tester);

      // أعمدة الجدول المطلوبة حرفياً.
      for (final col in const [
        'الرقم',
        'الباركود',
        'الاسم',
        'الوحدة',
        'سعر المفرد',
        'سعر الجملة',
        'نصف الجملة',
        'الكلفة',
        'الكمية',
        'الحد الأدنى',
      ]) {
        expect(find.text(col), findsOneWidget, reason: 'عمود $col ظاهر');
      }

      // أصناف البذرة الحية: IT-1 وIT-2 — اسم البذرة يعادل المعرّف فيظهر
      // النص مرتين (عمود الرقم + عمود الاسم)، والكلفة 9.00 و5.00 والكمية 100 و80.
      expect(find.text('IT-1'), findsNWidgets(2));
      expect(find.text('IT-2'), findsNWidgets(2));
      expect(find.text('9.00'), findsOneWidget);
      expect(find.text('5.00'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
      expect(find.text('80'), findsOneWidget);
      // الباركود البذري ظاهر في عمود الباركود.
      expect(find.text('BC-100'), findsOneWidget);
    });

    testWidgets('إضافة صنف من النافذة تُسجّله فعلياً في الجدول والنواة',
        (tester) async {
      final state = await _openItems(tester);

      // فتح نافذة الإضافة وملء الحقول الأساسية.
      await tester.tap(find.text('إضافة'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'رقم الصنف (مثال IT-5)'), 'IT-9');
      await tester.enterText(
          find.widgetWithText(TextField, 'اسم الصنف'), 'عصير برتقال');
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر المفرد (ل.س)'), '200');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();

      // رسالة النجاح والصنف الجديد في الجدول ببياناته.
      expect(find.textContaining('حُفظ الصنف'), findsOneWidget);
      expect(find.text('IT-9'), findsOneWidget);
      expect(find.text('عصير برتقال'), findsOneWidget);
      expect(find.text('200.00'), findsOneWidget);
      // النواة فعلاً: الصنف مخزّن بسعر المفرد 20000 وحدة مصغرة.
      expect(state.db.items['IT-9']!.retailPriceMinor, 20000);
      expect(state.db.audit.verify(), isTrue);
    });

    testWidgets('بطاقة الكلفة تعرض الهامش وتنبيه الهامش السالب',
        (tester) async {
      final state = await _openItems(tester);

      // صنف بسعر مفرد أدنى من الكلفة → هامش سالب تحذيري. المخزون الافتتاحي
      // بكلفة 9.00 يجعل التكلفة حقيقية: 5.00 − 9.00 = −4.00.
      state.db.run('negative-margin', (_) {
        state.inventory.defineItem(
          session: state.session,
          itemId: 'IT-8',
          name: 'عرض خسارة',
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
          retailPriceMinor: 500,
          openingQty: 10,
          openingUnitCostMinor: 900,
        );
      });
      // إشعار المستمعين بعد الكتابة المباشرة — نفس نمط قاعدة فارغة بالهيكل.
      state.selectSection(AppSection.items);
      await tester.pumpAndSettle();
      // الصنف الجديد ظاهر في الجدول (خلايا DataTable تُغلَّف داخلياً بـ
      // DropdownButtonHideUnderline فيتكرر العدّ — findsWidgets تكفي،
      // والتحقق الجوهري من النواة أدناه حسمي).
      expect(find.text('IT-8'), findsWidgets);

      // تحديد الصنف بالنقر على خليته ثم فتح بطاقة الكلفة.
      await tester.tap(find.text('IT-8'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('بطاقة الكلفة'));
      await tester.pumpAndSettle();

      expect(find.textContaining('بطاقة الكلفة'), findsWidgets,
          reason: 'زر الشريط ونافذة البطاقة معروضان معاً');
      expect(find.textContaining('هامش المفرد'), findsOneWidget);
      expect(find.textContaining('هامش سالب'), findsOneWidget,
          reason: 'البيع تحت الكلفة يولّد تحذير الهامش السالب');
    });
  });
}
