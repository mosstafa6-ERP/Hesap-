/// الطبقة 1 — حياة الأزرار الحرجة وتفاعلها الفعلي
/// (No Dead Buttons).
///
/// لكل زر حرج: نقر حقيقي ثم ضخ محدود (بلا pumpAndSettle لانهائي مع
/// المؤشرات الدوّارة) ثم تحقق من تغيّر فعلي: فتح نافذة/Sheet/Dialog، أو
/// SnackBar نجاح، أو تغيّر حالة في النواة (سلة/فاتورة/شكل). الأزرار
/// المالية تفتح خطوة تأكيد قبل الكتابة (نافذة الدفع ونافذة المسير).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/screens/hr_screen.dart';
import 'package:hesab_app/screens/invoices_screen.dart';
import 'package:hesab_app/screens/items_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hesab_app/screens/purchases_screen.dart';
import 'package:hesab_app/screens/settings_screen.dart';

import 'fixtures/test_harness.dart';

const Size kPhonePhysical = Size(360, 800);
const double kPhoneDpr = 1.0;

void main() {
  final h = TestHarness();

  /// ضخ الشاشة على الهاتف المرجعي.
  Future<void> pumpScreen(
      WidgetTester tester, Widget Function(AppState) build) async {
    tester.view.physicalSize = kPhonePhysical;
    tester.view.devicePixelRatio = kPhoneDpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await h.setUpForWidgets(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AnimatedBuilder(
          animation: h.state,
          builder: (_, __) => build(h.state),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('الأزرار الحرجة تستجيب فعلياً — تغيّر ظاهر بعد كل نقرة', () {
    testWidgets('لوحة القيادة: زر «المزيد/الأقسام» يفتح نافذة جميع الأقسام',
        (tester) async {
      await pumpScreen(
          tester,
          (s) => DashboardScreen(
              state: s, onOpenPos: () {}, onOpenSection: (_) {}));
      final scroller = find.byType(SingleChildScrollView).first;
      await tester.drag(scroller, const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.ensureVisible(
          find.byKey(const ValueKey('dashboard-all-sections')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const ValueKey('dashboard-all-sections')),
          warnIfMissed: false);
      await tester.pumpAndSettle(
        const Duration(milliseconds: 100),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 3),
      );
      expect(find.text('جميع الأقسام'), findsOneWidget,
          reason: 'النقر فتح نافذة الأقسام فعلياً');
      expect(tester.takeException(), isNull);
    });

    testWidgets('نقطة البيع: إضافة بالباركود تدخل السلة فعلياً',
        (tester) async {
      await pumpScreen(tester, (s) => PosScreen(state: s));
      // باركود مسجل من الأرضية التجريبية BC-D1 → الصنف IT-D1.
      await tester.enterText(find.byType(TextField).first, 'BC-D1');
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      // السلة تغيّرت فعلياً: اسم الصنف ظاهر فيها والرسالة العربية تؤكد.
      expect(find.textContaining('صنف تجريبي 1'), findsWidgets,
          reason: 'الصنف دخل السلة بعد النقر — الزر حي');
      expect(find.textContaining('أُضيف «صنف تجريبي 1» إلى السلة'),
          findsWidgets,
          reason: 'الرسالة العربية تؤكد الإضافة');
      expect(tester.takeException(), isNull);
    });

    testWidgets('نقطة البيع: «تنفيذ البيع» بفارغة يرفض برسالة عربية',
        (tester) async {
      await pumpScreen(tester, (s) => PosScreen(state: s));
      final checkout = find.byKey(const ValueKey('pos-checkout'));
      await tester.ensureVisible(checkout);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(checkout, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      // لا نافذة دفع على سلة فارغة — رسالة عربية واضحة بدل أي تجميد.
      expect(find.textContaining('السلة فارغة'), findsWidgets,
          reason: 'الزر استجاب برفض عربي على السلة الفارغة');
      expect(tester.takeException(), isNull);
    });

    testWidgets('الفواتير: «إضافة فاتورة» يفتح نافذة الإنشاء الحية',
        (tester) async {
      await pumpScreen(tester, (s) => InvoicesScreen(state: s));
      await tester.tap(find.byKey(const ValueKey('add-invoice-empty')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('إضافة فاتورة جديدة'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الأصناف: بطاقة الصنف تفتح نافذة التفاصيل بأزرارها',
        (tester) async {
      await pumpScreen(tester, (s) => ItemsScreen(state: s));
      await tester.tap(find.byKey(const ValueKey('item-card-IT-D1')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('طباعة باركود'), findsOneWidget,
          reason: 'نافذة التفاصيل فُتحت بأزرارها الفرعية');
      expect(tester.takeException(), isNull);
    });

    testWidgets('المشتريات: زر الشراء المباشر يفتح نموذج التسجيل',
        (tester) async {
      await pumpScreen(tester, (s) => PurchasesScreen(state: s));
      final tab = find.text('الشراء المباشر');
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      // انتقال TabBarView يلف المحتوى بـ IgnorePointer لحظة الانتقال.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byKey(const ValueKey('dp-new-fab')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('تكلفة الوحدة'), findsOneWidget,
          reason: 'نموذج تسجيل الشراء المباشر فُتح فعلياً');
      expect(tester.takeException(), isNull);
    });

    testWidgets('الموارد البشرية: «تسجيل موظف» يفتح النموذج الشامل',
        (tester) async {
      await pumpScreen(tester, (s) => HrScreen(state: s));
      await tester.tap(find.byKey(const ValueKey('hr-add-employee')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('hr-form-name')), findsOneWidget);
      expect(find.byKey(const ValueKey('hr-form-salary')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الإعدادات: «تحديث سعر الصرف» يفتح نافذة التحديث',
        (tester) async {
      await pumpScreen(tester, (s) => SettingsScreen(state: s));
      final button = find.byKey(const ValueKey('fx-update-button'));
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(button, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('تحديث سعر الصرف دولار → ليرة'), findsOneWidget,
          reason: 'نافذة تحديث سعر الصرف فُتحت فعلياً');
      expect(tester.takeException(), isNull);
    });
  });

  group('العمليات المالية — خطوة تأكيد قبل أي كتابة', () {
    testWidgets('نافذة الدفع تفتح فوق سلة فيها صنف قبل التنفيذ الفعلي',
        (tester) async {
      await pumpScreen(tester, (s) => PosScreen(state: s));
      final invoicesBefore = h.state.db.salesInvoices.length;
      await tester.enterText(find.byType(TextField).first, 'BC-D1');
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      final checkout = find.byKey(const ValueKey('pos-checkout'));
      await tester.ensureVisible(checkout);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(checkout, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      // نافذة الدفع مفتوحة والفاتورة لم تُكتب بعد — تأكيد قبل الكتابة.
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget);
      expect(h.state.db.salesInvoices.length, invoicesBefore,
          reason: 'فتح نافذة الدفع لا يكتب فاتورة — التأكيد أولاً');
      expect(tester.takeException(), isNull);
    });

    testWidgets('نافذة مسير الرواتب تعرض المعاينة قبل التنفيذ',
        (tester) async {
      await pumpScreen(tester, (s) => HrScreen(state: s));
      await tester.tap(find.byKey(const ValueKey('hr-payroll-open')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('المعاينة قبل التنفيذ'), findsOneWidget,
          reason: 'المعاينة تُعرض قبل أي تنفيذ — بلا كتابة مباشرة');
      expect(h.state.db.payrollRuns, isEmpty,
          reason: 'فتح نافذة المسير لا ينفذ شيئاً');
      expect(tester.takeException(), isNull);
    });
  });
}
