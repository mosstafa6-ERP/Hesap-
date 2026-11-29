// ===================================================================
// اختبار هجومي (Red Team) #9 — اعتمادية غير موثوقة في pubspec
// الهجوم: مهاجم (أو مطوّر مهمل) يضيف حزمة تتبع (telemetry_sdk) أو حزمة
//         غير مُثبَّتة (any) في pubspec.yaml لتسريب البيانات أو لجلب
//         إصدار مخرب مستقبلاً.
// التوقع: DependencyPolicyGuard.validatePubspec ترفض.
// النتيجة: ✅ مرفوض
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  test('هجوم: حزمة تتبع غير موثوقة → مرفوضة', () {
    const spec = PubspecSpec(
      dependencies: {
        'crypto': '3.0.3',
        'telemetry_sdk': '^1.0.0', // غير موثوقة
      },
    );
    expect(
      () => DependencyPolicyGuard.validatePubspec(spec),
      throwsA(isA<UntrustedDependencyException>()),
      reason: 'الحزمة غير الموثوقة قد تُسرّب بيانات — تتطلب موافقة المراجع.',
    );
  });

  test('هجوم: حزمة موثوقة بإصدار any → مرفوضة', () {
    const spec = PubspecSpec(
      dependencies: {'dio': 'any'}, // غير مُثبَّت
    );
    expect(
      () => DependencyPolicyGuard.validatePubspec(spec),
      throwsA(isA<UnpinnedDependencyException>()),
      reason: 'any قد يجلب إصداراً مخرباً مستقبلاً.',
    );
  });

  test('هجوم: حزمة بنطاق مفتوح بلا حدّ أعلى → مرفوضة', () {
    const spec = PubspecSpec(
      dependencies: {'crypto': '>=3.0.3'}, // لا حدّ أعلى
    );
    expect(
      () => DependencyPolicyGuard.validatePubspec(spec),
      throwsA(isA<UnpinnedDependencyException>()),
    );
  });

  test('هجوم: أداة تطوير في dependencies إنتاجية → مرفوضة', () {
    const spec = PubspecSpec(
      dependencies: {'test': '^1.25.0'}, // tooling في إنتاج
    );
    expect(
      () => DependencyPolicyGuard.validatePubspec(spec),
      throwsA(isA<UntrustedDependencyException>()),
      reason: 'أدوات التطوير يجب ألا تكون في dependencies الإنتاجية.',
    );
  });

  test('تسوية: pubspec موثوقة ومُثبَّتة بالكامل → تمرّ', () {
    const spec = PubspecSpec(
      dependencies: {
        'crypto': '3.0.3',
        'sqflite_sqlcipher': '^2.1.0',
        'dio': '>=5.4.0 <6.0.0',
        'pdf': '^3.10.0',
      },
      devDependencies: {
        'lints': '^4.0.0',
        'test': '^1.25.0',
        'melos': '^6.0.0',
      },
    );
    expect(
      () => DependencyPolicyGuard.validatePubspec(spec),
      returnsNormally,
    );
  });
}
