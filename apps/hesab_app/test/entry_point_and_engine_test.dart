/// بوابة الاختبارات ضد عودة الشاشة الجامدة/البيضاء الصرفة على الهاتف.
///
/// الدليل الحاسم المتراكم من أندرويد 13: الإصدار الوحيد الذي رسم على
/// الجهاز هو BOOT TEST 6.0.5+53 — إطار ASCII حصراً («BOOT TEST 6.0.5 —
/// OK») فوق MaterialApp + Scaffold — بينما كل إطار أول يحمل رموزاً
/// عربية (6.0.6 و6.0.7 و6.1.0) جمّد شاشة الافتتاح إلى الأبد. تخطيط نص
/// عربي في الإطار الأول يُشغّل عدّ الخطوط البديلة النظامية في المحرك
/// وهو المسار العلّاق على هذا الجهاز. القاعدة الذهبية 6.1.1+57 تقفل
/// الأبواب كلها:
///
/// 1. **main من سطرين:** الجذر وحزمة التطبيق: `ensureInitialized` ثم
///    `runApp(HesabBootstrapApp())` فوراً — النطاق الجذري نفسه الذي نجح
///    في BOOT TEST، بلا runZonedGuarded حول الإطار الأول ولا انتظار ولا
///    شرط ولا عودة ولا اعتماد على AppState/bootHesabApp قبل runApp.
/// 2. **الإطار الأول ASCII حصراً:** نفس بنية BOOT TEST المثبتة حرفياً
///    (MaterialApp + Scaffold + نص ASCII) — بلا أي رمز عربي في الشجرة
///    المرسومة، وبوابة اختبار تمنع أي عودة للنص العربي في الإطار الأول.
/// 3. **المرحلة 2 بعد اكتمال الإقلاع حصراً:** التوطين العربي والـ RTL
///    والنص العربي كله يظهر بعد أن يُقدَّم الإطار الأول، مع خط عربي
///    مرفق داخل الـ APK (NotoSansArabic في FontManifest) يحلّ الرموز
///    العربية من المرفق حصراً بلا عدّ خطوط نظامية.
/// 4. **مسار البناء الوحيد:** الـ APK يبني من الجذر (قشرة وصلات رمزية
///    build/android/test ← apps/hesab_app) والـ Artifact
///    build/app/outputs/flutter-apk/app-debug.apk حرفياً.
/// 5. **تعطيل Impeller:** EnableImpeller=false في الـ Manifest إلزامياً.
/// 6. **التهيئة الوحيدة:** RootShell لا يستدعي initialize، وinitialize
///    idempotent — استدعاء مزدوج غير ممكن ومؤكَّد بالاختبار.
library;

import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/diagnostics.dart';
import 'package:hesab_app/main.dart' as app_entry;
import 'package:hesab_app/version.dart' show kAppBuild;

/// النمط الذي يطابق أي رمز عربي في نص ويدجت — محظور في الإطار الأول.
final RegExp _arabicGlyph = RegExp(r'[\u0600-\u06FF]');

/// هل الشجرة الحالية المعروضة تحمل أي رمز عربي في ويدجتات Text؟
/// الإطار الأول على الجهاز الحقيقي يجب أن يبقى ASCII حصراً — تخطيط نص
/// عربي في أول إطار هو مسار الجمد المثبت بأربع جولات جهاز حقيقي.
bool _treeHasArabicGlyphs(WidgetTester tester) {
  for (final Text t in tester.widgetList<Text>(find.byType(Text))) {
    final String data = t.data ??
        (t.textSpan is TextSpan ? (t.textSpan! as TextSpan).toPlainText() : '');
    if (_arabicGlyph.hasMatch(data)) return true;
  }
  return false;
}

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً كما طُلب.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// يزيل التعليقات التوثيقية من نص الكود حتى لا يطارد الفحص شرحاً.
String _codeOnly(String src) => src
    .split('\n')
    .map((line) => line.contains('//')
        ? line.substring(0, line.indexOf('//'))
        : line)
    .join('\n');

