/// بوابة الاختبارات ضد عودة الشاشة البيضاء الصرفة على الهاتف.
///
/// الشاشة البيضاء الكاملة (بلا شريط عنوان ولا DiagnosticBar ولا شاشة خطأ)
/// تعني أن شجرة التطبيق بأكملها لم تُرسم: إما أن `runApp` لم يُنفَّذ أو أن
/// محرك العرض فشل في تقديم الإطار الأول. هذه الملف يقفل البابين معاً:
///
/// 1. **نقطة الدخول حرفياً:** `main()` الجذري يستدعي الإقلاع مباشرة بلا
///    شرط ولا انتظار ولا عودة قبله، والـ APK يبني فعلاً من الجذر
///    (`flutter { source = "../.." }`) فيصل كود الإصلاح إلى الهاتف.
/// 2. **الإطار البدائي الأول:** `runApp` يُستدعى فوراً بشاشة لا تعتمد على
///    أي شيء («تشخيص: بدأ الإقلاع») — اختبار واجهة يقلع عبر المسار الحرفي
///    للـ APK على هاتف 360×800 ويؤكد ظهوره ثم تركيب اللوحة كاملة بعده.
/// 3. **تعطيل Impeller:** الـ AndroidManifest يحمل `EnableImpeller=false`
///    إلزامياً — عودة العلامة تعيد عطل الشاشة البيضاء على أندرويد 14/15
///    وأجهزة MediaTek/PowerVR، فالاختبار يمنع انزلاقها مجدداً.
library;

