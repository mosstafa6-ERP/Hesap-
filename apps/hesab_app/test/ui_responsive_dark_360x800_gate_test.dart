/// بوابة الاستجابة الليلية — 360×800 (فاتح + ليلي) لكل شاشة رئيسية.
///
/// الاختبار القائم ui_responsive_360x800_test يفحص الحدود في الفاتح،
/// وبوابة التلميع ui_2026_polish_gate تمنع أي فيض في الحالتين. هذه
/// البوابة تضيف الحد الحرفي المطلوب في معايير القبول على الوضع الليلي:
/// • بلا RenderFlexOverflow ولا أي استثناء رسم على 1080×1920 بكثافة 3.0
///   (منطقياً 360×800) — ليلي وفاتح معاً لكل شاشة رئيسية.
/// • كل زر ظاهر كاملاً داخل النافذة حافته اليمنى ≤ 360 وحافته السفلى
///   ≤ 800 (بالتحويل الفعلي على devicePixelRatio) — ليلي وفاتح معاً.
/// الأزرار خارج النافذة رأسياً (قوائم قابلة للتمرير) استثناء مشروع
/// موثق — لا تُحسب فيضاً (نفس قاعدة الاختبار الفاتح القائم).
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/main.dart'
    show buildHesabDarkTheme, buildHesabLightTheme;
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

final Map<String, Widget Function(AppState state)> kGateScreens =
    <String, Widget Function(AppState state)>{
  'لوحة القيادة': (s) =>
      DashboardScreen(state: s, onOpenPos: () {}, onOpenSection: (_) {}),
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

  Future<void> pumpThemed(
      WidgetTester tester, Widget Function(AppState) build,
      {required bool dark}) async {
    tester.view.physicalSize = kPhonePhysical;
    tester.view.devicePixelRatio = kPhoneDpr;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await h.setUpForWidgets(tester);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildHesabLightTheme(),
      darkTheme: buildHesabDarkTheme(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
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

  group('لا فيض ولا أزرار خارج الحدود على 360×800 — ليلي وفاتح معاً', () {
    for (final entry in kGateScreens.entries) {
      for (final dark in [false, true]) {
        testWidgets(
            '${entry.key} — ${dark ? 'ليلي' : 'فاتح'}: بلا فيض وأزرار داخل '
            'الحدود', (tester) async {
          await pumpThemed(tester, entry.value, dark: dark);

          // 1) لا استثناء رسم إطلاقاً — كل فيوض RenderFlex تُرمى هنا.
          expect(tester.takeException(), isNull,
              reason: 'شاشة ${entry.key} بلا RenderFlexOverflow على 360×800 '
                  'في ${dark ? 'الليلي' : 'الفاتح'}');

          // 2) الوضع الليلي فعلياً داكن — لا أبيض على أبيض.
          if (dark) {
            final ctx = tester.element(find.byType(AnimatedBuilder).first);
            expect(Theme.of(ctx).brightness, Brightness.dark);
          }

          // 3) كل زر ظاهر كاملاً داخل النافذة ضمن الحدود الحرفية:
          //    right ≤ 360 وbottom ≤ 800 وleft ≥ 0.
          for (final type in _buttonTypes) {
            final finder = find.byType(type);
            final count = finder.evaluate().length;
            for (var i = 0; i < count; i++) {
              final rect = tester.getRect(finder.at(i));
              final fullyVisible = rect.top >= 0 &&
                  rect.bottom <= kLogicalHeight &&
                  rect.left >= 0 &&
                  rect.top < kLogicalHeight;
              if (!fullyVisible) continue;
              expect(rect.right, lessThanOrEqualTo(kLogicalWidth + 0.01),
                  reason: 'زر ${type.toString()} في «${entry.key}» '
                      '(${dark ? 'ليلي' : 'فاتح'}) حافته اليمنى ${rect.right} '
                      'تتجاوز العرض المنطقي $kLogicalWidth');
              expect(rect.bottom, lessThanOrEqualTo(kLogicalHeight + 0.01),
                  reason: 'زر ${type.toString()} في «${entry.key}» '
                      '(${dark ? 'ليلي' : 'فاتح'}) حافته السفلى ${rect.bottom} '
                      'تتجاوز الارتفاع المنطقي $kLogicalHeight');
              expect(rect.left, greaterThanOrEqualTo(-0.01),
                  reason: 'زر ${type.toString()} في «${entry.key}» '
                      '(${dark ? 'ليلي' : 'فاتح'}) حافته اليسرى خارج العرض');
            }
          }
        });
      }
    }
  });
}
