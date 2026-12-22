/// الطبقة 1 — فحص الوصولية والسيمانتكس لكل شاشة رئيسية
/// (UI Accessibility & Semantics).
///
/// لكل شاشة رئيسية على مقاس الهاتف المرجعي 360×800:
/// • شجرة Semantics مفعّلة عبر tester.ensureSemantics() (ومقبضها يُصرف
///   حصراً في addTearDown) وبلا أي استثناء رسم.
/// • كل IconButton تلميحها (tooltip) عربي غير فارغ.
/// • كل زر نصي (TextButton/ElevatedButton/FilledButton/OutlinedButton)
///   ونافذة العائمة (FloatingActionButton) تحمل نصاً عربياً غير فارغ.
/// • كل TextField يحمل labelText أو hintText عربياً غير فارغ.
/// • الأزرار الحرجة تظهر SemanticsFlag.isButton وhasTapAction وisEnabled
///   في وضع التفعيل — وزر تشغيل المسير يظهر isEnabled=false عند تعطيله
///   فعلياً (بلا موظفين مصروفين لا صندوق لا شيء مصروف).
///
/// الزر الحرج الوحيد المكتشف بهذا الفحص (زر إرسال شاشة الوكيل الذكي)
/// عولج بإضافة تلميح عربي له — إضافة لا حذف.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

/// مقاس الهاتف المرجعي — منطقياً 360×800.
const Size kPhonePhysical = Size(360, 800);
const double kPhoneDpr = 1.0;

final _arabic = RegExp(r'[\u0600-\u06FF]');

/// تسمية رقمية صالحة (لوحات الأرقام): أرقام ورموز حسابية حصراً —
/// قارئ الشاشة يقرأ الرقم نفسه، فالتسمية غير فارغة ومعبّرة.
final _numericLabel = RegExp(r'^[0-9\u0660-\u0669.,%+\-×÷= ]+$');

bool _hasArabic(String? s) => s != null && _arabic.hasMatch(s.trim());

bool _acceptableLabel(String t) {
  final v = t.trim();
  if (v.isEmpty) return false;
  return _arabic.hasMatch(v) || _numericLabel.hasMatch(v);
}

/// بانٍ موحد لكل شاشة — الغلاف Scaffold+AnimatedBuilder النمط المجرب.
typedef _ScreenBuilder = Widget Function(AppState state);

