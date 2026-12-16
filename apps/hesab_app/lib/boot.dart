/// الإقلاع الآمن 6.0.7+55 — القاعدة الذهبية: الإطار الأول قبل كل شيء.
///
/// الدليل الحاسم من الجهاز الحقيقي (أندرويد 13): الشاشة الحمراء البدائية
/// «BOOT TEST 6.0.5 — OK» ظهرت بنجاح — فالمحرك والـ Manifest و
/// MainActivity ونقطة الدخول ومسار البناء سليمة قطعاً، والشاشة البيضاء
/// السابقة سببها كود Dart قبل/أثناء تركيب أول إطار في المسار القديم
/// (runApp داخل نطاق `runZonedGuarded` مخصص — تعلّق جدولة الجذر قبل
/// بناء أي إطار). القاعدة الذهبية الجديدة تُلغي هذا المسار كلياً:
///
/// 1. main() متزامن من سطرين: `ensureInitialized` ثم `runApp(
///    HesabBootstrapApp())` فوراً — نفس مسار BOOT TEST الناجح حرفياً
///    (النطاق الجذري، بلا runZonedGuarded حول الإطار الأول).
/// 2. [HesabBootstrapApp] يرسم في الإطار الأول **إطاراً خاماً** بلا
///    MaterialApp إطلاقاً (Directionality + ColoredBox + نصوص نظام —
///    نفس درجة البساطة التي أثبتت رسمها في BOOT TEST) يحمل نص التحميل
///    العربي ورقم الإصدار والبناء ظاهرين، فأي لقطة شاشة تحدد البناء
///    المثبّت فوراً فلا التباس بين نسخ الأرتيفكت. الدليل من الجهاز
///    الحقيقي 6.0.6+54: الإطار البدائي البسيط يُرسم، والمتصل بـ
///    MaterialApp من الإطار الأول ظل عالقاً على شاشة الافتتاح
///    (شاشة جامدة بلوغة Flutter) — فانتقل MaterialApp إلى المرحلة 2
///    بعد اكتمال الإطار الأول حصراً، فأي تعثر في المحليات أو بناء
///    الواجهة يترك الإطار الخام ظاهراً ولا يعيد شاشة الافتتاح أبداً.
/// 3. كل التهيئة تتم في `initState` بعد أول إطار حصراً عبر
///    `addPostFrameCallback`: تركيب معالجات الأخطاء
///    (PlatformDispatcher.onError + FlutterError.onError)، ثم
///    installDiagnostics، ثم AppState، ثم `await state.initialize()` —
///    كل خطوة داخل try/catch خاص بها.
/// 4. النجاح → `setState` لعرض [RootShell] فوق الحالة المكتملة. أي
///    استثناء في أي خطوة → `setState` لعرض [FatalErrorScreen] الحمراء
///    بنص الاستثناء وStackTrace — لا تعتمد على runApp ثانية ولا على
///    ValueNotifier لتوصيل خطأ الإقلاع نفسه (الشجرة موجودة فالـ setState
///    كافٍ ومضمون)، فلا شاشة بيضاء في أي مسار مهما فشل.
/// 5. بوابة [FatalErrorGate] داخل `MaterialApp.builder` تلتقط أي خطأ
///    قاتل لاحق (بعد الإقلاع) عبر مُسجّلات [kFatalError] — الشجرة
///    موجودة منذ الإطار الأول فهذا الاستخدام مشروع ومضمون.
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_state.dart';
import 'diagnostics.dart';
import 'main.dart' show RootShell, buildHesabMaterialApp;
import 'version.dart';

/// آخر خطأ قاتل غير ملتقط — يشغّل [FatalErrorGate] بعد وجود الشجرة.
final ValueNotifier<Object?> kFatalError = ValueNotifier<Object?>(null);

/// تتبّع الاستثناء القاتل الأخير — يُعرض كاملاً في [FatalErrorScreen].
final ValueNotifier<StackTrace?> kFatalStack = ValueNotifier<StackTrace?>(null);

