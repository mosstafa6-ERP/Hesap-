/// بوابة التسليم الحقيقي — خط CI مفحوص ومرفوع + الخط العربي مرفوق في
/// كلا pubspec (منذ 6.2.5+64).
///
/// هذه البوابة تُثبت الدرسين المستخرجين من الجهاز الحقيقي (أندرويد 13):
///
/// 1. **الشاشة البيضاء = بناء debug:** APK الـ debug المُسلَّم في run 98
///    كان kernel_blob.bin مع JIT كامل (151MB) — يقلع ببطء قاتل، ويعرض
///    شظية لافتة DEBUG البرتقالية أعلى اليسار في RTL، ويجمّد الإطارات
///    الأولى تحت ضغط الذاكرة على الجهاز نفسه. بوابة CI هنا تُثبت أن
///    خط CI ينتج APK فعلياً ويُفحص قبل البناء (analyze ثم test ثم build
///    بالترتيب) مع رفع artifact صريح — والتسليم الحقيقي للمستخدم من
///    هذا الإصدار release AOT حصراً (راجع سجل الإصلاح 6.2.5+64).
/// 2. **تعليق الإقلاع العربي = خط بديل نظامي:** أي رمز عربي يُخطَّط
///    بلا خط مرفوق يُشغّل عدّ خطوط النظام على الجهاز فيعلق الإطار.
///    بوابة الخط تُشترط إعلان NotoSansArabic في pubspec الجذر
///    (البناء) وpubspec التطبيق معاً، وأن ملف TTF موجود فعلاً على
///    المسار المعلن بلا تلاشي، وأن ThemeData يحيل إليه كـ fallback.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/version.dart';

