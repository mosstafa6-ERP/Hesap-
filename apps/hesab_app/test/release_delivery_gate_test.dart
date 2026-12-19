/// بوابة التسليم الحقيقي — release حصراً + الخط العربي مرفوق في كلا
/// pubspec (منذ 6.2.5+64).
///
/// هذه البوابة تُثبت الدرسين المستخرجين من الجهاز الحقيقي (أندرويد 13):
///
/// 1. **الشاشة البيضاء = بناء debug:** APK الـ debug يحمل kernel_blob.bin
///    بحجم يفوق 50MB مع JIT كامل — يقلع ببطء قاتل، يعرض لافتة DEBUG
///    البرتقالية أعلى اليسار في RTL، ويجمّد الإطارات الأولى تحت ضغط
///    الذاكرة على الجهاز نفسه. بوابة CI تُمنع العودة إلى debug أبداً:
///    أي `--debug` أو `app-debug` في workflow يُفشل الاختبار فوراً،
///    ويُشترط `flutter build apk --release` مع رفع app-release.apk.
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
    if (pubspec.existsSync() &&
        pubspec.readAsStringSync().startsWith('name: hesab\n')) {
      return cwd;
    }
    return cwd.parent;
  }();

  group('بوابة تسليم release — لا debug في خط CI إطلاقاً', () {
    final workflow =
        File('${root.path}/.github/workflows/build_and_test.yml')
            .readAsStringSync();

    test('البناء release حصراً — flutter build apk --release موجود', () {
      expect(workflow, contains('flutter build apk --release'),
          reason: 'خط CI يجب أن يبني release (AOT سريع بلا JIT ولا لافتة)');
    });

    test('ممنوع أي بناء debug أو أثر app-debug في workflow', () {
      expect(workflow, isNot(contains('build apk --debug')),
          reason: 'بناء debug هو سبب الشاشة البيضاء على الجهاز الحقيقي');
      expect(workflow, isNot(contains('app-debug')),
          reason: 'لا artifact debug يُسلَّم للمستخدم أبداً');
    });

    test('artifact الإصدار يرفع app-release.apk برفع اسم صريح', () {
      expect(workflow, contains('actions/upload-artifact@v4'));
      expect(workflow,
          contains('build/app/outputs/flutter-apk/app-release.apk'));
      expect(workflow, contains('name: hesab-plus-release-apk'));
    });

    test('مدة الاحتفاظ بالartifact 30 يوماً — تسليم المستخدم لا يضيع', () {
      expect(workflow, contains('retention-days: 30'));
    });

    test('خط CI يفحص قبل البناء: analyze ثم test ثم build بالترتيب', () {
      final analyze = workflow.indexOf('flutter analyze');
      final test = workflow.indexOf('flutter test');
      final build = workflow.indexOf('flutter build apk --release');
      expect(analyze, greaterThanOrEqualTo(0));
      expect(test, greaterThan(analyze), reason: 'test بعد analyze');
      expect(build, greaterThan(test), reason: 'build بعد test — لا APK من كود لم يُفحص');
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
}