/// تسجيل خطأ قاتل — نقطة التقاء المعالجات كلها.
void reportFatalError(Object error, StackTrace stack) {
  kFatalError.value = error;
  kFatalStack.value = stack;
}

/// نص صفحة التحميل العربية الأولى — ثابت للاختبارات.
const String kBootLoadingText = 'جارٍ تشغيل حساب+';

/// نقطة الإقلاع الآمنة الوحيدة للتطبيق — يركّبها main الجذري وmain حزمة
/// التطبيق مباشرة بعد `ensureInitialized`.
///
/// الإطار الأول: صفحة تحميل عربية عبر [buildHesabMaterialApp] — بلا
/// AppState ولا بيانات ولا انتظار. البدء الفعلي للتهيئة يجرى بعد أول
/// إطار مكتمل (addPostFrameCallback) حتى لا يؤخر أي عمل الإطار الأول.
class HesabBootstrapApp extends StatefulWidget {
  /// حالة محقونة من الخارج (الاختبارات) — أو إنشاء حالة حقيقية.
  final AppState? appState;

  const HesabBootstrapApp({super.key, this.appState});

  @override
  State<HesabBootstrapApp> createState() => _HesabBootstrapAppState();
}

class _HesabBootstrapAppState extends State<HesabBootstrapApp> {
  /// استثناء خطوة إقلاع — يعرض [FatalErrorScreen] عند عدم تساويه null.
  Object? _bootError;

  /// أثر مكدس استثناء الإقلاع — يُعرض كاملاً في الشاشة الحمراء.
  StackTrace? _bootStack;

  /// الحالة التي بُنيت خلال الإقلاع — تُمرَّر إلى RootShell عند النجاح.
  AppState? _state;

  /// اكتمل الإقلاع بنجاح — الشاشة الرئيسية [RootShell].
  bool _booted = false;

  /// المرحلة 2 جارية: MaterialApp الموحّد رُكِّب بعد اكتمال الإطار الأول
  /// الخام. قبل هذا العلم يُعرض الإطار الخام المضمون حصراً.
  bool _stage2Material = false;