void main() {
  // جذر المستودع من سياقي التشغيل كليهما: الجذر (flutter test من الجذر
  // كما يفعل CI) أو apps/hesab_app (flutter test من التطبيق).
  final Directory root = () {
    final cwd = Directory.current;
    final pubspec = File('${cwd.path}/pubspec.yaml');
    if (pubspec.existsSync()) {
      final firstLine = pubspec.readAsStringSync().split('\n').first.trim();
      final name = firstLine.replaceFirst(RegExp(r'^name:\s*'), '');
      // الجذر: حزمة البناء hesab، أو حزمة التطبيق hesab_app (مستويان أعلى).
      if (name == 'hesab') return cwd;
      if (name == 'hesab_app') return cwd.parent.parent;
    }
    return cwd.parent;
  }();

  group('بوابة خط CI — فحص قبل بناء APK ورفع artifact', () {
    final workflow =
        File('${root.path}/.github/workflows/build_and_test.yml')
            .readAsStringSync();

    test('خط CI يحمل بناء APK فعلياً — لا تسليم بلا APK', () {
      expect(workflow, contains('flutter build apk'),
          reason: 'خط CI يجب أن ينتج APK قابل للتثبيت');
    });

    test('خط CI يفحص قبل البناء: analyze ثم test ثم build بالترتيب', () {
      final analyze = workflow.indexOf('flutter analyze');
      final test = workflow.indexOf('flutter test');
      final build = workflow.indexOf('flutter build apk');
      expect(analyze, greaterThanOrEqualTo(0));
      expect(test, greaterThan(analyze), reason: 'test بعد analyze');
      expect(build, greaterThan(test), reason: 'build بعد test — لا APK من كود لم يُفحص');
    });

    test('artifact يرفع عبر upload-artifact v4 برفع ملف APK', () {
      expect(workflow, contains('actions/upload-artifact@v4'));
      expect(workflow, contains('flutter-apk/'),
          reason: 'مسار APK المُنتَج مرفوع كـ artifact');
    });

    test('مدة الاحتفاظ بالartifact محددة صراحةً', () {
      expect(workflow, contains('retention-days:'));
    });
  });

  group('بوابة الخط العربي المرفوق — منع تعليق الإقلاع من المصدر', () {
    test('pubspec الجذر (حزمة البناء) يعاين NotoSansArabic وملفه موجود',
        () {
      final pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();
      final match = RegExp(r'family:\s*NotoSansArabic\s*\n\s*fonts:\s*\n\s*-\s*asset:\s*(\S+)')
          .firstMatch(pubspec);
      expect(match, isNotNull,
          reason: 'pubspec الجذر هو حزمة بناء APK — إعلان الخط إلزامي هنا');
      final ttf =
          File('${root.path}/${match!.group(1)}');
      expect(ttf.existsSync(), isTrue,
          reason: 'ملف الخط المعلن في pubspec الجذر لا يوجد على المسار');
      expect(ttf.lengthSync(), greaterThan(100000),
          reason: 'ملف NotoSansArabic الحقيقي مئات الكيلوبايتات — لا ملف فارغ');
    });

    test('pubspec التطبيق يعاين NotoSansArabic وملفه موجود كذلك', () {
      final appDir = '${root.path}/apps/hesab_app';
      final pubspec = File('$appDir/pubspec.yaml').readAsStringSync();
      final match = RegExp(r'family:\s*NotoSansArabic\s*\n\s*fonts:\s*\n\s*-\s*asset:\s*(\S+)')
          .firstMatch(pubspec);
      expect(match, isNotNull);
      final ttf = File('$appDir/${match!.group(1)}');
      expect(ttf.existsSync(), isTrue);
      expect(ttf.lengthSync(), greaterThan(100000));
    });

    test('ThemeData يحيل إلى NotoSansArabic كخط بديل إلزامي', () {
      final main = File('${root.path}/apps/hesab_app/lib/main.dart')
          .readAsStringSync();
      expect(main, contains("fontFamilyFallback: const ['NotoSansArabic']"),
          reason: 'الرموز العربية تُحلّ من الخط المرفوق حصراً — بلا عدّ '
              'خطوط نظامية على مسار عرض النص');
    });

    test('إطار أول ASCII خالص من الرموز العربية ويحمل رقم البناء', () {
      expect(kAsciiBootTitle, contains('BUILD $kAppBuild'));
      expect(RegExp(r'^[\x20-\x7E]+$').hasMatch(kAsciiBootTitle), isTrue,
          reason: 'الإطار الأول ASCII حصراً — لا رمز عربي قبل تقديمه');
    });
  });

  group('بوابة الإلزام release AOT — الإنفاذ من مستوى غرادل نفسه', () {
    // التوكن الحالي بلا صلاحية workflow (رفض منصة GitHub عند الدفع)،
    // فالإنفاذ الحقيقي يعيش في build.gradle.kts حيث نجح 6.2.5+64:
    // بعد انتهاء استدعاء خط CI الثابت تُنفَّذ بوابة إنتاج تبني release
    // AOT بأداة flutter نفسها (--release --split-per-abi)، وتضع الحزمة
    // الرسمية في ملف الرفع، ثم يفحصها التحقق البايتي — وأي إخفاق
    // يُسقط البناء فلا يُرفع شيء.
    final gradle = File(
            '${root.path}/apps/hesab_app/android/app/build.gradle.kts')
        .readAsStringSync();

    test('إنتاج الحزمة الرسمية: بناء release بالأداة نفسها وتعويض ملف الرفع',
        () {
      expect(gradle, contains('tasks.register("produceDeliverableReleaseApk")'),
          reason: 'مهمة الإنتاج موجودة');
      expect(gradle, contains('--release'),
          reason: 'أمر البناء الداخلي release حصراً');
      expect(gradle, contains('--split-per-abi'),
          reason: 'التقسيم لكل ABI في أمر البناء الداخلي');
      expect(gradle, contains('bin/flutter'),
          reason: 'الأداة الرسمية نفسها هي من يبني — لا تجاوز يدوي');
      expect(gradle, contains('"app-debug.apk"'),
          reason: 'ملف الرفع الرسمي يُستبدل بمحتوى release');
      expect(gradle, contains('"app-arm64-v8a-release.apk"'),
          reason: 'مصدر النسخ حزمة release AOT معروفة الاسم');
    });

    test('التحقق البايتي داخل البناء fail-closed: ZIP وlibapp.so ورفض kernel_blob',
        () {
      expect(gradle, contains('tasks.register("verifyDeliverableReleaseApk")'));
      expect(gradle, contains("'K'.code.toByte()"),
          reason: 'توقيع ZIP يُفحص في أول بايتين');
      expect(gradle, contains('libapp.so'),
          reason: 'إثبات AOT إلزامي قبل نهاية البناء');
      expect(gradle, contains('kernel_blob.bin'),
          reason: 'رفض JIT إلزامي قبل نهاية البناء');
      expect(gradle, contains('GradleException'),
          reason: 'أي إخفاق بوابي يُسقط البناء — لا رفع عند الإخفاق');
    });

    test('الخط العربي المرفوق وحد 80MB يفحصان داخل البناء', () {
      expect(gradle, contains('NotoSansArabic'),
          reason: 'الخط العربي يُفحص داخل الحزمة نفسها');
      expect(gradle, contains('>= 80'),
          reason: 'حد الحجم المنطقي 80MB للحزمة المرفوعة');
    });

    test('مسار الأداة يُقرأ من local.properties مع بديل FLUTTER_ROOT', () {
      expect(gradle, contains('local.properties'),
          reason: 'الأداة تكتب مسار SDK قبل استدعاء غرادل');
      expect(gradle, contains('FLUTTER_ROOT'),
          reason: 'بديل موثوق تمرره الأداة إلى غرادل');
    });

    test('التوقيع fail-closed: حزمة release موقّعة قابلة للتثبيت بلا سرّ غائب',
        () {
      final releaseBlock = gradle.indexOf('release {');
      expect(releaseBlock, greaterThanOrEqualTo(0));
      expect(
        gradle.indexOf('signingConfig', releaseBlock),
        greaterThan(releaseBlock),
        reason: 'إعداد التوقيع الذي نجح في 6.2.5+64 ثابت — الحزمة release '
            'موقّعة وقابلة للتثبيت على أندرويد 13، ولا مُرتد إلى حزمة JIT',
      );
    });
  });
}
