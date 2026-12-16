/// بوابة الاختبارات ضد عودة الشاشة البيضاء الصرفة على الهاتف.
///
/// الشاشة البيضاء الكاملة (بلا شريط عنوان ولا DiagnosticBar ولا شاشة خطأ)
/// تعني أن شجرة التطبيق بأكملها لم تُرسم: إما أن `runApp` لم يُنفَّذ أو أن
/// محرك العرض فشل في تقديم الإطار الأول. الجولة 6.0.5+53 تجربة عزل حاسمة
/// (Bare-Metal Boot Test): main() الجذري متزامن بسيط جداً يرسم شاشة حمراء
/// بنص «BOOT TEST 6.0.5 — OK» بلا أي اعتماد. هذه الملف يقفل الأبواب كلها:
///
/// 1. **نقطة الدخول البدائية حرفياً:** main() الجذري وmain حزمة التطبيق
///    يستدعيان `runApp` مباشرة بعد `ensureInitialized` بلا شرط ولا انتظار
///    ولا عودة ولا أي اعتماد على AppState/bootHesabApp.
/// 2. **مسار البناء الوحيد:** الـ APK يبني من الجذر حصراً
///    (`flutter { source = "../.." }`) والـ workflow يعمل من الجذر بلا
///    working-directory ولا cd إلى apps — فالإصلاح يصل إلى الهاتف فعلاً.
/// 3. **تعطيل Impeller:** الـ AndroidManifest يحمل `EnableImpeller=false`
///    إلزامياً — عودة العلامة تعيد عطل الشاشة البيضاء.
/// 4. **تحصين الإقلاع الحقيقي:** bootHesabApp يركّب الإطار البدائي قبل أي
///    تهيئة، ويلف كل خطوات التهيئة في try/catch يعرض الشاشة الحمراء عبر
///    runApp مباشرة، والتهيئة الوحيدة عنده (لا initialize مزدوج).
/// 5. **اختبار واجهة للإقلاع البدائي نفسه:** استدعاء main() الحرفي (نفس ما
///    ينفذه APK الهاتف) يؤكد ظهور نص BOOT TEST 6.0.5 — OK وشاشة حمراء
///    بلا أي استثناء.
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

/// نص اختبار الإقلاع البدائي — يجب أن يطابق نص main() حرفياً.
const String kBootTestText = 'BOOT TEST 6.0.5 — OK';

