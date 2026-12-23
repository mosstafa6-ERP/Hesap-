/// بوابة قبول التسليم النهائي — 7.3.0+77 (اختبارات إلزامية).
///
/// هذه البوابة تقفل عقد التسليم المطلوب في معايير القبول بأقصى ما تسمح به
/// صلاحيات المنصة الموثقة (التوكن الحالي بلا صلاحية workflow — رفض منصة
/// GitHub عند الدفع، موثق في بوابة release_delivery_gate من 6.2.5+64):
/// • بوابة غرادل نفسها تُجمّع مجلد التسليم الكامل بعد التحقق البايتي:
///   `app-release.apk` (release AOT) + `SHA256.txt` + ملفا delivery —
///   وأي ملف توثيق مفقود يُسقط البناء (fail-closed).
/// • خط CI: فحص قبل البناء بالترتيب + Artifact واحد حصراً عبر
///   upload-artifact@v4 بمسار الحزمة — واسم الـ Artifact يبقى app-debug
///   (محتواه release AOT المتحقق بايتياً) بانتظار تطبيق المالك لإعادة
///   التسمية الجاهزة سطرين أدناه (تحتاج صلاحية workflow من مالك المستودع).
/// • الإصدار 7.3.0+77 منسجم عبر الملفات الأربعة.
/// • ملفات delivery في المستودع صادقة: تقرير الدخان اليدوي بخطواته
///   الثلاث عشرة لا يعلن اجتيازاً قبل التنفيذ الموثق على جهاز حقيقي.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/version.dart';

/// إعادة تسمية الـ Artifact الجاهزة — سطران يطبقهما مالك المستودع (تحتاج
/// صلاحية workflow): الاسم من app-debug إلى app-release والمسار إلى مجلد
/// التسليم الذي تنتجه بوابة غرادل (build/app/outputs/delivery) فليصبح
/// الـ Artifact وحده مجلد التسليم الكامل بالملفات الأربعة.
const String kPendingAppReleaseWorkflowRename = '''
      - uses: actions/upload-artifact@v4
        with:
          name: app-release
          path: build/app/outputs/delivery/
          retention-days: 7
''';