  @override
  void initState() {
    super.initState();
    // التقاط أخطاء الواجهة فوراً (بعد وجود الشجرة — main ركّبنا قبل هذا
    // الصف): آمن داخل الاختبارات لأنه لا يلمس ErrorWidget.builder.
    installErrorCapture();
    // الطبقة 1: أي استثناء هارب على المنصة يعرض الشاشة الحمراء فوراً.
    // إعادة التعيين آمنة — نفس الدالة تُعين ولا تُكدِّس طبقات.
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      _reportFatal(error, stack);
      return true; // تمت المعالجة والعرض — لا شاشة بيضاء أبداً.
    };
    // التهيئة بعد أول إطار مكتمل حصراً: الإطار الأول (صفحة التحميل)
    // يُرسم ويُقدَّم للشاشة قبل أي عمل فعلي مهما كان.
    WidgetsBinding.instance.addPostFrameCallback((_) => _runBootSteps());
  }

  /// تسجيل خطأ قاتل عبر الشجرة الموجودة — setState إن كان الهيكل حياً،
  /// والمُسجِّلات [kFatalError] دائماً (بوابة FatalErrorGate تلتقطها).
  void _reportFatal(Object error, StackTrace stack) {
    reportFatalError(error, stack);
    if (mounted) {
      setState(() {
        _bootError = error;
        _bootStack = stack;
      });
    }
  }

  /// خطوات الإقلاع الفعلية — بعد أول إطار، كل خطوة في try/catch خاص.
  Future<void> _runBootSteps() async {
    try {
      // الطبقة 2: التشخيص الكامل (يشمل استبدال ErrorWidget.builder
      // بلوحة الخطأ العربية — فلا شاشة رمادية/فارغة في أي وضع بناء).
      installDiagnostics();
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
    }

    // المرحلة 2: تركيب MaterialApp الموحّد (التوطين العربي والـ RTL) —
    // بعد أن اكتمل الإطار الأول الخام ورُسم فعلاً على الشاشة. أي تعثر
    // في المحليات أو بناء الواجهة من الآن فصاعداً يترك الإطار الخام
    // ظاهراً ولا يمكن أن يعيد شاشة الافتتاح المتجمدة أبداً.
    if (mounted) {
      setState(() => _stage2Material = true);
    }

    try {
      // الحالة الحقيقية فوق مخزن البيانات الفعلي — المنشئ يربط الخدمات
      // فقط ولا يرمي أبداً، والالتقاط هنا ضمانة إن تغيّر ذلك مستقبلاً.
      _state = widget.appState ?? AppState();
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
    }

    try {
      // انتظار التهيئة الفعلي (خطوات مسمّاة: مخزن → جلسة → بذر). هذه
      // هي التهيئة الوحيدة في التطبيق كله — RootShell لا يكررها، و
      // initialize نفسها idempotent فلا تُنفَّذ مرتين ولو استُدعيت مجدداً.
      await _state!.initialize();
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
    }

    // initialize تلتقط أخطاءها الداخلية في bootError ولا تُلقي — الفشل
    // الداخلي يُعرض بنفس الشاشة الحمراء الكاملة بنصه وأثره.
    final Object? internalError = _state!.bootError;
    if (internalError != null) {
      _reportFatal(internalError, _state!.bootErrorStack ?? StackTrace.empty);
      return;
    }

    if (mounted) {
      setState(() => _booted = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // الإطار الأول خام حصراً — نفس درجة البساطة التي أثبتت رسمها على
    // الجهاز الحقيقي (بلا MaterialApp ولا Scaffold ولا خط أيقونات ولا
    // محليات)، ويحمل رقم الإصدار والبناء فوق نص التحميل العربي. عند أي
    // خطأ قاتل قبل تركيب MaterialApp تظهر لوحة حمراء خام بنص الاستثناء
    // وأثر المكدس — الشجرة موجودة منذ الإطار الأول فالعرض مضمون.
    return ValueListenableBuilder<Object?>(
      valueListenable: kFatalError,
      builder: (context, fatal, _) {
        // خطأ قاتل في المرحلة الأولى (قبل وجود MaterialApp): لوحة حمراء خام.
        if (fatal != null && !_stage2Material) {
          return _RawFatalScreen(error: fatal, stackTrace: kFatalStack.value);
        }
        // المرحلة الأولى: الإطار الخام المضمون — لا MaterialApp قبل اكتماله.
        if (!_stage2Material) {
          return const _RawFirstFrame();
        }
        // المرحلة 2 وما بعدها: MaterialApp الموحّد (تحميل/خطأ/لوحة كاملة).
        return buildHesabMaterialApp(_home);
      },
    );
  }

  /// الشاشة الحالية: نجاح → الهيكل؛ خطأ → الشاشة الحمراء الكاملة؛
  /// ما دام الإقلاع جارياً → صفحة التحميل العربية (الإطار الأول).
  Widget get _home {
    if (_booted) {
      return RootShell(appState: _state);
    }
    final Object? error = _bootError;
    if (error != null) {
      return FatalErrorScreen(error: error, stackTrace: _bootStack);
    }
    return const BootstrapLoadingPage();
  }
}

/// صفحة التحميل العربية الأولى — الإطار الأول المضمون على كل الجهازات.
///
/// Scaffold ونص ثابت ومؤشر دوّار فقط: لا AppState ولا بيانات ولا أي
/// اعتماد آخر — نفس درجة البساطة التي أثبتت عملها على الجهاز الحقيقي
/// في اختبار الإقلاع البدائي.
class BootstrapLoadingPage extends StatelessWidget {
  const BootstrapLoadingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(
                Icons.account_balance_wallet,
                color: Color(0xFF7DD3FC),
                size: 44,
              ),
              SizedBox(height: 16),
              Text(
                kBootLoadingText,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 8),
              Text(
                'يُهيّأ المخزن والجلسة والبذرة الأولى…',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              SizedBox(height: 24),
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  color: Color(0xFF7DD3FC),
                  strokeWidth: 2.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// بوابة الخطأ القاتل داخل الشجرة — تلفّ كل ما يرسمه `MaterialApp`.
class FatalErrorGate extends StatelessWidget {
  final Widget child;

  const FatalErrorGate({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Object?>(
      valueListenable: kFatalError,
      builder: (context, fatal, _) {
        final StackTrace? stack = kFatalStack.value;
        if (fatal != null) {
          return FatalErrorScreen(error: fatal, stackTrace: stack);
        }
        return child;
      },
    );
  }
}

/// الشاشة الحمراء الكاملة — بديل أي شاشة بيضاء/رمادية عند أي خطأ.
///
/// تعرض نص الاستثناء وStackTrace كاملين قابلين للتمرير والتحديد، في أي
/// وضع بناء (debug/profile/release) — المستخدم يصوّرها ويُرسلها للمطوّر.
class FatalErrorScreen extends StatelessWidget {
  final Object error;
  final StackTrace? stackTrace;

  const FatalErrorScreen({
    super.key,
    required this.error,
    required this.stackTrace,
  });

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF7F1D1D),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.report, color: Colors.white, size: 56),
                const SizedBox(height: 12),
                const Text(
                  'تعذّر تشغيل التطبيق — حدث خطأ غير متوقع',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'هذه الشاشة الحمراء بديل الشاشة البيضاء — صوّرها وأرسلها '
                  'للمطوّر كما هي.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFFECACA), fontSize: 12),
                ),
                const SizedBox(height: 16),
                const Text(
                  'نص الاستثناء:',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  '$error',
                  style: const TextStyle(color: Color(0xFFFECACA), fontSize: 12),
                ),
                const SizedBox(height: 12),
                const Text(
                  'أثر المكدس (StackTrace):',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  '$stackTrace',
                  style: const TextStyle(
                      color: Color(0xFFFCA5A5), fontSize: 10, height: 1.3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// الإطار الأول الخام المضمون — بلا MaterialApp إطلاقاً.
///
/// نفس درجة البساطة التي أثبتت رسمها على الجهاز الحقيقي في BOOT TEST
/// (Directionality + ColoredBox + نصوص نظام فقط): لا Scaffold ولا خط
/// أيقونات ولا محليات ولا أي اعتماد آخر. يحمل رقم الإصدار والبناء
/// ظاهرين فوق نص التحميل العربي — كل لقطة شاشة تُحدد البناء المثبّت
/// فوراً فلا التباس بين نسخ الأرتيفكت القديمة والجديدة.
class _RawFirstFrame extends StatelessWidget {
  const _RawFirstFrame();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ColoredBox(
        color: const Color(0xFF0F172A),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'حساب+ — الإصدار $kAppVersion (بناء $kAppBuild)',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                kBootLoadingText,
                style: const TextStyle(
                  color: Color(0xFF7DD3FC),
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'الإطار الأول مضمون — التهيئة تبدأ بعده مباشرة…',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// اللوحة الحمراء الخام لخطأ قاتل وقع قبل تركيب MaterialApp — بلا
/// Scaffold ولا Material: نص الاستثناء وأثر المكدس ظاهران مهما كان
/// عمق الفشل، فلا شاشة بيضاء ولا شاشة افتتاح متجمدة في أي مسار.
class _RawFatalScreen extends StatelessWidget {
  final Object error;
  final StackTrace? stackTrace;

  const _RawFatalScreen({required this.error, required this.stackTrace});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ColoredBox(
        color: const Color(0xFF7F1D1D),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'تعذّر تشغيل التطبيق — خطأ قاتل قبل تركيب الواجهة '
                '($kAppVersion — بناء $kAppBuild)',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'نص الاستثناء:',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$error',
                style: const TextStyle(color: Color(0xFFFECACA), fontSize: 12),
              ),
              const SizedBox(height: 12),
              const Text(
                'أثر المكدس (StackTrace):',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$stackTrace',
                style: const TextStyle(
                    color: Color(0xFFFCA5A5), fontSize: 10, height: 1.3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