void main() {
  group('بوابة الإقلاع البدائي — main() يرسم شاشة حمراء بلا أي اعتماد', () {
    test('main() الجذري بدائي متزامن: runApp مباشرة بلا شرط ولا انتظار '
        'ولا عودة ولا اعتماد على الإقلاع الحقيقي', () {
      final src = File('lib/main.dart').readAsStringSync();
      final bodyStart = src.indexOf('void main()');
      expect(bodyStart, greaterThan(0),
          reason: 'الجذر يجب أن يحمل main() الفعلي');
      final body = src.substring(bodyStart);
      final ensurePos = body.indexOf('WidgetsFlutterBinding.ensureInitialized');
      expect(ensurePos, greaterThan(0),
          reason: 'main() يبدأ بضبط الربط قبل أي واجهة');
      final runAppPos = body.indexOf('runApp(');
      expect(runAppPos, greaterThan(ensurePos),
          reason: 'runApp يأتي مباشرة بعد ensureInitialized');
      final beforeRunApp = body.substring(0, runAppPos);
      expect(beforeRunApp.contains('if ('), isFalse,
          reason: 'لا شرط يمنع الرسم قبل runApp');
      expect(beforeRunApp.contains('await '), isFalse,
          reason: 'لا انتظار يؤجّل الرسم قبل runApp');
      expect(beforeRunApp.contains('return'), isFalse,
          reason: 'لا عودة مبكرة تلغي الرسم');
      // لا اعتماد إطلاقاً على الإقلاع الحقيقي أو الحالة — عزل كامل.
      // الفحص على جسم main() حصراً (بعد إزالة التعليقات التوثيقية التي
      // قد تذكر الأسماء شرحاً) لا على الملف كله.
      final codeBody = body
          .split('\n')
          .map((line) => line.contains('//')
              ? line.substring(0, line.indexOf('//'))
              : line)
          .join('\n');
      expect(codeBody.contains('bootRootApp'), isFalse,
          reason: 'نقطة الإقلاع البدائية لا تستدعي bootRootApp');
      expect(codeBody.contains('bootHesabApp'), isFalse,
          reason: 'نقطة الإقلاع البدائية لا تستدعي bootHesabApp');
      expect(codeBody.contains('AppState'), isFalse,
          reason: 'نقطة الإقلاع البدائية لا تعتمد على AppState');
      expect(src.contains(kBootTestText), isTrue,
          reason: 'نص BOOT TEST حرفياً في main الجذري الذي يبنيه CI');
    });

    test('main() حزمة التطبيق بدائي مطابق للجذر حرفياً', () {
      final src =
          File('apps/hesab_app/lib/main.dart').readAsStringSync();
      final bodyStart = src.indexOf('void main()');
      expect(bodyStart, greaterThan(0));
      final body = src.substring(bodyStart);
      expect(body.contains('WidgetsFlutterBinding.ensureInitialized'), isTrue);
      expect(body.indexOf('runApp('), greaterThan(0));
      expect(body.contains(kBootTestText), isTrue,
          reason: 'نص BOOT TEST حرفياً في main التطبيق أيضاً');
      // لا استدعاء للإقلاع الحقيقي من نقطة الدخول — العزل كامل هنا أيضاً.
      final beforeRunApp = body.substring(0, body.indexOf('runApp('));
      expect(beforeRunApp.contains('bootHesabApp'), isFalse,
          reason: 'main التطبيق لا يستدعي bootHesabApp في وضع العزل');
    });

    testWidgets('استدعاء main() الجذري الحرفي (مسار APK نفسه) يرسم شاشة '
        'حمراء بنص BOOT TEST داخل حدود هاتف 360×800', (tester) async {
      _phoneView(tester);

      // الاستدعاء الذي ينفذه APK الهاتف حرفياً.
      root_entry.main();
      await tester.pump();

      // الشاشة الحمراء والنص الثابت ظاهران في الإطار الأول: runApp يعمل
      // والمحرك يرسم بلا أي شرط أو انتظار أو اعتماد.
      expect(find.text(kBootTestText), findsOneWidget);
      expect(find.byType(Scaffold), findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(scaffold.backgroundColor, Colors.red,
          reason: 'خلفية اختبار الإقلاع البدائي حمراء تماماً');
      expect(find.byType(PrimitiveBootScreen), findsNothing,
          reason: 'وضع العزل لا يركّب أي شاشة من الإقلاع الحقيقي');
      expect(find.text('لوحة القيادة 2026'), findsNothing);

      final ex = tester.takeException();
      expect(ex, isNull, reason: 'لا فيض تخطيط في الإطار البدائي: $ex');
    });
  });

  group('بوابة مسار البناء — APK يُبنى من الجذر حصراً والـ workflow ثابت', () {
    test('نقطة دخول APK هي الجذر فعلاً — نفس main.dart المُختبَر حرفياً', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('source = "../.."'),
          reason: 'الـ APK يبني من جذر المستودع — نفس lib/main.dart');
      expect(gradle, contains('com.android.application'),
          reason: 'قابس أندرويد التطبيق مطبَّق فعلاً');
    });

    test('workflow البناء يعمل من الجذر بلا working-directory ولا cd إلى apps',
        () {
      final raw = File('.github/workflows/build_and_test.yml')
          .readAsStringSync();
      // الفحص البنيوي: التعليقات (#) مستبعدة حتى لا يطارد النص شرحه لنفسه.
      final wf = raw
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('#'))
          .join('\n');
      expect(wf.contains('working-directory'), isFalse,
          reason: 'الجذر هو مشروع أندرويد البناء الوحيد — تحويل الدليل '
              'إلى apps/hesab_app (بلا مجلد android) يكسر البناء نهائياً');
      expect(wf.contains('cd apps'), isFalse,
          reason: 'لا انتقال لدليل التطبيق في أي خطوة بناء');
      expect(wf.contains('flutter build apk'), isTrue,
          reason: 'خطوة بناء APK موجودة في الـ workflow');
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

  group('بوابة تحصين الإقلاع الحقيقي — bootHesabApp لا شاشة بيضاء فيه', () {
    test('الإطار البدائي قبل أي تهيئة، وكل التهيئة في try/catch يعرض '
        'الشاشة الحمراء عبر runApp مباشرة', () {
      final src = File('apps/hesab_app/lib/boot.dart').readAsStringSync();
      final fnStart = src.indexOf('Future<void> bootHesabApp()');
      expect(fnStart, greaterThan(0));
      final zoneStart = src.indexOf('runZonedGuarded(', fnStart);
      expect(zoneStart, greaterThan(fnStart));
      final runAppPos = src.indexOf('runApp(', zoneStart);
      expect(runAppPos, greaterThan(zoneStart),
          reason: 'runApp داخل نطاق الإقلاع');
      final installPos = src.indexOf('installDiagnostics()', zoneStart);
      final statePos = src.indexOf('AppState()', zoneStart);
      final firstAwait = src.indexOf('await ', zoneStart);
      final firstIf = src.indexOf('if (', zoneStart);
      expect(runAppPos, lessThan(installPos),
          reason: 'الإطار البدائي يُركَّب قبل تركيب طبقة التشخيص');
      expect(runAppPos, lessThan(statePos),
          reason: 'الإطار البدائي يُركَّب قبل إنشاء الحالة');
      expect(runAppPos, lessThan(firstAwait),
          reason: 'الإطار البدائي يُركَّب قبل أي انتظار');
      expect(runAppPos, lessThan(firstIf),
          reason: 'الإطار البدائي يُركَّب بلا شرط قبله');
      final firstRunAppArg =
          src.substring(runAppPos, src.indexOf(');', runAppPos));
      expect(firstRunAppArg, contains('PrimitiveBootScreen'),
          reason: 'أول إطار هو الشاشة البدائية لا التطبيق الكامل');

      // try/catch واحد يلف كل خطوات التهيئة، وأي فشل يعرض الشاشة الحمراء
      // عبر runApp مباشرة (لا ValueNotifier قبل وجود شجرة واجهة).
      final tryPos = src.indexOf('try {', zoneStart);
      final catchPos = src.indexOf('} catch', tryPos);
      expect(tryPos, greaterThan(runAppPos), reason: 'try يلف التهيئة');
      expect(catchPos, greaterThan(tryPos));
      final initInTry = src.indexOf('await state.initialize()', tryPos);
      expect(initInTry, greaterThan(tryPos));
      expect(initInTry, lessThan(catchPos),
          reason: 'state.initialize داخل try/catch الإقلاع');
      final catchBody = src.substring(
          catchPos, src.indexOf('}', src.indexOf('runApp(FatalErrorScreen', catchPos)));
      expect(catchBody, contains('runApp(FatalErrorScreen'),
          reason: 'الفشل يعرض شاشة حمراء عبر runApp مباشرة');
    });

    test('التهيئة الوحيدة في bootHesabApp — لا استدعاء initialize مزدوج '
        'من RootShell.initState', () {
      final shellSrc =
          File('apps/hesab_app/lib/main.dart').readAsStringSync();
      final initStateStart = shellSrc.indexOf('void initState()');
      expect(initStateStart, greaterThan(0));
      final initStateEnd = shellSrc.indexOf('}', initStateStart);
      final initStateBody =
          shellSrc.substring(initStateStart, initStateEnd);
      expect(initStateBody.contains('state.initialize()'), isFalse,
          reason: 'RootShell لا يستدعي initialize — التهيئة الوحيدة في '
              'bootHesabApp (كانت مزدوجة: إقلاع + هيكل)');
      final bootSrc = File('apps/hesab_app/lib/boot.dart').readAsStringSync();
      expect(bootSrc, contains('await state.initialize()'),
          reason: 'التهيئة الوحيدة موجودة في نقطة الإقلاع');
    });

    testWidgets('مسار الإقلاع الحقيقي: الإطار البدائي أولاً ثم اللوحة '
        'الكاملة على هاتف 360×800 (يُستعاد بعد نجاح عزل BOOT TEST)',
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

      // الاستدعاء الحرفي لنقطة الإقلاع الحقيقية (ستعود main بعد نجاح العزل).
      bootHesabApp();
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
      expect(ex, isNull, reason: 'لا فيض تخطيط في مسار الإقلاع الحقيقي: $ex');
    });
  });

  group('بوابة الإصدار والبناء 6.0.5+53', () {
    test('الإصدار 6.0.5+53 مطابق في pubspec الجذر والتطبيق وversion.dart', () {
      final rootPub = File('pubspec.yaml').readAsStringSync();
      final appPub = File('apps/hesab_app/pubspec.yaml').readAsStringSync();
      final versionSrc =
          File('apps/hesab_app/lib/version.dart').readAsStringSync();
      expect(
          RegExp(r'^version:\s*6\.0\.5\+53$', multiLine: true).hasMatch(rootPub),
          isTrue,
          reason: 'pubspec الجذر');
      expect(
          RegExp(r'^version:\s*6\.0\.5\+53$', multiLine: true).hasMatch(appPub),
          isTrue,
          reason: 'pubspec التطبيق');
      expect(versionSrc, contains("kAppVersion = '6.0.5'"));
      expect(versionSrc, contains('kAppBuild = 53'));
    });
  });
}
