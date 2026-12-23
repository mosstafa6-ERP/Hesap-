/// بوابة واجهة 7.3.0+77 — إتاحة التنفيذ والعمليات الحرجة (اختبارات إلزامية).
///
/// تُكمل الاختبارات القائمة بلا أي حذف:
/// 1. الأزرار التنفيذية الثلاثة («تنفيذ البيع» و«اعتماد وتشغيل المسير»
///    و«صرف السلفة») تظهر SemanticsFlag.isEnabled=false أثناء نافذة
///    التنفيذ فعلياً — onPressed=null في الواجهة ومعناه في السيمانتكس.
/// 2. أزرار العمليات الحرجة تفتح AppConfirmDialog قبل أي كتابة:
///    الحذف المنطقي للصنف، إقفال الفترة، تحصيل الفاتورة الآجلة، عكس
///    المستند — الإلغاء لا يكتب شيئاً والقبول يكتب مرة واحدة بالضبط.
/// 3. بوابة أرباح الكاشير (Red Team): جلسة كاشير لا ترى «أرباح اليوم»
///    ولا «أرصدة الصناديق» في لوحة القيادة، والمدير يراهما.
/// 4. شارة الهامش السالب تظهر في سلة نقطة البيع وبطاقة الصنف (S4).
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/accounts_screen.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/screens/hr_screen.dart';
import 'package:hesab_app/screens/invoices_screen.dart';
import 'package:hesab_app/screens/items_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/fake_services.dart';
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

  /// قراءة بيانات السيمانتكس لعقدة مفتاحها المعطى.
  SemanticsData semanticsOf(WidgetTester tester, String key) =>
      tester.getSemantics(find.byKey(ValueKey<String>(key)).first)
          .getSemanticsData();

  group('أزرار التنفيذ معطلة فعلياً أثناء التنفيذ — isEnabled=false', () {
    testWidgets('تنفيذ البيع: السيمانتكس تعطّل خلال النافذة ثم النافذة تفتح',
        (tester) async {
      await pumpScreen(tester, (s) => PosScreen(state: s));
      await tester.enterText(find.byType(TextField).first, 'BC-D1');
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      final checkout = find.byKey(const ValueKey('pos-checkout'));
      await tester.ensureVisible(checkout);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(checkout, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));

      // الواجهة: الزر معطل فعلياً.
      final button =
          tester.widget<FilledButton>(find.byKey(const ValueKey('pos-checkout')));
      expect(button.onPressed, isNull,
          reason: 'تنفيذ البيع معطل أثناء نافذة التنفيذ');
      // السيمانتكس: isEnabled=false — القارئ يعلن العطل لا النشاط.
      final data = semanticsOf(tester, 'pos-checkout');
      expect(data.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
      expect(data.hasFlag(SemanticsFlag.isEnabled), isFalse,
          reason: 'SemanticsFlag.isEnabled=false أثناء التنفيذ');

      await tester.pumpAndSettle();
      expect(find.text('الدفع — نقدي + شبكة + آجل'), findsOneWidget,
          reason: 'بعد النافذة تُفتح نافذة الدفع مرة واحدة');
      expect(h.state.db.salesInvoices.length, 0,
          reason: 'فتح النافذة لا يكتب فاتورة');
    });

    testWidgets('اعتماد وتشغيل المسير: السيمانتكس تعطّل ثم المسير ينفذ مرة',
        (tester) async {
      await pumpScreen(tester, (s) => HrScreen(state: s));
      await tester.tap(find.byKey(const ValueKey('hr-payroll-open')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.db.payrollRuns, isEmpty);

      await tester.tap(find.byKey(const ValueKey('hr-payroll-run')),
          warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));

      final button =
          tester.widget<FilledButton>(find.byKey(const ValueKey('hr-payroll-run')));
      expect(button.onPressed, isNull,
          reason: 'اعتماد المسير معطل أثناء نافذة التنفيذ');
      final data = semanticsOf(tester, 'hr-payroll-run');
      expect(data.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
      expect(data.hasFlag(SemanticsFlag.isEnabled), isFalse,
          reason: 'SemanticsFlag.isEnabled=false أثناء تنفيذ المسير');

      await tester.pumpAndSettle();
      expect(h.state.db.payrollRuns.length, 1,
          reason: 'المسير نُفّذ مرة واحدة حصراً بعد النافذة');
      trialBalanceOf(h.state).assertBalanced();
    });

    testWidgets('صرف السلفة: السيمانتكس تعطّل ثم السلفة تُصرف مرة واحدة',
        (tester) async {
      await pumpScreen(tester, (s) => HrScreen(state: s));
      final employeeId = h.state.employees.first.id;
      expect(h.state.db.advances, isEmpty, reason: 'بلا سلف سابقة');
      await tester.tap(find.byKey(ValueKey<String>('hr-adv-$employeeId')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.enterText(
          find.byKey(const ValueKey('hr-adv-amount')), '1500');
      await tester.pump(const Duration(milliseconds: 120));

      await tester.tap(find.byKey(const ValueKey('hr-adv-submit')),
          warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));

      final button =
          tester.widget<FilledButton>(find.byKey(const ValueKey('hr-adv-submit')));
      expect(button.onPressed, isNull,
          reason: 'صرف السلفة معطل أثناء نافذة التنفيذ');
      final data = semanticsOf(tester, 'hr-adv-submit');
      expect(data.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
      expect(data.hasFlag(SemanticsFlag.isEnabled), isFalse,
          reason: 'SemanticsFlag.isEnabled=false أثناء صرف السلفة');

      await tester.pumpAndSettle();
      expect(h.state.db.advances.length, 1,
          reason: 'السلفة صُرفت مرة واحدة حصراً بعد النافذة');
      expect(h.advanceOutstandingOf(employeeId), 150000);
      trialBalanceOf(h.state).assertBalanced();
    });
  });

  group('العمليات الحرجة تفتح AppConfirmDialog قبل الكتابة', () {
    testWidgets('حذف الصنف المنطقي: إلغاء يبقيه نشطاً والقبول يعطّل البيع',
        (tester) async {
      await pumpScreen(tester, (s) => ItemsScreen(state: s));
      Future<void> openDeleteDialog() async {
        await tester.tap(find.byKey(const ValueKey('item-card-IT-D1')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byKey(const ValueKey('item-action-delete')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
      }

      await openDeleteDialog();
      expect(find.text('حذف منطقي للصنف'), findsOneWidget,
          reason: 'حوار التأكيد فُتح قبل أي كتابة');
      expect(h.state.db.items['IT-D1']!.isDeleted, isFalse,
          reason: 'فتح الحوار لا يعطّل شيئاً');

      // الإلغاء: لا كتابة إطلاقاً.
      await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.db.items['IT-D1']!.isDeleted, isFalse,
          reason: 'الإلغاء لا يكتب شيئاً');

      // القبول: الحذف المنطقي مرة واحدة.
      await openDeleteDialog();
      await tester.tap(find.byKey(const ValueKey('confirm-accept')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.db.items['IT-D1']!.isDeleted, isTrue,
          reason: 'القبول نفّذ الحذف المنطقي بالضبط');
      h.expectAuditVerified();
    });

    testWidgets('إقفال الفترة: إلغاء يبقيها مفتوحة والقبول يغلقها بقيد متوازن',
        (tester) async {
      await pumpScreen(tester, (s) => AccountsScreen(state: s));
      // حركة يناير أولاً — الإقفال على فترة بلا إيراد/مصروف مرفوض سلوكاً
      // موثقاً («لا حركة نتيجة للفترة»).
      h.state.runOp('setup-jan-sale', () {
        h.state.sales.sellCash(
          session: demoManagerSession(),
          items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.utc(2026, 1, 15),
        );
        return 'بيع يناير للتجهيز';
      });
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      // الانتقال إلى تبويب إقفال الفترة.
      await tester.tap(find.text('إقفال الفترة').first);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));

      Future<void> tapCloseButton() async {
        final button = find.ancestor(
          of: find.text('إقفال الفترة').last,
          matching: find.byType(FilledButton),
        );
        await tester.ensureVisible(button.first);
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(button.first, warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
      }

      await tester.enterText(find.byType(TextField).first, '2026-01');
      await tester.pump(const Duration(milliseconds: 120));
      expect(h.state.periods.closedPeriods, isEmpty);

      await tapCloseButton();
      expect(find.text('إقفال الفترة 2026-01'), findsOneWidget,
          reason: 'حوار تأكيد الإقفال فُتح قبل أي كتابة');
      expect(find.byKey(const ValueKey('confirm-accept')), findsOneWidget);

      // الإلغاء: الفترة تبقى مفتوحة.
      await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.periods.closedPeriods, isEmpty,
          reason: 'الإلغاء لا يقفل الفترة');

      // القبول: قيد إقفال متوازن والفترة مقفلة.
      await tapCloseButton();
      await tester.tap(find.byKey(const ValueKey('confirm-accept')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.periods.closedPeriods, contains('2026-01'));
      expect(
        h.state.db.journalEntries.any((e) => e.docType == 'period-close'),
        isTrue,
        reason: 'قيد الإقفال المتوازن رُحِّل فعلاً',
      );
      trialBalanceOf(h.state).assertBalanced();
    });

    testWidgets('تحصيل فاتورة آجلة: إلغاء يبقي الذمة والقبول يحصّل مرة',
        (tester) async {
      await pumpScreen(tester, (s) => InvoicesScreen(state: s));
      // فاتورة آجلة عبر الخدمة داخل runOp — ليُشعَر AnimatedBuilder فتظهر البطاقة.
      final manager = demoManagerSession();
      late final SalesInvoiceState invoice;
      h.state.runOp('setup-credit-invoice', () {
        invoice = h.state.sales.sellCredit(
          session: manager,
          items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 2500)],
          customerId: h.state.customers.first.id,
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'فاتورة الآجل للتجهيز';
      });
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      final sypBefore = h.registerBalance('R-SYP');

      Future<void> openSettleConfirm() async {
        await tester.tap(
            find.byKey(ValueKey<String>('settle-${invoice.id}')),
            warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.text('صندوق الليرة (SYP)'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
      }

      await openSettleConfirm();
      expect(find.textContaining('تأكيد تحصيل الفاتورة'), findsOneWidget,
          reason: 'حوار التأكيد الموحد فُتح قبل أي كتابة');
      expect(h.state.db.salesInvoices[invoice.id]!.status,
          SalesInvoiceStatus.credit);
      expect(h.registerBalance('R-SYP'), sypBefore,
          reason: 'فتح الحوار لا يحرك صندوقاً');

      // الإلغاء: لا تحصيل ولا مال تحرك.
      await tester.tap(find.byKey(const ValueKey('confirm-cancel')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.db.salesInvoices[invoice.id]!.status,
          SalesInvoiceStatus.credit);
      expect(h.registerBalance('R-SYP'), sypBefore);

      // القبول: تحصيل واحد بالدقة الحرفية.
      await openSettleConfirm();
      await tester.tap(find.byKey(const ValueKey('confirm-accept')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.db.salesInvoices[invoice.id]!.status,
          SalesInvoiceStatus.paid);
      expect(h.registerBalance('R-SYP'), sypBefore + invoice.totalMinor);
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });

    testWidgets('عكس المستند: سبب إلزامي وإلغاء بلا أثر والقبول ينشئ عكسياً',
        (tester) async {
      await pumpScreen(tester, (s) => InvoicesScreen(state: s));
      final manager = demoManagerSession();
      late final SalesInvoiceState invoice;
      h.state.runOp('setup-cash-invoice', () {
        invoice = h.state.sales.sellCash(
          session: manager,
          items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 3000)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'فاتورة النقد للتجهيز';
      });
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      final entriesBefore = h.state.db.journalEntries.length;
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);

      /// فتح تفاصيل الفاتورة ثم نافذة العكس — من شاشة الفواتير الصافية
      /// حصراً، مع إغلاق كل النوافذ بين المحاولات فلا غموض في النقر.
      Future<void> openReverseSheet() async {
        await tester.tap(find.textContaining('${invoice.id} — ').first,
            warnIfMissed: false);
        await tester.pumpAndSettle(
          const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 3),
        );
        await tester.ensureVisible(
            find.byKey(const ValueKey('reverse-btn')));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.tap(find.byKey(const ValueKey('reverse-btn')),
            warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
      }

      /// إغلاق النوافذ المفتوحة كلها حتى العودة لشاشة الفواتير.
      Future<void> closeAllSheets() async {
        while (nav.canPop()) {
          await nav.maybePop();
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      await openReverseSheet();
      expect(find.textContaining('عكس المستند'), findsWidgets,
          reason: 'نافذة العكس بسبب إلزامي فُتحت قبل أي كتابة');

      // الإلغاء: لا مستند عكسي ولا قيد جديد.
      await tester.tap(find.text('إلغاء').last);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await closeAllSheets();
      expect(h.state.db.reversalDocs, isEmpty,
          reason: 'الإلغاء لا ينشئ عكساً');
      expect(h.state.db.journalEntries.length, entriesBefore);

      // سبب فارغ مرفوض ثم قبول بسبب: عكس واحد بقيد معكوس متوازن.
      await openReverseSheet();
      await tester.tap(find.byKey(const ValueKey('reverse-confirm')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.db.reversalDocs, isEmpty,
          reason: 'السبب الفارغ مرفوض — لا عكس بلا سبب');
      await tester.enterText(
          find.byKey(const ValueKey('reverse-reason')), 'خطأ في التسعير');
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byKey(const ValueKey('reverse-confirm')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(h.state.db.reversalDocs.length, 1,
          reason: 'مستند عكسي واحد مرتبط بالأصل');
      expect(h.state.reversals.isReversed(invoice.id), isTrue);
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });

  group('بوابة أرباح الكاشير — Red Team على لوحة القيادة', () {
    testWidgets('جلسة الكاشير بلا «أرباح اليوم» ولا «أرصدة الصناديق»',
        (tester) async {
      await pumpScreen(tester, (s) => DashboardScreen(
          state: s, onOpenPos: () {}, onOpenSection: (_) {}));
      h.state.switchRole(Role.cashier);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('أرباح اليوم'), findsNothing,
          reason: 'الكاشير لا يرى مؤشر الأرباح إطلاقاً');
      expect(find.text('أرصدة الصناديق'), findsNothing,
          reason: 'الكاشير لا يرى أرصدة الصناديق');
      expect(find.text('بيع سريع'), findsOneWidget,
          reason: 'لوحة الكاشير تظل حية بأدوات بيعها');

      h.state.switchRole(Role.manager);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('أرباح اليوم'), findsOneWidget,
          reason: 'المدير وحده يرى أرباح اليوم');
    });
  });

  group('شارة الهامش السالب — نقطة البيع وبطاقة الصنف (S4)', () {
    testWidgets('سلة نقطة البيع تعرض شارة الهامش السالب لحظة الإدخال',
        (tester) async {
      await pumpScreen(tester, (s) => PosScreen(state: s));
      final manager = demoManagerSession();
      // صنف السيناريو: تكلفة 15,000 وسعر ثابت 12,000 → هامش سالب
      // — داخل runOp ليُشعَر AnimatedBuilder فتتحدث الشاشة.
      h.state.runOp('setup-neg-item', () {
        h.state.directPurchase.createDirectPurchase(
          session: manager,
          supplierId: kDemoSupplierId,
          items: const [(itemId: 'IT-NEG', qty: 5, unitCostMinor: 1500000)],
          currencyCode: 'SYP',
          paymentMode: DirectPurchasePaymentMode.credit,
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        h.state.inventory.defineItem(
          session: manager,
          itemId: 'IT-NEG',
          name: 'صنف الهامش السالب',
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
          unit: 'قطعة',
          retailPriceMinor: 1200000,
          isFixedPrice: true,
          fixedSellingPriceMinor: 1200000,
          docRef: 's4-ui',
        );
        h.state.transfers.registerBarcode(
          session: manager,
          barcode: 'BC-NEG',
          itemId: 'IT-NEG',
          at: DateTime.now().toUtc(),
        );
        return 'صنف الهامش السالب للتجهيز';
      });
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.enterText(find.byType(TextField).first, 'BC-NEG');
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('pos-margin-IT-NEG')), findsOneWidget,
          reason: 'شارة الهامش السالب ظاهرة في سلة نقطة البيع');
      expect(find.textContaining('هامش سالب'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('بطاقة الصنف تعرض تنبيه الهامش السالب', (tester) async {
      await pumpScreen(tester, (s) => ItemsScreen(state: s));
      final manager = demoManagerSession();
      h.state.runOp('setup-neg-item', () {
        h.state.directPurchase.createDirectPurchase(
          session: manager,
          supplierId: kDemoSupplierId,
          items: const [(itemId: 'IT-NEG', qty: 5, unitCostMinor: 1500000)],
          currencyCode: 'SYP',
          paymentMode: DirectPurchasePaymentMode.credit,
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        h.state.inventory.defineItem(
          session: manager,
          itemId: 'IT-NEG',
          name: 'صنف الهامش السالب',
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
          unit: 'قطعة',
          retailPriceMinor: 1200000,
          isFixedPrice: true,
          fixedSellingPriceMinor: 1200000,
          docRef: 's4-card',
        );
        return 'صنف الهامش السالب للتجهيز';
      });
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.ensureVisible(find.byKey(const ValueKey('item-card-IT-NEG')));
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tap(find.byKey(const ValueKey('item-card-IT-NEG')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      // بطاقة الكلفة من قائمة إجراءات الصنف — موضع تنبيه الهامش السالب.
      await tester.tap(find.byKey(const ValueKey('item-action-cost')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('بطاقة الكلفة — صنف الهامش السالب'), findsOneWidget,
          reason: 'بطاقة الكلفة فُتحت للصنف');
      expect(find.text('تنبيه: البيع بسعر المفرد أدنى من الكلفة — هامش سالب!'),
          findsOneWidget,
          reason: 'بطاقة الصنف تعرض تنبيه الهامش السالب صراحة');
      expect(tester.takeException(), isNull);
    });
  });
}
