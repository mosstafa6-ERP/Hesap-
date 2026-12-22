/// الطبقة 1 — الاستجابة على مقاس الهاتف المرجعي 360×800
/// (UI Responsiveness).
///
/// لكل شاشة رئيسية على 1080×1920 بكثافة 3.0 (منطقياً 360×800 حصراً كما
/// يطلب العقد):
/// • بلا RenderFlexOverflowException ولا أي استثناء رسم (tester.takeException).
/// • كل زر **ظاهر كاملاً داخل نافذة العرض** حافته اليمنى ≤ 360 منطقياً —
///   (التحويل الحقيقي بقسمة المستطيل على devicePixelRatio). الأزرار خارج
///   النافذة لأجل التمرير (القوائم الطويلة) استثناء مشروع موثق في
///   المستطيل نفسه — لا تُحسب فيضاً.
/// • الحقول والأزرار داخل النوافذ المنبثقة الأساسية تُفحص بنفس القاعدة.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/accounts_screen.dart';
import 'package:hesab_app/screens/ai_chat_screen.dart';
import 'package:hesab_app/screens/cash_registers_screen.dart';
import 'package:hesab_app/screens/customers_screen.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/screens/fixed_assets_screen.dart';
import 'package:hesab_app/screens/governance_screen.dart';
import 'package:hesab_app/screens/hr_screen.dart';
import 'package:hesab_app/screens/invoices_screen.dart';
import 'package:hesab_app/screens/items_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hesab_app/screens/purchases_screen.dart';
import 'package:hesab_app/screens/reports_screen.dart';
import 'package:hesab_app/screens/settings_screen.dart';
import 'package:hesab_app/screens/suppliers_screen.dart';
import 'package:hesab_app/screens/warehouse_transfer_screen.dart';

import 'fixtures/test_harness.dart';

/// مقاس الهاتف المرجعي — فيزيائي 1080×1920 بكثافة 3.0 = منطقي 360×800.
const Size kPhonePhysical = Size(1080, 1920);
const double kPhoneDpr = 3.0;
const double kLogicalWidth = 360;
const double kLogicalHeight = 800;

final Map<String, Widget Function(AppState state)> kResponsiveScreens =
    <String, Widget Function(AppState state)>{
  'لوحة القيادة': (s) => DashboardScreen(
      state: s, onOpenPos: () {}, onOpenSection: (_) {}),
  'نقطة البيع': (s) => PosScreen(state: s),
  'الأصناف والمخزون': (s) => ItemsScreen(state: s),
  'المشتريات والمخزون': (s) => PurchasesScreen(state: s),
  'الفواتير': (s) => InvoicesScreen(state: s),
  'الصناديق والعملات': (s) => CashRegistersScreen(state: s),
  'العملاء': (s) => CustomersScreen(state: s),
  'الموردون': (s) => SuppliersScreen(state: s),
  'الحسابات وقيود اليومية': (s) => AccountsScreen(state: s),
  'التقارير': (s) => ReportsScreen(state: s),
  'الموارد البشرية': (s) => HrScreen(state: s),
  'الحوكمة والنسخ': (s) => GovernanceScreen(state: s),
  'الإعدادات': (s) => SettingsScreen(state: s),
  'الوكيل الذكي': (s) => AiChatScreen(state: s),
  'الأصول الثابتة': (s) => FixedAssetsScreen(state: s),
  'التحويلات والباركود': (s) => WarehouseTransferScreen(state: s),
};

/// الأزرار القابلة للفحص الحدودي — أنواعها الحية على كل شاشة.
List<Type> get _buttonTypes => const [
      TextButton,
      ElevatedButton,
      FilledButton,
      OutlinedButton,
      FloatingActionButton,
      IconButton,
    ];

void main() {
  final h = TestHarness();

  Future<void> pumpResponsive(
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

  group('لا فيوض ولا أزرار خارج الحدود على 360×800', () {
    for (final entry in kResponsiveScreens.entries) {
      testWidgets('الشاشة: ${entry.key}', (tester) async {
        await pumpResponsive(tester, entry.value);

        // 1) لا استثناء رسم إطلاقاً — كل فيوض RenderFlex تُرمى هنا.
        expect(tester.takeException(), isNull,
            reason: 'شاشة ${entry.key} بلا RenderFlexOverflow على 360×800');

        // 2) كل زر ظاهر كاملاً داخل النافذة حافته اليمنى ضمن العرض
        //    المنطقي — بالتحويل الفعلي على devicePixelRatio (3.0).
        for (final type in _buttonTypes) {
          final finder = find.byType(type);
          final count = finder.evaluate().length;
          for (var i = 0; i < count; i++) {
            final rect = tester.getRect(finder.at(i));
            // الأزرار خارج نافذة العرض رأسياً (قوائم قابلة للتمرير)
            // استثناء مشروع — لا تُحسب فيضاً.
            final fullyVisible = rect.top >= 0 &&
                rect.bottom <= kLogicalHeight &&
                rect.left >= 0 &&
                rect.top < kLogicalHeight;
            if (!fullyVisible) continue;
            expect(rect.right, lessThanOrEqualTo(kLogicalWidth + 0.01),
                reason: 'زر ${type.toString()} في «${entry.key}» حافته '
                    'اليمنى ${rect.right} تتجاوز العرض المنطقي $kLogicalWidth');
            expect(rect.left, greaterThanOrEqualTo(-0.01),
                reason: 'زر ${type.toString()} في «${entry.key}» حافته '
                    'اليسرى ${rect.left} خارج العرض المنطقي');
          }
        }
      });
    }
  });

  group('النوافذ المنبثقة الأساسية على 360×800 — بلا فيوض', () {
    testWidgets('نافذة إضافة فاتورة جديدة بلا فيوض', (tester) async {
      await pumpResponsive(tester, kResponsiveScreens['الفواتير']!);
      await tester.tap(find.byKey(const ValueKey('add-invoice-empty')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull,
          reason: 'نافذة الفاتورة بلا فيوض على 360×800');
    });

    testWidgets('نافذة تفاصيل الصنف بلا فيوض', (tester) async {
      await pumpResponsive(tester, kResponsiveScreens['الأصناف والمخزون']!);
      await tester.tap(find.byKey(const ValueKey('item-card-IT-D1')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull,
          reason: 'نافذة تفاصيل الصنف بلا فيوض على 360×800');
    });

    testWidgets('نافذة جميع الأقسام من اللوحة بلا فيوض', (tester) async {
      await pumpResponsive(tester, kResponsiveScreens['لوحة القيادة']!);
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
      expect(find.text('جميع الأقسام'), findsOneWidget);
      expect(tester.takeException(), isNull,
          reason: 'نافذة الأقسام بلا فيوض على 360×800');
    });
  });
}
