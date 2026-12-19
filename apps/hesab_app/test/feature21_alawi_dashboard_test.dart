/// لوحة القيادة بمواصفات «العلوي»: شريط KPI + شبكة الأقسام
/// الأربعة عشر (توحيد 6.2.0+59) + حجب RBAC + جولة كاملة على
/// الشاشات 360×800.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/main.dart';

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// إقلاع حقيقي كامل: AppState → initialize عبر مشغلات الإطارات.
Future<void> _boot(WidgetTester tester) async {
  _phoneView(tester);
  final state = AppState();
  state.initialize();
  await tester.pumpWidget(HesabApp(appState: state));
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  group('لوحة القيادة «العلوي» — شريط KPI وشبكة الأقسام على هاتف 360×800', () {
    testWidgets('شريط المؤشرات الأربعة ظاهر بأسمائه من بيانات حية',
        (tester) async {
      await _boot(tester);

      // بطاقات KPI الأربع — من AppState.dashboardKpis الحية (بذرة: صفر
      // مبيعات وصفر فواتير اليوم وصفر أصناف تحت الحد).
      expect(find.text('مبيعات اليوم'), findsOneWidget);
      expect(find.text('أرباح اليوم'), findsOneWidget);
      expect(find.text('فواتير اليوم'), findsOneWidget);
      expect(find.text('تحت حد الطلب'), findsOneWidget);
    });

    testWidgets('شبكة الأقسام الأربعة عشر كاملة للمدير وتفتح شاشاتها',
        (tester) async {
      await _boot(tester);

      // البطاقات الأربعة عشر المطلوبة حرفياً — المدير يرى الكل
      // (الحوكمة والنسخ بطاقة توحيد 6.2.0+59).
      const cards = [
        'المبيعات',
        'المشتريات',
        'الصناديق',
        'المخازن',
        'الأصناف',
        'العملاء',
        'الموردون',
        'الحسابات',
        'التقارير',
        'الموارد البشرية',
        'الأصول الثابتة',
        'الفواتير',
        'الإعدادات',
        'الحوكمة والنسخ',
      ];
      for (final card in cards) {
        expect(find.text(card), findsOneWidget, reason: 'بطاقة $card ظاهرة');
      }

      // الضغط على بطاقة «الأصناف» يفتح شاشة الأصناف مباشرة.
      await tester.scrollUntilVisible(
        find.text('الأصناف'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('الأصناف'));
      await tester.pumpAndSettle();
      expect(find.text('الأصناف والمخزون'), findsWidgets);
    });

    testWidgets('حجب RBAC: الكاشير لا يرى بطاقات المخزون والمشتريات والتقارير',
        (tester) async {
      _phoneView(tester);
      final state = AppState();
      state.initialize();
      await tester.pumpWidget(HesabApp(appState: state));
      await tester.pump();
      await tester.pumpAndSettle();

      // تبديل الدور إلى كاشير — نفس واجهة القائمة الجانبية.
      state.switchRole(Role.cashier);
      await tester.pumpAndSettle();

      // المسموح للكاشير: المبيعات والفواتير والإعدادات.
      expect(find.text('المبيعات'), findsOneWidget);
      expect(find.text('الفواتير'), findsOneWidget);
      expect(find.text('الإعدادات'), findsOneWidget);
      // المحجوب: بطاقات الإدارة كلها غائبة عن الشجرة إطلاقاً.
      for (final hidden in const [
        'المشتريات',
        'المخازن',
        'الأصناف',
        'العملاء',
        'الموردون',
        'الحسابات',
        'التقارير',
        'الموارد البشرية',
        'الأصول الثابتة',
        'الحوكمة والنسخ',
      ]) {
        expect(find.text(hidden), findsNothing,
            reason: 'بطاقة $hidden محجوبة عن الكاشير');
      }
    });

    testWidgets('جولة كل الشاشات الجديدة على الهاتف: صفر RenderFlex Overflow',
        (tester) async {
      _phoneView(tester);
      final state = AppState();
      state.initialize();
      await tester.pumpWidget(HesabApp(appState: state));
      await tester.pump();
      await tester.pumpAndSettle();

      // الجولة عبر الواجهة العامة نفسها التي تستدعيها بلاطات القائمة
      // (selectSection) — فتشخيص الفيض يخص رسم الشاشة لا الوسيلة.
      const newScreens = [
        (AppSection.items, 'الأصناف والمخزون'),
        (AppSection.customers, 'العملاء'),
        (AppSection.suppliers, 'الموردون'),
        (AppSection.accounts, 'الحسابات وقيود اليومية'),
        (AppSection.reports, 'التقارير'),
        (AppSection.hr, 'الموارد البشرية'),
        (AppSection.fixedAssets, 'الأصول الثابتة'),
        (AppSection.invoices, 'الفواتير'),
        (AppSection.settings, 'الإعدادات'),
        (AppSection.governance, 'الحوكمة والنسخ'),
      ];
      for (final (section, title) in newScreens) {
        state.selectSection(section);
        await tester.pumpAndSettle();
        expect(find.text(title), findsWidgets,
            reason: 'شاشة $title فُتحت فعلاً');
      }
      // لا فيض تخطيط في أي شاشة جديدة على أضيق الهواتف.
      expect(tester.takeException(), isNull,
          reason: 'جولة الشاشات الجديدة بلا استثناء تخطيط');
    });

    testWidgets('الربط الفعلي: درج القائمة يفتح «الأصناف والمخزون» ويُغلقه',
        (tester) async {
      await _boot(tester);

      await tester.tap(find.byTooltip('فتح قائمة التنقل'));
      await tester.pumpAndSettle();
      // بلاطة القسم السابع ظاهرة داخل الدرج على 800 ارتفاع.
      await tester.tap(find.text('الأصناف والمخزون').last);
      await tester.pumpAndSettle();

      expect(find.text('الأصناف والمخزون'), findsWidgets);
      expect(find.text('إضافة'), findsOneWidget,
          reason: 'شريط أدوات الأصناف ظاهر من الربط الفعلي للدرج');
    });
  });
}
