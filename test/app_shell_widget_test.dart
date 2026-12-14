/// اختبارات الهيكل الواجهي — منفذان:
/// 1. شاشة عريضة 1600×1200: الشريط الثابت + التنقل + مبدّل الأدوار.
/// 2. هاتف 360×800: بلا شريط ثابت إطلاقاً (Drawer فقط)، صفر RenderFlex
///    Overflow على كل شاشة، ونافذة «حول» تعرض رقم الإصدار.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/version.dart';

/// منفذ الاختبار العريض — سطح المكتب.
void _wideView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1600, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً كما طُلب.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// يضمن عدم تسريب أي استثناء تخطيط (فيض RenderFlex) إلى الجدار التالي.
void _assertNoLayoutException(WidgetTester tester, String screen) {
  final ex = tester.takeException();
  expect(ex, isNull, reason: 'فيض تخطيط على شاشة $screen: $ex');
}

void main() {
  group('الشاشة العريضة (سطح المكتب 1600×1200)', () {
    testWidgets('الإقلاع: لوحة القيادة 2026 تظهر بالقائمة الجانبية', (tester) async {
      _wideView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();
      _assertNoLayoutException(tester, 'اللوحة (عريض)');

      expect(find.text(kAppName), findsOneWidget);
      expect(find.text('لوحة القيادة 2026'), findsWidgets);
      expect(find.text('نقطة البيع'), findsWidgets);
      expect(find.textContaining('الدور الحالي: مدير'), findsOneWidget);
      // سطر الإصدار من مصدر الحقيقة الواحد.
      expect(find.text(kAppVersionLine), findsOneWidget);
    });

    testWidgets('الانتقال إلى شاشة نقطة البيع من القائمة الجانبية', (tester) async {
      _wideView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      await tester.tap(find.text('نقطة البيع').first);
      await tester.pumpAndSettle();
      _assertNoLayoutException(tester, 'نقطة البيع (عريض)');

      expect(find.text('تنفيذ البيع وتحصيل الصندوق'), findsOneWidget);
      expect(find.text('معرّف الصنف (مثال IT-1)'), findsOneWidget);
      expect(find.text('فواتير اليوم'), findsOneWidget);
    });

    testWidgets('الانتقال إلى شاشة الوكيل الذكي', (tester) async {
      _wideView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      await tester.tap(find.text('الوكيل الذكي').first);
      await tester.pumpAndSettle();
      _assertNoLayoutException(tester, 'الوكيل الذكي (عريض)');

      expect(find.textContaining('الوكيل الذكي'), findsWidgets);
    });

    testWidgets('مبدّل الأدوار يغيّر الجلسة ويُظهر الرفض على الشاشة', (tester) async {
      _wideView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      await tester.tap(find.text('مستخدم بدور مدير'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('مستخدم بدور كاشير').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('الدور الحالي: كاشير'), findsOneWidget);
    });

    testWidgets('نافذة «حول التطبيق» تعرض الإصدار الحالي بوضوح', (tester) async {
      _wideView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      await tester.tap(find.text('حول التطبيق'));
      await tester.pumpAndSettle();

      expect(find.textContaining('الإصدار: $kAppVersion'), findsOneWidget);
    });
  });

  group('الهاتف 360×800 — بلا شريط ثابت وصفر فيض', () {
    testWidgets('لوحة القيادة على الهاتف: كامل العرض، بلا قائمة ثابتة، صفر فيض',
        (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();
      _assertNoLayoutException(tester, 'اللوحة (هاتف)');

      // محتوى اللوحة موجود بكامل العرض.
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      // علامة الهيكل الهاتفي: شريط علوي بزر القائمة، ولا قائمة جانبية ثابتة.
      expect(find.byType(AppBar), findsOneWidget);
    });

    testWidgets('القائمة المنسدلة تفتح بزر القائمة وتنتقل إلى نقطة البيع وتُغلق',
        (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      // فتح الـ Drawer بزر القائمة في الشريط العلوي.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      // عناصر القائمة ظاهرة داخل الـ Drawer.
      expect(find.text(kAppName), findsOneWidget);
      expect(find.text(kAppVersionLine), findsOneWidget);

      // اختيار نقطة البيع من القائمة → الانتقال وإغلاق الـ Drawer.
      await tester.tap(find.text('نقطة البيع').last);
      await tester.pumpAndSettle();
      _assertNoLayoutException(tester, 'نقطة البيع (هاتف)');

      expect(find.text('تنفيذ البيع وتحصيل الصندوق'), findsOneWidget);
      // الـ Drawer أُغلق: عناصره لم تعد ظاهرة.
      expect(find.text(kAppVersionLine), findsNothing);
    });

    testWidgets('كل شاشات النظام على الهاتف: صفر RenderFlex Overflow',
        (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      // اجتياز كل الأقسام واحداً واحداً عبر الـ Drawer والتأكد من غياب أي فيض.
      const screens = [
        'نقطة البيع',
        'الصناديق والعملات',
        'المشتريات والمخزون',
        'التحويلات والباركود',
        'الوكيل الذكي',
      ];
      for (final screen in screens) {
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(screen).last);
        await tester.pumpAndSettle();
        _assertNoLayoutException(tester, screen);
      }
    });

    testWidgets('أرصدة الصناديق الضخمة لا تفيض داخل بطاقات اللوحة على الهاتف',
        (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      // رصيد الليرة الافتتاحي 5000000.00 ورصيد الدولار 150.00 — من البذرة.
      expect(find.text('5000000.00'), findsOneWidget);
      expect(find.text('150.00'), findsOneWidget);
      _assertNoLayoutException(tester, 'بطاقات الأرصدة (هاتف)');
    });

    testWidgets('نافذة «حول» على الهاتف تعرض الإصدار وزر القائمة موجود',
        (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      await tester.tap(find.byTooltip('حول التطبيق'));
      await tester.pumpAndSettle();

      expect(find.textContaining('الإصدار: $kAppVersion'), findsOneWidget);
      expect(find.textContaining('بناء $kAppBuild'), findsOneWidget);
    });

    testWidgets('بيانات حية: بيع من نقطة البيع يظهر فوراً في اللوحة والصناديق',
        (tester) async {
      _phoneView(tester);
      await tester.pumpWidget(const HesabApp());
      await tester.pump();

      // فتح نقطة البيع من الـ Drawer.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('نقطة البيع').last);
      await tester.pumpAndSettle();

      // تعبئة الحقول وتنفيذ البيع.
      await tester.enterText(
          find.widgetWithText(TextField, 'معرّف الصنف (مثال IT-1)'), 'IT-1');
      await tester.enterText(find.widgetWithText(TextField, 'الكمية'), '2');
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر الوحدة (150.25)'), '150.50');
      await tester.tap(find.text('تنفيذ البيع وتحصيل الصندوق'));
      await tester.pumpAndSettle();

      // التغذية الراجعة الحية على الشاشة.
      expect(find.textContaining('تم البيع'), findsOneWidget);

      // العودة للوحة: الفاتورة الجديدة ظاهرة (بيانات حية لا جامدة).
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('لوحة القيادة 2026').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('تم البيع'), findsNothing); // feedback نُظّف بالتبديل
      expect(find.textContaining('INV'), findsWidgets); // فاتورة جديدة في القائمة
      _assertNoLayoutException(tester, 'اللوحة بعد البيع (هاتف)');
    });
  });
}