/// كل شاشة رئيسية بمبانٍها الحية — التغطية كاملة للمجموعات.
final Map<String, _ScreenBuilder> kAuditedScreens =
    <String, _ScreenBuilder>{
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

/// الأزرار الحرجة على الشاشات الأساسية — مفاتيحها الحرفية.
const List<String> kCriticalButtonKeys = [
  'pos-checkout',
  'items-add-fab',
  'customers-add-fab',
  'add-invoice-empty',
  'hr-add-employee',
  'fx-update-button',
];

void main() {
  final h = TestHarness();

  /// ضخ شاشة واحدة — السيمانتكس مفعّلة افتراضياً في testWidgets حصراً
  /// (مقبض الإطار يُصرف بنفسه — لا مقابض يدوية تبقى مفتوحة).
  Future<void> pumpAudited(WidgetTester tester, _ScreenBuilder build) async {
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

  group('شجرة السيمانتكس لكل شاشة رئيسية — تسميات عربية بلا فراغ', () {
    for (final entry in kAuditedScreens.entries) {
      testWidgets('الشاشة: ${entry.key}', (tester) async {
        await pumpAudited(tester, entry.value);

        // بلا أي استثناء رسم مع السيمانتكس مفعّلة.
        expect(tester.takeException(), isNull,
            reason: 'شاشة ${entry.key} بلا استثناء رسم مع السيمانتكس');

        // كل IconButton تلميحها عربي غير فارغ.
        final iconButtons =
            tester.widgetList<IconButton>(find.byType(IconButton));
        for (final b in iconButtons) {
          expect(_hasArabic(b.tooltip), isTrue,
              reason: 'IconButton في «${entry.key}» تلميحه عربي غير فارغ '
                  '(الحالي: ${b.tooltip ?? 'بلا تلميح'})');
        }

        // كل زر نصي يحمل نصاً عربياً غير فارغ (نصه نفسه أو في أبنائه).
        final textChecks = <Finder>[
          find.byType(TextButton),
          find.byType(ElevatedButton),
          find.byType(FilledButton),
          find.byType(OutlinedButton),
          find.byType(FloatingActionButton),
        ];
        for (final finder in textChecks) {
          for (final widget in tester.widgetList(finder)) {
            final label = tester
                .widgetList<Text>(
                    find.descendant(
                        of: find.byWidgetPredicate((w) => identical(w, widget)),
                        matching: find.byType(Text)),
                  )
                .map((t) => t.data ?? '')
                .where((t) => t.trim().isNotEmpty)
                .toList();
            final hasLabel = label.any(_acceptableLabel);
            final tooltip = widget is FloatingActionButton
                ? widget.tooltip
                : null;
            expect(hasLabel || _hasArabic(tooltip), isTrue,
                reason: 'زر في «${entry.key}» نصه عربي أو رقمي معبّر غير فارغ '
                    '(النصوص: $label، التلميح: $tooltip)');
          }
        }

        // كل TextField حقل label أو hint عربي غير فارغ.
        for (final f in tester.widgetList<TextField>(find.byType(TextField))) {
          final d = f.decoration;
          expect(
            _hasArabic(d?.labelText) || _hasArabic(d?.hintText),
            isTrue,
            reason: 'حقل إدخال في «${entry.key}» يحمل labelText أو hintText '
                'عربياً غير فارغ (hint=${d?.hintText}، label=${d?.labelText})',
          );
        }
      });
    }
  });

  group('الأزرار الحرجة — أعلام السيمانتكس كاملة في وضع التفعيل', () {
    /// خريطة مفتاح الزر الحرج إلى شاشته.
    const criticalByScreen = <String, List<String>>{
      'نقطة البيع': ['pos-checkout'],
      'الأصناف والمخزون': ['items-add-fab'],
      'العملاء': ['customers-add-fab'],
      'الفواتير': ['add-invoice-empty'],
      'الموارد البشرية': ['hr-add-employee'],
      'الإعدادات': ['fx-update-button'],
    };

    for (final entry in criticalByScreen.entries) {
      final screenBuilder = kAuditedScreens[entry.key]!;
      for (final key in entry.value) {
        testWidgets('${entry.key} — الزر الحرج $key بعلامات كاملة',
            (tester) async {
          await pumpAudited(tester, screenBuilder);
          expect(tester.takeException(), isNull);

          final node = tester.getSemantics(find.byKey(ValueKey<String>(key)).first);
          final data = node.getSemanticsData();
          expect(data.hasFlag(SemanticsFlag.isButton), isTrue,
              reason: 'الزر الحرج $key يظهر isButton في السيمانتكس');
          expect(data.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
          expect(data.hasFlag(SemanticsFlag.isEnabled), isTrue,
              reason: 'الزر الحرج $key مفعّل في وضع التفعيل');
          expect(data.hasAction(SemanticsAction.tap), isTrue,
              reason: 'الزر الحرج $key يقبل فعل النقر في السيمانتكس');
        });
      }
    }

    testWidgets('زر تشغيل المسير معطلاً فعلياً يظهر isEnabled=false',
        (tester) async {
      // موظف الشهر مصروف مسبقاً عبر الخدمة — فالزر معطل بمنع التكرار.
      tester.view.physicalSize = kPhonePhysical;
      tester.view.devicePixelRatio = kPhoneDpr;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await h.setUpForWidgets(tester);
      // نافذة المسير تعرض الشهر الحالي افتراضياً — نصرف مسيره مسبقاً
      // عبر الخدمة فيصبح الزر معطلاً بمنع التكرار الفعلي.
      final now = DateTime.now().toUtc();
      final currentMonth = DateTime.utc(now.year, now.month, 1);
      await tester.runAsync(() async {
        h.state.hrService.runPayroll(
          session: h.state.session,
          employeeId: h.state.employees.first.id,
          periodMonth: currentMonth,
          registerId: 'R-SYP',
          at: now,
        );
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: h.state,
            builder: (_, __) => kAuditedScreens['الموارد البشرية']!(h.state),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      // فتح نافذة المسير: الموظف مصروف مسبقاً فالزر معطل بمنع التكرار.
      await tester.tap(find.byKey(const ValueKey('hr-payroll-open')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      final runFinder = find.byKey(const ValueKey('hr-payroll-run'));
      final button = tester.widget<FilledButton>(runFinder.first);
      // الوضع الفعلي للزر في واجهته ومعناه في السيمانتكس متطابقان:
      // onPressed == null (معطل) ⇒ لا isEnabled في السيمانتكس.
      expect(button.onPressed, isNull,
          reason: 'بلا صندوق مختار الزر معطل في الواجهة نفسها');
      final node =
          tester.getSemantics(runFinder.first);
      final data = node.getSemanticsData();
      final enabledFlagOn =
          data.hasFlag(SemanticsFlag.hasEnabledState) &&
              data.hasFlag(SemanticsFlag.isEnabled);
      expect(enabledFlagOn, isFalse,
          reason: 'الزر المعطل فعلياً يظهر isEnabled=false في السيمانتكس — '
              'فلا يبدو نشطاً للمستخدم وهو ليس كذلك');
    });
  });
}