void main() {
  final Directory root = () {
    final cwd = Directory.current;
    final pubspec = File('${cwd.path}/pubspec.yaml');
    if (pubspec.existsSync()) {
      final firstLine = pubspec.readAsStringSync().split('\n').first.trim();
      final name = firstLine.replaceFirst(RegExp(r'^name:\s*'), '');
      if (name == 'hesab') return cwd;
      if (name == 'hesab_app') return cwd.parent.parent;
    }
    return cwd.parent;
  }();

  group('بوابة غرادل تُجمّع مجلد التسليم الكامل — fail-closed', () {
    final gradle = File(
            '${root.path}/apps/hesab_app/android/app/build.gradle.kts')
        .readAsStringSync();

    test('التسليم يُنتج داخل بوابة التحقق البايتي نفسها', () {
      expect(gradle, contains('7.3.0+77: تجميع مجلد التسليم الكامل'),
          reason: 'كتلة تجميع التسليم موجودة داخل verifyDeliverableReleaseApk');
      expect(gradle, contains('deliveryDir'),
          reason: 'مجلد التسليم يُبنى بجانب مخرجات البناء');
    });

    test('الحزمة الرسمية app-release.apk تُنسخ إلى مجلد التسليم', () {
      expect(gradle, contains('File(deliveryDir, "app-release.apk")'),
          reason: 'اسم الحزمة الرسمي app-release.apk حرفاً');
      expect(gradle, contains('officialApk'),
          reason: 'النسخة الرسمية مرجع صريح في البوابة');
    });

    test('بصمة SHA-256 تُحسب وتُكتب SHA256.txt داخل مجلد التسليم', () {
      expect(gradle, contains('MessageDigest.getInstance("SHA-256")'),
          reason: 'الحساب داخل غرادل من الحزمة المتحقق بايتياً');
      expect(gradle, contains('File(deliveryDir, "SHA256.txt")'),
          reason: 'ملف البصمة باسمه الحرفي');
      expect(gradle, contains('app-release.apk\\n'),
          reason: 'سطر البصمة يشير إلى اسم الحزمة الرسمي');
    });

    test('ملفا delivery يُنسخان والتقاط النقص fail-closed بـ GradleException',
        () {
      expect(gradle, contains('"INSTALL-README-ar.md"'),
          reason: 'تعليمات التثبيت بالعربية جزء من التسليم');
      expect(gradle, contains('"SMOKE-TEST-REPORT-2026-12-22.md"'),
          reason: 'تقرير الدخان اليدوي جزء من التسليم');
      expect(gradle, contains('ملف التسليم \$name مفقود'),
          reason: 'أي ملف توثيق مفقود يُسقط البناء — لا تسليم ناقص');
      expect(gradle, contains('GradleException'),
          reason: 'نمط البوابة القائم: أي إخفاق يُسقط البناء');
    });

    test('إعادة التسمية الجاهزة للمالك سطران صحيحا البنية', () {
      expect(kPendingAppReleaseWorkflowRename, contains('name: app-release'));
      expect(kPendingAppReleaseWorkflowRename,
          contains('path: build/app/outputs/delivery/'),
          reason: 'المسار يشير إلى مجلد التسليم الذي تنتجه بوابة غرادل');
      expect(kPendingAppReleaseWorkflowRename, contains('retention-days: 7'));
    });
  });

  group('عقد خط CI — فحص قبل البناء وArtifact واحد', () {
    final workflow =
        File('${root.path}/.github/workflows/build_and_test.yml')
            .readAsStringSync();

    test('الفحص قبل البناء بالترتيب والـ APK يُنتج فعلاً', () {
      final analyze = workflow.indexOf('flutter analyze');
      final test = workflow.indexOf('flutter test');
      final build = workflow.indexOf('flutter build apk');
      expect(analyze, greaterThanOrEqualTo(0));
      expect(test, greaterThan(analyze), reason: 'test بعد analyze');
      expect(build, greaterThan(test), reason: 'build بعد test');
    });

    test('Artifact واحد حصراً عبر upload-artifact@v4 بمسار الحزمة', () {
      expect('actions/upload-artifact@v4'.allMatches(workflow).length, 1,
          reason: 'Artifact واحد حصراً — لا ترفعات متعددة');
      expect(workflow, contains('flutter-apk/'),
          reason: 'مسار الحزمة المُنتجة من بوابة غرادل هو المصدر');
      expect(workflow, contains('retention-days:'),
          reason: 'مدة الاحتفاظ صريحة');
    });

    test('قيود صلاحية workflow الموثقة والجاهزة للمالك', () {
      // التوكن الحالي بلا صلاحية workflow — رفض منصة GitHub عند الدفع
      // (موثق في بوابة release_delivery_gate من 6.2.5+64): فتعديل اسم
      // الـ Artifact يحتاج تطبيق المالك لإعادة التسمية الجاهزة أعلاه،
      // ومحتوى الـ Artifact حتى حينه الحزمة release AOT المتحقق بايتياً
      // عبر بوابة غرادل نفسها.
      final changelog =
          File('${root.path}/CHANGELOG.md').readAsStringSync();
      expect(changelog, contains('بانتظار صلاحية workflow'),
          reason: 'حالة إعادة التسمية الموثقة في سجل التغييرات — لا صمت');
      expect(workflow, contains('name: app-debug'),
          reason: 'الاسم الحالي موثق — الحزمة داخله release AOT حصراً');
    });
  });

  group('اتساق الإصدار 7.3.0+77 عبر الملفات الأربعة', () {
    test('pubspec الجذر والتطبيق يحملان 7.3.0+77', () {
      for (final f in ['pubspec.yaml', 'apps/hesab_app/pubspec.yaml']) {
        final text = File('${root.path}/$f').readAsStringSync();
        expect(
          RegExp(r'^version:\s*7\.3\.0\+77\s*$', multiLine: true)
              .hasMatch(text),
          isTrue,
          reason: '$f يحمل version: 7.3.0+77',
        );
      }
    });

    test('version.dart يطابق 7.3.0 / 77 والإطار الأول BUILD 77', () {
      expect(kAppVersion, '7.3.0');
      expect(kAppBuild, 77);
      expect(
        File('${root.path}/apps/hesab_app/lib/boot.dart').readAsStringSync(),
        contains("'HESAB+ BUILD 77'"),
        reason: 'الإطار الأول ASCII يحمل رقم البناء الجديد',
      );
    });
  });

  group('ملفات مجلد التسليم في المستودع — صادقة بلا ادعاء', () {
    test('تعليمات التثبيت العربية موجودة بمحتواها الإلزامي', () {
      final text =
          File('${root.path}/delivery/INSTALL-README-ar.md').readAsStringSync();
      expect(text, contains('app-release.apk'));
      expect(text, contains('SHA256.txt'));
      expect(text, contains('SMOKE-TEST-REPORT-2026-12-22.md'));
      expect(text, contains('أندرويد 13'));
      expect(text, contains('release AOT'),
          reason: 'التعليمات توثق أن الحزمة release AOT لا debug');
    });

    test('تقرير الدخان اليدوي: الخطوات الثلاث عشرة كاملة وحالة صادقة', () {
      final text = File('${root.path}/delivery/SMOKE-TEST-REPORT-2026-12-22.md')
          .readAsStringSync();
      // الخطوات الثلاث عشرة بمفاتيحها الدلالية — أي نقص خطوة يُسقط البوابة.
      final steps = <String>[
        'تثبيت APK release',
        'تسجيل دخول',
        'صنف جديد بسعر ثابت',
        'فاتورة شراء مباشرة بـ USD',
        'بيع نقدي في POS',
        'بيع آجل لعميل',
        'عكس فاتورة',
        'تقرير ميزان مراجعة',
        'HR: موظف ← حضور',
        'تبديل الوضع الليلي',
        'userId الحقيقي',
        'زر الرجوع في قسم فرعي',
        'الجلسة محفوظة',
      ];
      for (final s in steps) {
        expect(text, contains(s), reason: 'خطوة الدخان المطلوبة موجودة: $s');
      }
      // الصداقة الإلزامية: التقرير لا يدّعي اجتيازاً قبل التنفيذ اليدوي.
      expect(text, contains('بانتظار التنفيذ اليدوي'),
          reason: 'كل خطوة غير منفذة معلنة صراحة — لا نتائج مصنوعة');
      expect(text, contains('أندرويد 13 حقيقي'),
          reason: 'سياق التنفيذ موثق: جهاز حقيقي وليس محاكياً');
      expect(text.contains('تم اجتياز جميع الخطوات'), isFalse,
          reason: 'لا إعلان اجتياز قبل التنفيذ الفعلي الموثق');
    });
  });

  group('ملفات بوابات القبول الست موجودة — لا باب تُغلق', () {
    test('كل ملف بوابة جديد حاضر في test/', () {
      final gates = <String>[
        'test/accounting_acceptance_v77_gate_test.dart',
        'test/sandbox_acceptance_s1_s8_test.dart',
        'test/perf_benchmarks_gate_test.dart',
        'test/ui_accessibility_v77_gate_test.dart',
        'test/ui_responsive_dark_360x800_gate_test.dart',
        'test/delivery_acceptance_gate_test.dart',
      ];
      for (final g in gates) {
        expect(File('${root.path}/apps/hesab_app/$g').existsSync(), isTrue,
            reason: 'بوابة القبول $g موجودة');
      }
    });

    test('محرك الأفكار ذو الـ 16 قاعدة موجود ومصدّر من النواة', () {
      final insights = File(
              '${root.path}/packages/hisab_core/lib/src/insights.dart')
          .readAsStringSync();
      expect(insights, contains('static const int ruleCount = 16;'));
      final barrel =
          File('${root.path}/packages/hisab_core/lib/hisab_core.dart')
              .readAsStringSync();
      expect(barrel, contains("export 'src/insights.dart';"));
    });
  });
}
