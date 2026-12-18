/// بوابة الاختبارات ضد عودة الشاشة البيضاء الصرفة على الهاتف.
///
/// الدليل الحاسم من أندرويد 13: الشاشة الحمراء البدائية «BOOT TEST
/// 6.0.5 — OK» ظهرت بنجاح — المحرك والـ Manifest وMainActivity ومسار
/// البناء سليمة قطعاً، والسبب كان كود Dart قبل/أثناء تركيب أول إطار في
/// المسار القديم. القاعدة الذهبية 6.0.7+55 تقفل الأبواب كلها:
///
/// 1. **main من سطرين:** الجذر وحزمة التطبيق: `ensureInitialized` ثم
///    `runApp(HesabBootstrapApp())` فوراً — النطاق الجذري نفسه الذي نجح
///    في BOOT TEST، بلا runZonedGuarded حول الإطار الأول ولا انتظار ولا
///    شرط ولا عودة ولا اعتماد على AppState/bootHesabApp قبل runApp.
/// 2. **HesabBootstrapApp:** الإطار الأول صفحة تحميل عربية، والتهيئة
///    كلها بعد أول إطار (addPostFrameCallback) داخل try/catch لكل خطوة،
///    وأي فشل يعرض FatalErrorScreen الحمراء بنص الاستثناء وStackTrace
///    عبر setState (الشجرة موجودة) — لا runApp ثانية ولا ValueNotifier
///    لتوصيل خطأ الإقلاع.
/// 3. **مسار البناء الوحيد:** الـ APK يبني من apps/hesab_app حصراً
///    (android host داخل التطبيق) والـ workflow بـ working-directory
///    apps/hesab_app وArtifact من apps/hesab_app/build/….
/// 4. **تعطيل Impeller:** EnableImpeller=false في الـ Manifest إلزامياً.
/// 5. **التهيئة الوحيدة:** RootShell لا يستدعي initialize، وinitialize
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
      // قشرة إقلاع للـ workflow الحالي (بلا صلاحية workflow على التوكن)
      // بوصلات رمزية android/test/build إلى داخل التطبيق، بلا أي كود
      // تطبيق مكرر.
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

    testWidgets('استدعاء main() الجذري الحرفي (مسار APK نفسه) يرسم صفحة '
        'التحميل العربية في الإطار الأول داخل هاتف 360×800', (tester) async {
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

      // الاستدعاء الذي ينفذه APK الهاتف حرفياً (نقطة الدخول الوحيدة 6.1.0).
      app_entry.main();
      await tester.pump();

      // بعد أول pump: الإقلاع جارٍ — النص العربي حاضر فوراً، ولا لوحة
      // ولا شاشة خطأ ولا شاشة افتتاح متجمدة. ملاحظة: pump هنا يشغّل إطار
      // الإحماء الخام ثم يرسم إطار المرحلة 2 في الاستدعاء نفسه، فالفحص
      // الحرفي للإطار الخام (بناء 55 بلا MaterialApp ولا Scaffold) يجري
      // في اختبار pumpWidget المباشر أدناه حيث تُفحص الشجرة المرسومة
      // فعلاً قبل أي إطار تالٍ — وكلاهما نفس ويدجت HesabBootstrapApp.
      expect(find.textContaining('جارٍ تشغيل حساب+'), findsOneWidget);
      expect(find.text('لوحة القيادة 2026'), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);

      // استكمال الإقلاع الكامل داخل الاختبار (حتى لا تبقى مؤقّتات معلقة)
      // وتأكيد أن المسار الحرفي نفسه يصل إلى اللوحة الكاملة.
      await tester.pumpAndSettle();
      expect(find.text('لوحة القيادة 2026'), findsNWidgets(2));
      expect(find.text('صندوق الليرة'), findsOneWidget);

      final ex = tester.takeException();
      expect(ex, isNull, reason: 'لا فيض تخطيط في الإطار الأول: $ex');
    });

    test('MaterialApp الموحّد يحمل التوطين العربي والاتجاه RTL وبوابة '
        'الخطأ القاتل', () {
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
      // ومضيف الأندرويد والاختبارات الحقيقية ملك apps/hesab_app حصراً
      // (صلاحية workflow غائبة عن التوكن فالقشرة هي الجسر الموثّق).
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
      // استدعاء التهيئة الوحيد في التطبيق كله.
      expect(fnCode.split('initialize()').length - 1, 1,
          reason: 'initialize تُستدعى مرة واحدة حصراً في الإقلاع');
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

    testWidgets('الإقلاع الآمن على هاتف 360×800: تحميل عربي فوري ← لوحة '
        'القيادة الكاملة RTL مع DiagnosticBar وزر نقطة البيع', (tester) async {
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

      // الإطار الأول خام حصراً — فحص فوري بعد pumpWidget وقبل أي pump
      // إضافي: لا MaterialApp ولا Scaffold، درجة بساطة BOOT TEST
      // المثبتة على الجهاز الحقيقي، ورقم الإصدار والبناء ظاهران.
      expect(find.textContaining('جارٍ تشغيل حساب+'), findsOneWidget);
      expect(find.textContaining('بناء $kAppBuild'), findsOneWidget);
      expect(find.byType(MaterialApp), findsNothing);
      expect(find.byType(Scaffold), findsNothing);
      expect(find.text('لوحة القيادة 2026'), findsNothing);
      expect(find.byType(FatalErrorScreen), findsNothing);

      await tester.pump();

      // المرحلة 2: MaterialApp الموحّد رُكِّب بعد اكتمال الإطار الأول،
      // وصفحة التحميل العربية باقية ما دام الإقلاع جارياً.
      expect(find.textContaining('جارٍ تشغيل حساب+'), findsOneWidget);
      // معالج الاستثناءات الهاربة مُركَّب من الإقلاع الآمن نفسه.
      expect(PlatformDispatcher.instance.onError, isNotNull);

      // اكتمال التهيئة (مخزن → جلسة → بذر) ثم تركيب الهيكل الكامل.
      await tester.pumpAndSettle();

      // اللوحة الكاملة من مسار الإقلاع الآمن: نصوص وأرقام فعلية وRTL.
      expect(find.textContaining('جارٍ تشغيل حساب+'), findsNothing);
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
      await tester.pump();
      // الإطار الأول لا يزال التحميل — الفشل بعد خطوات الإقلاع.
      expect(find.textContaining('جارٍ تشغيل حساب+'), findsOneWidget);
      expect(find.byType(FatalErrorScreen), findsNothing);

      await tester.pumpAndSettle();

      // الشاشة الحمراء الكاملة بنص الاستثناء وأثر المكدس — لا فراغ ولا
      // لوحة بيضاء أبداً عند فشل أي خطوة إقلاع.
      expect(find.byType(FatalErrorScreen), findsOneWidget);
      expect(find.textContaining('عطل مقصود للاختبار'), findsOneWidget,
          reason: 'نص الاستثناء الاصلي ظاهر كاملاً');
      expect(find.textContaining('StackTrace'), findsOneWidget,
          reason: 'أثر المكدس معروض');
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

  group('بوابة الإصدار والبناء 6.1.0+56', () {
    test('الإصدار 6.1.0+56 مطابق في pubspec الجذر والتطبيق وversion.dart', () {
      final rootPub = File(
          atRepoRoot ? 'pubspec.yaml' : '../../pubspec.yaml').readAsStringSync();
      final appPub = File(
          atRepoRoot ? 'apps/hesab_app/pubspec.yaml' : 'pubspec.yaml')
      .readAsStringSync();
      final versionSrc = File(
          atRepoRoot ? 'apps/hesab_app/lib/version.dart' : 'lib/version.dart')
      .readAsStringSync();
      expect(
          RegExp(r'^version:\s*6\.1\.0\+56$', multiLine: true).hasMatch(rootPub),
          isTrue,
          reason: 'pubspec الجذر (workspace)');
      expect(
          RegExp(r'^version:\s*6\.1\.0\+56$', multiLine: true).hasMatch(appPub),
          isTrue,
          reason: 'pubspec التطبيق');
      expect(versionSrc, contains("kAppVersion = '6.1.0'"));
      expect(versionSrc, contains('kAppBuild = 56'));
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
