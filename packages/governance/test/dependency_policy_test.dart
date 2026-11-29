import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  group('TrustedPackages', () {
    test('الحزم الأساسية موثوقة', () {
      expect(TrustedPackages.isTrusted('crypto'), isTrue);
      expect(TrustedPackages.isTrusted('sqflite_sqlcipher'), isTrue);
      expect(TrustedPackages.isTrusted('dio'), isTrue);
      expect(TrustedPackages.isTrusted('pdf'), isTrue);
      expect(TrustedPackages.isTrusted('flutter_secure_storage'), isTrue);
    });

    test('الحزم غير المعروفة غير موثوقة', () {
      expect(TrustedPackages.isTrusted('some_random_pkg'), isFalse);
      expect(TrustedPackages.isTrusted('telemetry_sdk'), isFalse);
      expect(TrustedPackages.isTrusted(''), isFalse);
    });

    test('lookup يُرجع السجل أو null', () {
      final p = TrustedPackages.lookup('dio');
      expect(p, isNotNull);
      expect(p!.category, TrustedCategory.network);
      expect(p.rationale, contains('GAS'));
      expect(TrustedPackages.lookup('nonexistent'), isNull);
    });

    test('أدوات التطوير مصنّفة tooling', () {
      expect(
        TrustedPackages.lookup('lints')!.category,
        TrustedCategory.tooling,
      );
      expect(
        TrustedPackages.lookup('test')!.category,
        TrustedCategory.tooling,
      );
      expect(
        TrustedPackages.lookup('melos')!.category,
        TrustedCategory.tooling,
      );
    });
  });

  group('DependencyPolicyGuard.validatePubspec', () {
    test('pubspec نظيف يمرّ', () {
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
        },
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        returnsNormally,
        reason: 'pubspec موثوق ومُثبَّت يجب أن يمرّ.',
      );
    });

    test('حزمة غير موثوقة مرفوضة', () {
      const spec = PubspecSpec(
        dependencies: {'crypto': '3.0.3', 'telemetry_sdk': '^1.0.0'},
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        throwsA(isA<UntrustedDependencyException>()),
        reason: 'الحزمة غير الموثوقة يجب أن تُرفض.',
      );
    });

    test('إصدار غير مُثبَّت (any) مرفوض', () {
      const spec = PubspecSpec(
        dependencies: {'crypto': 'any'},
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        throwsA(isA<UnpinnedDependencyException>()),
        reason: 'القيد any غير مُثبَّت ويجب أن يُرفض.',
      );
    });

    test('إصدار غير مُثبَّت (نطاق مفتوح بلا حدّ أعلى) مرفوض', () {
      const spec = PubspecSpec(
        dependencies: {'dio': '>=5.4.0'},
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        throwsA(isA<UnpinnedDependencyException>()),
        reason: 'النطاق المفتوح بلا حدّ أعلى يسمح بجلب إصدارات قادمة مخربة.',
      );
    });

    test('إصدار فارغ مرفوض', () {
      const spec = PubspecSpec(
        dependencies: {'crypto': ''},
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        throwsA(isA<UnpinnedDependencyException>()),
      );
    });

    test('أداة تطوير في dependencies (إنتاجية) مرفوضة', () {
      const spec = PubspecSpec(
        dependencies: {'lints': '^4.0.0'},
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        throwsA(isA<UntrustedDependencyException>()),
        reason: 'أداة التطوير في dependencies إنتاجية = خطأ تصنيف.',
      );
    });

    test('حزمة إنتاجية في devDependencies مسموحة (لاستخدام الاختبار)', () {
      const spec = PubspecSpec(
        dependencies: {'crypto': '3.0.3'},
        devDependencies: {'dio': '^5.4.0'},
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        returnsNormally,
      );
    });

    test('pubspec فارغة تمرّ (لا اعتماديات)', () {
      const spec = PubspecSpec();
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        returnsNormally,
      );
    });

    test('pubspec الكاملة للحوكمة نفسها تمرّ', () {
      // هذه هي pubspec.yaml الفعلية لحزمة governance.
      const spec = PubspecSpec(
        dependencies: {'crypto': '>=3.0.3 <4.0.0'},
        devDependencies: {
          'lints': '>=4.0.0 <6.0.0',
          'test': '>=1.25.0 <2.0.0',
        },
      );
      expect(
        () => DependencyPolicyGuard.validatePubspec(spec),
        returnsNormally,
      );
    });
  });
}
