/// الطبقة 1 — حماية النقر المزدوج على العمليات الحساسة
/// (Double-Tap Guard).
///
/// نقرة مزدوجة سريعة على زر عملية مالية حساسة لا تنفّذ العملية مرتين:
/// فاتورة الإنشاء، تسجيل الشراء المباشر، تشغيل مسير الرواتب، وفتح نافذة
/// الدفع من نقطة البيع. الحماية مثبتة من مستويين:
/// • الواجهة: النقرتان لا تُنتجان مستندين اثنين ولا نوافذ متراكبة.
/// • النواة: منع التكرار في الخدمة يرفض الثانية برسالة عربية
///   («صادر مسبقاً» / «مسددة سابقاً») — والتراجع الذري يحفظ العدّادات.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/hr_screen.dart';
import 'package:hesab_app/screens/invoices_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hesab_app/screens/purchases_screen.dart';

import 'fixtures/test_harness.dart';

const Size kPhonePhysical = Size(360, 800);
const double kPhoneDpr = 1.0;

void main() {
  final h = TestHarness();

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

  /// نقرتان متتاليتان سريعتان على الهدف نفسه — محاكاة اليد المرتجفة.
  Future<void> doubleTap(
      WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tap(target, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(target, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('نقرة مزدوجة على العمليات الحساسة — تنفيذ واحد حصراً', () {
    testWidgets('إنشاء الفاتورة: نقرتان مزدوجتان تنشئان فاتورة واحدة',
        (tester) async {
      await pumpScreen(tester, (s) => InvoicesScreen(state: s));
      final balanceBefore = h.registerBalance('R-SYP');

      await tester.tap(find.byKey(const ValueKey('add-invoice-empty')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const ValueKey('pick-item')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.textContaining('IT-D1').last);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(find.byKey(const ValueKey('line-price')), '150');
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byKey(const ValueKey('add-line')));
      await tester.pump(const Duration(milliseconds: 200));

      await doubleTap(tester, find.byKey(const ValueKey('create-invoice')));

      // فاتورة واحدة حصراً والتحصيل مرة واحدة بالدقة الحرفية.
      expect(h.state.db.salesInvoices.length, 1,
          reason: 'النقر المزدوج أنشأ فاتورة واحدة لا اثنتين');
      final invoice = h.state.db.salesInvoices.values.single;
      expect(invoice.totalMinor, 15000);
      expect(h.registerBalance('R-SYP'), balanceBefore + 15000,
          reason: 'التحصيل الفوري تم مرة واحدة حصراً');
      expect(tester.takeException(), isNull);
    });

    testWidgets('تسجيل الشراء المباشر: نقرتان مزدوجتان تسجّلان فاتورة واحدة',
        (tester) async {
      await pumpScreen(tester, (s) => PurchasesScreen(state: s));
      final balanceBefore = h.registerBalance('R-SYP');

      final tab = find.text('الشراء المباشر');
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byKey(const ValueKey('dp-new-fab')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(
          find.widgetWithText(TextField, 'تكلفة الوحدة'), '5000');
      await tester.pump(const Duration(milliseconds: 120));

      await doubleTap(tester, find.byKey(const ValueKey('dp-submit')));

      // فاتورة شراء مباشر واحدة حصراً والصندوق خُصم مرة واحدة.
      // تكلفة الوحدة المدخلة «5000» نصاً = 500000 وحدة مصغرة × كمية افتراضية 10.
      expect(h.state.db.directPurchaseInvoices.length, 1,
          reason: 'النقر المزدوج سجّل فاتورة شراء مباشر واحدة');
      final dp = h.state.db.directPurchaseInvoices.values.single;
      expect(dp.totalMinor, 5000000);
      expect(h.registerBalance('R-SYP'), balanceBefore - 5000000);
      expect(tester.takeException(), isNull);
    });

    testWidgets('تشغيل مسير الرواتب: نقرتان مزدوجتان تصرفان مسيراً واحداً',
        (tester) async {
      await pumpScreen(tester, (s) => HrScreen(state: s));
      final balanceBefore = h.registerBalance('R-SYP');

      await tester.tap(find.byKey(const ValueKey('hr-payroll-open')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      await doubleTap(tester, find.byKey(const ValueKey('hr-payroll-run')));

      // مسير واحد لكل موظف في الشهر — منع التكرار يرفض الثانية.
      expect(h.state.db.payrollRuns.length, 1,
          reason: 'النقر المزدوج صرف مسيراً واحداً للموظف الواحد');
      expect(h.state.db.payrollBatches.length, 1);
      final run = h.state.db.payrollRuns.values.single;
      expect(run.cashPaidMinor, 2000000); // صافي الموظف التجريبي كاملاً
      expect(h.registerBalance('R-SYP'), balanceBefore - 2000000);
      expect(tester.takeException(), isNull);
    });

    testWidgets('تأكيد الدفع: نقرتان مزدوجتان تنفّذان البيع مرة واحدة',
        (tester) async {
      await pumpScreen(tester, (s) => PosScreen(state: s));
      final balanceBefore = h.registerBalance('R-SYP');
      // سلة بصنف واحد أولاً.
      await tester.enterText(find.byType(TextField).first, 'BC-D1');
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      // فتح نافذة الدفع بنقرة واحدة.
      final checkout = find.byKey(const ValueKey('pos-checkout'));
      await tester.ensureVisible(checkout);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(checkout, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget);

      // نقرتان مزدوجتان سريعتان على «تأكيد الدفع» — زر التنفيذ الفعلي:
      // البيع ينفّذ مرة واحدة حصراً بلا فاتورة مزدوجة ولا تحصيل مزدوج.
      final confirm = find.ancestor(
        of: find.text('تأكيد الدفع'),
        matching: find.byType(FilledButton),
      );
      await tester.tap(confirm.first, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(confirm.first, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(h.state.db.salesInvoices.length, 1,
          reason: 'النقر المزدوج على التأكيد نفّذ البيع مرة واحدة حصراً');
      final invoice = h.state.db.salesInvoices.values.single;
      expect(h.registerBalance('R-SYP'), balanceBefore + invoice.totalMinor,
          reason: 'التحصيل تم مرة واحدة بالدقة الحرفية');
      expect(tester.takeException(), isNull);
    });
  });
}