import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab/main.dart' as root_entry;
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/diagnostics.dart';

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً كما طُلب.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  group('بوابة نقطة الدخول — main() يستدعي الإقلاع مباشرة بلا مانع', () {
    test('main() الجذري بلا شرط ولا انتظار ولا عودة قبل استدعاء الإقلاع',
        () {
      final src = File('lib/main.dart').readAsStringSync();
      final bodyStart = src.indexOf('void main()');
      expect(bodyStart, greaterThan(0),
          reason: 'الجذر يجب أن يحمل main() الفعلي');
      final body = src.substring(bodyStart);
      final callPos = body.indexOf('bootRootApp();');
      expect(callPos, greaterThan(0),
          reason: 'main() يستدعي bootRootApp() مباشرة');
      final beforeCall = body.substring(0, callPos);
      expect(beforeCall.contains('if ('), isFalse,
          reason: 'لا شرط يمنع الإقلاع قبل استدعائه');
      expect(beforeCall.contains('await '), isFalse,
          reason: 'لا انتظار يؤجّل الإقلاع قبل استدعائه');
      expect(beforeCall.contains('return'), isFalse,
          reason: 'لا عودة مبكرة تلغي الإقلاع');
    });

    test('bootHesabApp تُركّب runApp فوراً قبل أي انتظار أو شرط في النطاق',
        () {
      final src = File('apps/hesab_app/lib/boot.dart').readAsStringSync();
      final fnStart = src.indexOf('Future<void> bootHesabApp()');
      expect(fnStart, greaterThan(0));
      final zoneStart = src.indexOf('runZonedGuarded(', fnStart);
      expect(zoneStart, greaterThan(fnStart));
      final runAppPos = src.indexOf('runApp(', zoneStart);
      expect(runAppPos, greaterThan(zoneStart),
          reason: 'runApp داخل نطاق الإقلاع');
      final firstAwait = src.indexOf('await ', zoneStart);
      final firstIf = src.indexOf('if (', zoneStart);
      expect(runAppPos, lessThan(firstAwait),
          reason: 'الإطار البدائي يُركَّب قبل أي انتظار');
      expect(runAppPos, lessThan(firstIf),
          reason: 'الإطار البدائي يُركَّب بلا شرط قبله');
      final firstRunAppArg =
          src.substring(runAppPos, src.indexOf(');', runAppPos));
      expect(firstRunAppArg, contains('PrimitiveBootScreen'),
          reason: 'أول إطار هو الشاشة البدائية لا التطبيق الكامل');
    });

    test('نقطة دخول APK هي الجذر فعلاً — نفس main.dart المُختبَر حرفياً',
        () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('source = "../.."'),
          reason: 'الـ APK يبني من جذر المستودع — نفس lib/main.dart');
      expect(gradle, contains('com.android.application'),
          reason: 'قابس أندرويد التطبيق مطبَّق فعلاً');
    });

    test('الإصدار 6.0.4+52 مطابق في pubspec الجذر والتطبيق وversion.dart',
        () {
      final rootPub = File('pubspec.yaml').readAsStringSync();
      final appPub = File('apps/hesab_app/pubspec.yaml').readAsStringSync();
      final versionSrc =
          File('apps/hesab_app/lib/version.dart').readAsStringSync();
      expect(
          RegExp(r'^version:\s*6\.0\.4\+52$', multiLine: true).hasMatch(rootPub),
          isTrue,
          reason: 'pubspec الجذر');
      expect(
          RegExp(r'^version:\s*6\.0\.4\+52$', multiLine: true).hasMatch(appPub),
          isTrue,
          reason: 'pubspec التطبيق');
      expect(versionSrc, contains("kAppVersion = '6.0.4'"));
      expect(versionSrc, contains('kAppBuild = 52'));
    });
  });

  group('بوابة تعطيل Impeller — عودة العلامة تعيد الشاشة البيضاء', () {
    test('AndroidManifest يحمل EnableImpeller=false إلزامياً', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      final namePos =
          manifest.indexOf('io.flutter.embedding.android.EnableImpeller');
      expect(namePos, greaterThan(0),
          reason: 'علامة Impeller موجودة في الـ manifest');
      // العنصر ذاتي الإغلاق (/>): القيمة تسبق نهايته مباشرة.
      final metaEnd = manifest.indexOf('/>', namePos);
      expect(metaEnd, greaterThan(namePos));
      final metaElement = manifest.substring(namePos, metaEnd);
      expect(metaElement, contains('android:value="false"'),
          reason: 'Impeller معطَّل صراحة — Skia يرسم الأطر على كل الأجهزة');
    });
  });

  group('بوابة الإطار البدائي — مسار APK الحرفي على هاتف 360×800', () {
    testWidgets('runApp يعمل فوراً بالنص البدائي ثم تُركَّب اللوحة الكاملة',
        (tester) async {
      _phoneView(tester);
      final originalBuilder = ErrorWidget.builder;
      final originalHandler = FlutterError.onError;
      final originalPlatformHandler = PlatformDispatcher.instance.onError;
      addTearDown(() {
        ErrorWidget.builder = originalBuilder;
        FlutterError.onError = originalHandler;
        PlatformDispatcher.instance.onError = originalPlatformHandler;
        kLastUiError.value = null;
        kFatalError.value = null;
        kFatalStack.value = null;
      });

      // الاستدعاء الحرفي الذي ينفذه APK الهاتف.
      root_entry.bootRootApp();
      await tester.pump();

      // النص البدائي ظاهر في الإطار الأول — runApp يعمل والمحرك يرسم.
      expect(find.text('تشخيص: بدأ الإقلاع'), findsOneWidget);
      expect(find.byType(PrimitiveBootScreen), findsOneWidget);
      // لا لوحة ولا شاشة خطأ في هذا الإطار الأول البدائي.
      expect(find.text('لوحة القيادة 2026'), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);

      // اكتمال التهيئة (مخزن → جلسة → بذر) ثم تركيب التطبيق الحقيقي.
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      await tester.pumpAndSettle();

      // الإطار البدائي استُبدل باللوحة الكاملة من نفس مسار الإقلاع.
      expect(find.text('تشخيص: بدأ الإقلاع'), findsNothing);
      expect(find.byType(PrimitiveBootScreen), findsNothing);
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);
      expect(find.text('صندوق الدولار'), findsOneWidget);
      expect(find.textContaining('الحالة: جاهز'), findsOneWidget);
      final ex = tester.takeException();
      expect(ex, isNull, reason: 'لا فيض تخطيط في مسار الإقلاع الحرفي: $ex');
    });
  });
}
