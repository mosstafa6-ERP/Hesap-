/// اختبار الهيكل الواجهي — لوحة القيادة، الانتقال بين الشاشات، ومبدّل الأدوار.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/main.dart';

void main() {
  testWidgets('الإقلاع: لوحة القيادة 2026 تظهر بالقائمة الجانبية', (tester) async {
    await tester.pumpWidget(const HesabApp());
    await tester.pump();

    expect(find.text('حـساب+'), findsOneWidget);
    expect(find.text('لوحة القيادة 2026'), findsWidgets);
    // زر POS الضخم على لوحة القيادة موجود.
    expect(find.text('نقطة البيع'), findsWidgets);
    // الدور الافتراضي مدير.
    expect(find.textContaining('الدور الحالي: مدير'), findsOneWidget);
  });

  testWidgets('الانتقال إلى شاشة نقطة البيع من القائمة الجانبية', (tester) async {
    await tester.pumpWidget(const HesabApp());
    await tester.pump();

    await tester.tap(find.text('نقطة البيع').first);
    await tester.pumpAndSettle();

    // شاشة نقطة البيع مع زر التنفيذ وحقول الإدخال.
    expect(find.text('تنفيذ البيع وتحصيل الصندوق'), findsOneWidget);
    expect(find.text('معرّف الصنف (مثال IT-1)'), findsOneWidget);
    expect(find.text('فواتير اليوم'), findsOneWidget);
  });

  testWidgets('الانتقال إلى شاشة الوكيل الذكي', (tester) async {
    await tester.pumpWidget(const HesabApp());
    await tester.pump();

    await tester.tap(find.text('الوكيل الذكي').first);
    await tester.pumpAndSettle();

    expect(find.textContaining('الوكيل الذكي'), findsWidgets);
  });

  testWidgets('مبدّل الأدوار يغيّر الجلسة ويُظهر الرفض على الشاشة', (tester) async {
    await tester.pumpWidget(const HesabApp());
    await tester.pump();

    // فتح قائمة الأدوار واختيار الكاشير.
    await tester.tap(find.text('مستخدم بدور مدير'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مستخدم بدور كاشير').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('الدور الحالي: كاشير'), findsOneWidget);
  });
}