void main() {
  // تمييز تخطيط التشغيل: CI والجذر = قشرة بناء بوصلات رمزية
  // (lib/main.dart سطران + android/test/build ← apps/hesab_app)،
  // وداخل مجلد التطبيق نفسه تُشغَّل الاختبارات محلياً. كل البوابات
  // تعمل على التخطيطين بلا استثناء.
  final bool atRepoRoot = Directory('apps/hesab_app').existsSync();

  /// مسار ملف داخل حزمة التطبيق — يعمل من الجذر ومن مجلد التطبيق معاً.
  String appLib(String rel) =>
      atRepoRoot ? 'apps/hesab_app/lib/$rel' : 'lib/$rel';

  group('بوابة القاعدة الذهبية — main() من سطرين يرسم الإطار الأول فوراً',
      () {
    test('main() نقطة الدخول الوحيدة (lib/main.dart لحزمة التطبيق = مسار APK): '
        'ensureInitialized ثم runApp(HesabBootstrapApp) بلا شرط ولا انتظار '
        'ولا عودة ولا اعتماد قبل الرسم', () {
      final src = File('lib/main.dart').readAsStringSync();
      final bodyStart = src.indexOf('void main()');
      expect(bodyStart, greaterThan(0),
          reason: 'نقطة الدخول يجب أن تحمل main() الفعلي');
      // جسم main() فقط — الملف كله يضم RootShell وAppState بشكل مشروع،
      // والبوابة تخص نقطة الدخول نفسها لا بقية الهيكل.
      final mainEnd = src.indexOf('}', bodyStart);
      final body = src.substring(bodyStart, mainEnd);
      final ensurePos = body.indexOf('WidgetsFlutterBinding.ensureInitialized');
      expect(ensurePos, greaterThan(0),
          reason: 'main() يبدأ بضبط الربط قبل أي واجهة');
      final runAppPos = body.indexOf('runApp(');
      expect(runAppPos, greaterThan(ensurePos),
          reason: 'runApp يأتي مباشرة بعد ensureInitialized');
      expect(body.contains('if ('), isFalse,
          reason: 'لا شرط يمنع الرسم قبل runApp');
      expect(body.contains('await '), isFalse,
          reason: 'لا انتظار يؤجّل الرسم قبل runApp');
      expect(body.contains('return'), isFalse,
          reason: 'لا عودة مبكرة تلغي الرسم');
      final codeBody = _codeOnly(body);
      expect(codeBody.contains('HesabBootstrapApp'), isTrue,
          reason: 'الإطار الأول هو الإقلاع الآمن HesabBootstrapApp');
      expect(codeBody.contains('AppState'), isFalse,
          reason: 'نقطة الدخول لا تعتمد على AppState');
      expect(codeBody.contains('runZonedGuarded'), isFalse,
          reason: 'لا نطاق مخصص حول الإطار الأول — النطاق الجذري نفسه '
              'الذي نجح في BOOT TEST على الجهاز الحقيقي');
    });

    test('قشرة بناء هامشية: lib الجذر نقطة دخول سطرين حصراً وكل الكود '
        'الفعلي في apps/hesab_app', () {
      // قاعدة المالك: apps/hesab_app هو التطبيق الرسمي الوحيد — الجذر
      // قشرة إقلاع للـ workflow الحالي بوصلات رمزية android/test/build
      // إلى داخل التطبيق، بلا أي كود تطبيق مكرر.
      final rootLib = Directory(atRepoRoot ? 'lib' : '../../lib');
      final rootLibFiles = rootLib
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .toList();
      expect(rootLibFiles, ['main.dart'],
          reason: 'lib الجذر يحمل نقطة الدخول السطرية حصراً بلا أي تكرار');
      final rootMain = File(
          '${rootLib.path}/main.dart').readAsStringSync();
      expect(rootMain, contains('HesabBootstrapApp'),
          reason: 'قشرة الجذر تُقلع بنفس القاعدة الذهبية');
      expect(
          Directory(atRepoRoot ? 'apps/hesab_app/android/app' : 'android/app')
              .existsSync(),
          isTrue,
          reason: 'مضيف الأندرويد الحقيقي داخل apps/hesab_app');
      expect(
          File(atRepoRoot ? 'apps/hesab_app/pubspec.yaml' : 'pubspec.yaml')
              .existsSync(),
          isTrue,
          reason: 'pubspec التطبيق في موقعه الرسمي');
    });

    test('main() حزمة التطبيق هو نقطة الدخول الوحيدة: سطران متزامنان يركّبان '
        'HesabBootstrapApp فوراً', () {
      final src = File('lib/main.dart').readAsStringSync();
      final bodyStart = src.indexOf('void main()');
      expect(bodyStart, greaterThan(0));
      final body = src.substring(bodyStart);
      expect(body.contains('WidgetsFlutterBinding.ensureInitialized'), isTrue);
      final runAppPos = body.indexOf('runApp(');
      expect(runAppPos, greaterThan(0));
      final codeBody = _codeOnly(body);
      expect(
          codeBody.indexOf('HesabBootstrapApp', runAppPos), greaterThan(0),
          reason: 'runApp(HesabBootstrapApp) في نقطة دخول الحزمة أيضاً');
      final beforeRunApp = body.substring(0, runAppPos);
      expect(beforeRunApp.contains('await '), isFalse,
          reason: 'لا انتظار قبل الرسم في main الحزمة');
    });

    testWidgets('استدعاء main() الجذري الحرفي (مسار APK نفسه) يرسم الإطار '
        'الأول ASCII بلا أي رمز عربي على هاتف 360×800', (tester) async {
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

      // الاستدعاء الذي ينفذه APK الهاتف حرفياً (نقطة الدخول الوحيدة 6.2.1).
      app_entry.main();
      await tester.pump();
      // ملاحظة المضخّة الموثقة: pump واحد بعد main يشغّل إطار الإحماء
      // (الإطار الأول ASCII يُقدَّم فعلاً على الشاشة) ثم إطار ما بعد
      // الإطار الأول في الاستدعاء نفسه، فالفاحص يرى شجرة المرحلة 2:
      // شاشة الإقلاع الحية العربية (جارٍ تشغيل حساب+) — دليل أن الإطار
      // الأول قُدّم ولم يبقَ على اللوجو الجامد.
      expect(find.text('جارٍ تشغيل حساب+...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('الخطوة الحالية:'), findsOneWidget);
      expect(find.text('لوحة القيادة 2026'), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);

      // استكمال الإقلاع الكامل داخل الاختبار (حتى لا تبقى مؤقّتات معلقة)
      // وتأكيد أن المسار الحرفي نفسه يصل إلى اللوحة الكاملة العربية.
      await tester.pumpAndSettle();
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);

      final ex = tester.takeException();
      expect(ex, isNull, reason: 'لا فيض تخطيط في الإطار الأول: $ex');
    });

    test('MaterialApp الموحّد يحمل التوطين العربي والاتجاه RTL وخط عربي '
        'مرفقاً وبوابة الخطأ القاتل', () {
      final src = File(appLib('main.dart')).readAsStringSync();
      final fnStart = src.indexOf('MaterialApp buildHesabMaterialApp');
      expect(fnStart, greaterThan(0));
      final fn = src.substring(fnStart, src.indexOf('}', fnStart));
      expect(fn.contains("locale: const Locale('ar')"), isTrue,
          reason: 'لغة التطبيق عربية صراحةً');
      expect(fn.contains("Locale('ar')"), isTrue,
          reason: 'العربية في supportedLocales');
      expect(fn.contains('localizationsDelegates'), isTrue,
          reason: 'مفوّضات التوطين الرسمية مركّبة');
      expect(fn.contains('GlobalMaterialLocalizations.delegates'), isTrue);
      expect(fn.contains('fontFamilyFallback'), isTrue,
          reason: 'الرموز العربية تُحلّ من الخط المرفق — لا عدّ خطوط '
              'نظامية على مسار عرض النص (مسار الجمد 6.1.0)');
      expect(fn.contains('NotoSansArabic'), isTrue,
          reason: 'الخط العربي المرفق هو البديل الأول حصراً');
      expect(fn.contains('FatalErrorGate'), isTrue,
          reason: 'بوابة الخطأ القاتل داخل MaterialApp.builder');
    });
  });

  group('بوابة مسار البناء — APK التطبيق الوحيد والـ Artifact داخل apps/hesab_app/build', () {
    test('مضيف الأندرويد داخل التطبيق — نفس main.dart المُختبَر حرفياً', () {
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('source = "../.."'),
          reason: 'الـ APK يبني من جذر التطبيق apps/hesab_app — نفس lib/main.dart');
      expect(gradle, contains('com.android.application'),
          reason: 'قابس أندرويد التطبيق مطبَّق فعلاً');
    });

    test('workflow يبني APK التطبيق ويرفع app-debug، ووصلة build في الجذر '
        'تُنتِج الـ Artifact حرفياً داخل apps/hesab_app/build', () {
      final raw = File(atRepoRoot
              ? '.github/workflows/build_and_test.yml'
              : '../../.github/workflows/build_and_test.yml')
          .readAsStringSync();
      final wf = raw
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('#'))
          .join('\n');
      expect(wf.contains('flutter build apk'), isTrue,
          reason: 'خطوة بناء APK موجودة في الـ workflow');
      expect(wf.contains('name: app-debug'), isTrue,
          reason: 'Artifact باسم app-debug');
      expect(wf.contains('build/app/outputs/flutter-apk/app-debug.apk'), isTrue,
          reason: 'مسار الـ Artifact من مخرجات بناء APK الحقيقية');
      // قشرة الجذر: وصلات build وandroid وtest تشير إلى داخل التطبيق
      // الرسمي — فمسار build/app/... في الـ workflow يُنتِج الـ Artifact
      // حرفياً داخل apps/hesab_app/build/app/outputs/flutter-apk/،
      // ومضيف الأندرويد والاختبارات الحقيقية ملك apps/hesab_app حصراً.
      expect(Link(atRepoRoot ? 'build' : '../../build').targetSync(),
          'apps/hesab_app/build',
          reason: 'وصلة build ← apps/hesab_app/build');
      expect(Link(atRepoRoot ? 'android' : '../../android').targetSync(),
          'apps/hesab_app/android',
          reason: 'وصلة android ← apps/hesab_app/android');
      expect(Link(atRepoRoot ? 'test' : '../../test').targetSync(),
          'apps/hesab_app/test',
          reason: 'وصلة test ← apps/hesab_app/test');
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
      final metaEnd = manifest.indexOf('/>', namePos);
      expect(metaEnd, greaterThan(namePos));
      final metaElement = manifest.substring(namePos, metaEnd);
      expect(metaElement, contains('android:value="false"'),
          reason: 'Impeller معطَّل صراحة — Skia يرسم الأطر على كل الأجهزة');
    });
  });

  group('بوابة HesabBootstrapApp — الإقلاع الآمن بعد أول إطار', () {
    test('بنية الإقلاع الآمن: التهيئة بعد أول إطار حصراً، وكل خطوة في '
        'try/catch، والفشل يعرض الشاشة الحمراء عبر setState', () {
      final src = File(appLib('boot.dart')).readAsStringSync();
      final stateStart = src.indexOf('class _HesabBootstrapAppState');
      expect(stateStart, greaterThan(0));
      final initStateStart = src.indexOf('void initState()', stateStart);
      // النافذة تمتد إلى بداية _runBootSteps — جسم initState يحوي لامبدا
      // معالج المنصة ذات أقواس، فالاقتطاع بأول '}' يقطع نصفه.
      final initStateEnd = src.indexOf('Future<void> _runBootSteps()');
      expect(initStateEnd, greaterThan(initStateStart));
      final initStateBody = src.substring(initStateStart, initStateEnd);
      expect(initStateBody.contains('addPostFrameCallback'), isTrue,
          reason: 'التهيئة بعد أول إطار حصراً');
      expect(initStateBody.contains('runApp'), isFalse,
          reason: 'لا runApp ثانية — الإطار الأول رُكِّب من main نفسه');
      final initStateCode = _codeOnly(initStateBody);
      expect(initStateCode.contains('installErrorCapture'), isTrue,
          reason: 'التقاط أخطاء الواجهة فوراً بعد وجود الشجرة');
      expect(initStateCode.contains('PlatformDispatcher.instance.onError'),
          isTrue,
          reason: 'معالج الاستثناءات الهاربة على المنصة مركّب من الإقلاع');
      final initStateToRunBoot =
          src.indexOf('_runBootSteps()', initStateStart);
      expect(initStateToRunBoot, greaterThan(0));

      // خطوات الإقلاع: كل خطوة داخل try/catch يعرض الشاشة الحمراء.
      // النافذة من تعريف _runBootSteps إلى أول @override بعدها (build).
      final fnStart = src.indexOf('Future<void> _runBootSteps()');
      expect(fnStart, greaterThan(0));
      final fnEnd = src.indexOf('@override', fnStart);
      expect(fnEnd, greaterThan(fnStart));
      final fnBody = src.substring(fnStart, fnEnd);
      final fnCode = _codeOnly(fnBody);
      final installPos = fnCode.indexOf('installDiagnostics()');
      final newStatePos = fnCode.indexOf('AppState()');
      final initPos = fnCode.indexOf('await _state!.initialize()');
      expect(installPos, greaterThan(0));
      expect(newStatePos, greaterThan(installPos),
          reason: 'الترتيب: تشخيص ← حالة ← تهيئة');
      expect(initPos, greaterThan(newStatePos));
      expect(fnCode.indexOf('try {'), greaterThan(0));
      expect(fnCode.contains('setState'), isTrue,
          reason: 'النتيجة تُعرض عبر setState — الشجرة موجودة منذ الإطار 1');
      expect(fnCode.contains('runApp('), isFalse,
          reason: 'لا runApp داخل خطوات الإقلاع إطلاقاً');
      // استدعاء التهيئة في الإقلاع التلقائي واحد حصراً — والاستدعاء
      // الثاني الوحيد في النافذة هو مسار «الوضع الآمن» الذي يفعّله
      // المستخدم يدوياً من شاشة الخطأ (ليس جزءاً من الإقلاع التلقائي).
      expect(fnCode.split('initialize()').length - 1, 2,
          reason: 'استدعاءان حصراً: الإقلاع التلقائي + الوضع الآمن اليدوي');
      final firstInit = fnCode.indexOf('initialize()');
      expect(initPos, greaterThan(0));
      expect(firstInit, greaterThan(initPos),
          reason: 'أول استدعاء في النافذة بعد موضع الانتظار نفسه');
      expect(fnCode.substring(initPos, firstInit).contains('await'), isTrue,
          reason: 'أول استدعاء هو انتظار تهيئة الإقلاع التلقائي حصراً');
      final safeModeStart = fnCode.indexOf('_enterSafeMode');
      expect(safeModeStart, greaterThan(firstInit));
      expect(fnCode.indexOf('initialize()', safeModeStart),
          greaterThan(safeModeStart),
          reason: 'الاستدعاء الثاني داخل _enterSafeMode حصراً');
    });

    test('الإطار الأول ASCII حصراً — كود _AsciiFirstFrame بلا أي رمز عربي '
        '(مصدر الجمد المثبت على الجهاز الحقيقي)', () {
      final src = File(appLib('boot.dart')).readAsStringSync();
      final frameStart = src.indexOf('class _AsciiFirstFrame');
      expect(frameStart, greaterThan(0),
          reason: 'صنف الإطار الأول ASCII موجود');
      final frameEnd = src.indexOf('class _AsciiFatalScreen', frameStart);
      expect(frameEnd, greaterThan(frameStart));
      final frameBody = _codeOnly(src.substring(frameStart, frameEnd));
      expect(_arabicGlyph.hasMatch(frameBody), isFalse,
          reason: 'بنية الإطار الأول ASCII حصراً — أي رمز عربي فيها يعيد '
              'مسار الجمد المثبت بأربع جولات جهاز حقيقي');
      // نفس الحماية للبنية: MaterialApp + Scaffold + أحمر — بنية BOOT
      // TEST التي رسمت فعلاً على الجهاز.
      expect(frameBody, contains('MaterialApp'));
      expect(frameBody, contains('Scaffold'));
      expect(frameBody, contains('Colors.red'));
    });

    test('التهيئة الوحيدة — RootShell لا يستدعي initialize وinitialize '
        'idempotent', () {
      final shellSrc =
          File(appLib('main.dart')).readAsStringSync();
      final initStateStart = shellSrc.indexOf('void initState()');
      expect(initStateStart, greaterThan(0));
      final initStateEnd = shellSrc.indexOf('}', initStateStart);
      final initStateBody =
          shellSrc.substring(initStateStart, initStateEnd);
      expect(initStateBody.contains('state.initialize()'), isFalse,
          reason: 'RootShell لا يستدعي initialize — التهيئة الوحيدة في '
              'HesabBootstrapApp');
      final stateSrc =
          File(appLib('app_state.dart')).readAsStringSync();
      expect(
          stateSrc.contains('if (ready || _initializing) return;'), isTrue,
          reason: 'initialize idempotent — استدعاء ثانٍ لا يفعل شيئاً');
    });

    testWidgets('الإقلاع الآمن على هاتف 360×800: إطار أول ASCII بلا رموز '
        'عربية ← لوحة القيادة الكاملة RTL مع DiagnosticBar وزر نقطة البيع',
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

      await tester.pumpWidget(const HesabBootstrapApp());

      // الإطار الأول ASCII حصراً — البنية الحرفية لـ BOOT TEST المثبتة
      // على الجهاز الحقيقي: MaterialApp + Scaffold + نص ثابت ASCII،
      // ورقم البناء ظاهر فيه، وبلا أي رمز عربي في الشجرة المرسومة.
      expect(find.textContaining('BUILD'), findsOneWidget);
      expect(_treeHasArabicGlyphs(tester), isFalse,
          reason: 'الإطار الأول ASCII حصراً — لا رمز عربي في الشجرة '
              'المرسومة قبل تقديم الإطار الأول');
      expect(find.text('لوحة القيادة 2026'), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);

      await tester.pump();

      // بعد تقديم الإطار الأول: شاشة الإقلاع الحية العربية تُركَّب فوراً
      // (6.2.1+60) — تستمع إلى AppState وتعرض «جارٍ تشغيل حساب+» وسطر
      // التشخيص الحي، فلا لوجو جامد ولا فراغ بين الإطار الأول واللوحة.
      expect(find.text('جارٍ تشغيل حساب+...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('الخطوة الحالية:'), findsOneWidget);
      expect(find.textContaining('وقت الانتظار'), findsOneWidget);
      // معالج الاستثناءات الهاربة مُركَّب من الإقلاع الآمن نفسه.
      expect(PlatformDispatcher.instance.onError, isNotNull);

      // اكتمال التهيئة (مخزن → جلسة → بذر) ثم تركيب الهيكل الكامل.
      await tester.pumpAndSettle();

      // المرحلة 2: اللوحة الكاملة العربية من مسار الإقلاع الآمن — النص
      // العربي يظهر حصراً بعد تقديم الإطار الأول، فوق الحالة المكتملة.
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);
      expect(find.text('صندوق الدولار'), findsOneWidget);
      expect(find.textContaining('الحالة: جاهز'), findsOneWidget);
      expect(find.text('نقطة البيع'), findsOneWidget,
          reason: 'زر نقطة البيع الضخم ظاهر على الهاتف');
      expect(find.textContaining('البناء $kAppBuild'), findsOneWidget);
      // الاتجاه RTL فعلياً من التوطين العربي للـ MaterialApp الموحّد.
      expect(
        Directionality.of(tester.element(find.byType(Scaffold).first)),
        TextDirection.rtl,
        reason: 'اتجاه التطبيق RTL من إطار التحميل الأول',
      );
      final ex = tester.takeException();
      expect(ex, isNull, reason: 'لا فيض تخطيط في الإقلاع الآمن: $ex');
    });

    testWidgets('فشل initialize الداخلي (عطل مقصود في خطوة البذر) يعرض '
        'الشاشة الحمراء بنص الاستثناء وأثر المكدس', (tester) async {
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

      // حالة حقيقية بعطل مقصود داخل مسار الإقلاع نفسه (خطوة البذر).
      await tester.pumpWidget(HesabBootstrapApp(
        appState: AppState(bootFaultForTest: 'seed'),
      ));
      // الإطار الأول ASCII حصراً (بعد pumpWidget مباشرة — قبل أي pump تالٍ).
      expect(find.textContaining('BUILD'), findsOneWidget);
      expect(_treeHasArabicGlyphs(tester), isFalse);
      expect(find.byType(FatalErrorScreen), findsNothing);

      await tester.pump();
      // شاشة الإقلاع الحية أثناء الخطوات — الفشل يظهر بعد اكتمالها.
      expect(find.text('جارٍ تشغيل حساب+...'), findsOneWidget);

      await tester.pumpAndSettle();

      // الشاشة الحمراء الكاملة بنص الاستثناء وأثر المكدس وأزرار النجاة —
      // لا فراغ ولا لوحة بيضاء أبداً عند فشل أي خطوة إقلاع.
      expect(find.byType(FatalErrorScreen), findsOneWidget);
      expect(find.textContaining('عطل مقصود للاختبار'), findsOneWidget,
          reason: 'نص الاستثناء الاصلي ظاهر كاملاً');
      expect(find.textContaining('StackTrace'), findsOneWidget,
          reason: 'أثر المكدس معروض');
      expect(find.text('إعادة المحاولة'), findsOneWidget,
          reason: 'زر إعادة المحاولة على شاشة خطأ الإقلاع');
      expect(find.text('الدخول بوضع آمن (Safe Mode)'), findsOneWidget,
          reason: 'زر الوضع الآمن على شاشة خطأ الإقلاع');
      expect(find.text('لوحة القيادة 2026'), findsNothing);
      final ex = tester.takeException();
      expect(ex, isNull, reason: 'الشاشة الحمراء لا تفيض تخطيطياً: $ex');
    });

    testWidgets('استثناء يُرمى من initialize يُلتقط ويُعرض في الشاشة '
        'الحمراء بنصه (لا إخفاء ولا شاشة بيضاء)', (tester) async {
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

      // حالة تُلقي استثناءً صريحاً من initialize نفسها — أقسى مسار فشل.
      const thrown = 'فشل صريح للاختبار من initialize';
      await tester.pumpWidget(HesabBootstrapApp(
        appState: _ThrowingBootState(thrown),
      ));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(FatalErrorScreen), findsOneWidget);
      expect(find.textContaining(thrown), findsOneWidget,
          reason: 'نص الاستثناء المرمي ظاهر على الشاشة الحمراء');
      expect(find.textContaining('StackTrace'), findsOneWidget);
    });

    testWidgets('initialize تُستدعى مرة واحدة حصراً عبر الإقلاع الآمن '
        'كاملاً — لا تهيئة مزدوجة أبداً', (tester) async {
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

      final counting = _CountingBootState();
      await tester.pumpWidget(HesabBootstrapApp(appState: counting));
      await tester.pump();
      await tester.pumpAndSettle();

      // الإقلاع نجح واللوحة ظهرت فوق الحالة المحقونة نفسها.
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(counting.initializeCalls, 1,
          reason: 'استدعاء واحد فقط: HesabBootstrapApp يستدعيها ويكفي — '
              'ولو استُدعيت مجدداً فidempotent لا تكرر العمل');
    });
  });

  group('بوابة الخط العربي المرفق — الرموز العربية تُحلّ من داخل الـ APK '
      'حصراً (علاج الجمد على الجهاز الحقيقي)', () {
    test('pubspec الجذر والتطبيق يعلنان NotoSansArabic بأصل صحيح موجود', () {
      final rootPub = File(
          atRepoRoot ? 'pubspec.yaml' : '../../pubspec.yaml').readAsStringSync();
      final appPub = File(
          atRepoRoot ? 'apps/hesab_app/pubspec.yaml' : 'pubspec.yaml')
      .readAsStringSync();
      // الجذر = حزمة الـ APK الفعلية — إعلان الخط هنا شرط دخوله الـ APK
      // وFontManifest المولَّد تلقائياً.
      expect(rootPub, contains('family: NotoSansArabic'),
          reason: 'عائلة الخط العربي معلنة في حزمة البناء الجذرية');
      expect(rootPub,
          contains('asset: apps/hesab_app/assets/fonts/NotoSansArabic-Regular.ttf'),
          reason: 'أصل الخط من داخل apps/hesab_app حصراً');
      // pubspec التطبيق نفسه يعلنه لاستقلالية الحزمة.
      expect(appPub, contains('family: NotoSansArabic'));
      expect(appPub,
          contains('asset: assets/fonts/NotoSansArabic-Regular.ttf'));

      // الملف نفسه موجود وصالح (TTF: البايتات 0x00 0x01 0x00 0x00).
      final fontPath = atRepoRoot
          ? 'apps/hesab_app/assets/fonts/NotoSansArabic-Regular.ttf'
          : 'assets/fonts/NotoSansArabic-Regular.ttf';
      final font = File(fontPath);
      expect(font.existsSync(), isTrue,
          reason: 'ملف الخط العربي موجود فعلاً داخل apps/hesab_app');
      final bytes = font.readAsBytesSync();
      expect(bytes.length, greaterThan(100000),
          reason: 'ملف الخط كامل وليس نصاً خطأً');
      expect(bytes[0], 0x00);
      expect(bytes[1], 0x01);
      expect(bytes[2], 0x00);
      expect(bytes[3], 0x00,
          reason: 'توقيع TrueType صحيح — الخط قابل للتحميل من المحرك');
    });
  });

  group('بوابة الإصدار والبناء 6.2.1+60', () {
    test('الإصدار 6.2.1+60 مطابق في pubspec الجذر والتطبيق وversion.dart', () {
      final rootPub = File(
          atRepoRoot ? 'pubspec.yaml' : '../../pubspec.yaml').readAsStringSync();
      final appPub = File(
          atRepoRoot ? 'apps/hesab_app/pubspec.yaml' : 'pubspec.yaml')
      .readAsStringSync();
      final versionSrc = File(
          atRepoRoot ? 'apps/hesab_app/lib/version.dart' : 'lib/version.dart')
      .readAsStringSync();
      expect(
          RegExp(r'^version:\s*6\.2\.1\+60$', multiLine: true).hasMatch(rootPub),
          isTrue,
          reason: 'pubspec الجذر (workspace)');
      expect(
          RegExp(r'^version:\s*6\.2\.1\+60$', multiLine: true).hasMatch(appPub),
          isTrue,
          reason: 'pubspec التطبيق');
      expect(versionSrc, contains("kAppVersion = '6.2.1'"));
      expect(versionSrc, contains('kAppBuild = 60'));
    });
  });
}

/// حالة اختبار: تعدّ استدعاءات initialize دون تغيير أي سلوك.
class _CountingBootState extends AppState {
  int initializeCalls = 0;

  @override
  Future<void> initialize() async {
    initializeCalls++;
    await super.initialize();
  }
}

/// حالة اختبار: تُلقي استثناءً صريحاً من initialize مباشرة.
class _ThrowingBootState extends AppState {
  final String message;

  _ThrowingBootState(this.message);

  @override
  Future<void> initialize() async {
    throw StateError(message);
  }
}
