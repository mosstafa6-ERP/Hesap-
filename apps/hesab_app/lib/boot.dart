/// الإقلاع الآمن 6.1.1+57 — الإطار الأول ASCII حرفياً (دليل الجهاز).
///
/// الدليل الحاسم المتراكم من الجهاز الحقيقي (أندرويد 13):
///
/// | الإصدار | أول إطار يُقدَّم | النتيجة على الجهاز |
/// |---------|------------------|---------------------|
/// | 6.0.5+53 | MaterialApp + Scaffold + نص **ASCII** («BOOT TEST 6.0.5 — OK») | **رُسم بنجاح** |
/// | 6.0.6+54 | MaterialApp + توطين عربي + نص **عربي** | شاشة افتتاح متجمدة |
/// | 6.0.7+55 | إطار خام بلا MaterialApp + نص **عربي** | شاشة افتتاح متجمدة |
/// | 6.1.0+56 | نفس إطار 6.0.7 + نص **عربي** | شاشة افتتاح متجمدة |
///
/// العامل المشترك الوحيد بين كل الإصدارات المتجمدة وغير الموجود في
/// الإصدار الوحيد الذي رسم: **رموز عربية في الإطار الأول**. تخطيط نص
/// عربي في الإطار الأول يُشغّل سلسلة الخطوط البديلة (fallback) في
/// المحرك، وهي المسار الذي يعلق على هذا الجهاز قبل تقديم أي إطار —
/// فتبقى شاشة الافتتاح النظامية (شعار Flutter) على الشاشة إلى الأبد.
///
/// لذا القاعدة الذهبية 6.1.1+57 على مرحلتين صارمتين:
///
/// 1. **الإطار الأول ASCII حصراً:** البنية الحرفية نفسها التي أثبتت
///    رسمها على الجهاز (`Directionality` RTL + `MaterialApp` + `Scaffold`
///    أحمر + نص ثابت ASCII بلا أي رمز عربي ولا توطين ولا AppState).
///    أي لقطة شاشة تُظهر «HESAB+ BUILD 57» تحدد البناء المثبت فوراً.
/// 2. **المرحلة 2 بعد اكتمال الإقلاع حصراً:** كل التهيئة (تشخيص ←
///    AppState ← initialize) تجري بعد أول إطار عبر addPostFrameCallback
///    وكل خطوة داخل try/catch، والنص العربي كله يظهر في المرحلة 2 فقط —
///    بعد أن يكون الإطار الأول قد قُدّم فعلاً فُضَّلت شاشة الافتتاح —
///    ومعه **خط عربي مرفق داخل الـ APK** (NotoSansArabic) يُحلّ الرموز
///    العربية من FontManifest المرفق حصراً دون أي عدّ خطوط نظامية.
///
/// أي فشل قبل تركيب المرحلة 2 → لوحة ASCII حمراء بنص الاستثناء
/// وأثر المكدس. أي فشل بعدها → الشاشة الحمراء الكاملة داخل
/// MaterialApp عبر [FatalErrorGate] أو [FatalErrorScreen].
library;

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

/// نص الإطار الأول ASCII — ثابت للاختبارات (بوابة منع الرموز العربية).
const String kAsciiBootTitle = 'HESAB+ BUILD 57';

/// خط الإقلاع ASCII الثانوي.
const String kAsciiBootStatus = 'BOOT PATH OK — LOADING';

/// نقطة الإقلاع الآمنة الوحيدة للتطبيق — يركّبها main الجذري وmain حزمة
/// التطبيق مباشرة بعد `ensureInitialized` (سطران متزامنان، النطاق الجذري
/// الذي نجح في BOOT TEST حرفياً).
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

  /// المرحلة 2 جاهزة للتركيب: اكتمل الإقلاع (نجاحاً أو فشلاً) — قبل هذا
  /// العلم يُعرض الإطار الأول ASCII حصراً، فلا نص عربي ولا توطين ولا
  /// AppState قبل أن يُقدَّم الإطار الأول فعلاً.
  bool get _stage2 => _booted || _bootError != null;

  @override
  void initState() {
    super.initState();
    // التقاط أخطاء الواجهة فوراً (بعد وجود الشجرة — main ركّبنا قبل هذا
    // الصف): آمن داخل الاختبارات لأنه لا يلمس ErrorWidget.builder.
    installErrorCapture();
    // الطبقة 1: أي استثناء هارب على المنصة يعرض لوحة الخطأ فوراً.
    // إعادة التعيين آمنة — نفس الدالة تُعين ولا تُكدِّس طبقات.
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      _reportFatal(error, stack);
      return true; // تمت المعالجة والعرض — لا شاشة بيضاء أبداً.
    };
    // التهيئة بعد أول إطار مكتمل حصراً: الإطار الأول ASCII يُرسم ويُقدَّم
    // للشاشة قبل أي عمل فعلي مهما كان.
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
  /// المرحلة 2 (النص العربي والتوطين) لا تُركَّب إلا بعد اكتمالها كلياً.
  Future<void> _runBootSteps() async {
    try {
      // التشخيص الكامل (يشمل استبدال ErrorWidget.builder بلوحة الخطأ
      // العربية على الجهاز الحقيقي — فلا شاشة رمادية/فارغة في أي بناء).
      installDiagnostics();
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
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
    return ValueListenableBuilder<Object?>(
      valueListenable: kFatalError,
      builder: (context, fatal, _) {
        // خطأ قاتل قبل تركيب المرحلة 2: لوحة ASCII حمراء — بلا نص عربي
        // في الإطار قبل تقديمه، بنفس بساطة مسار BOOT TEST المثبت.
        if (fatal != null && !_stage2) {
          return _AsciiFatalScreen(error: fatal, stackTrace: kFatalStack.value);
        }
        // الإطار الأول ASCII حصراً — البنية الحرفية التي أثبتت رسمها على
        // الجهاز الحقيقي، بلا أي رمز عربي ولا توطين ولا AppState.
        if (!_stage2) {
          return const _AsciiFirstFrame();
        }
        // المرحلة 2: MaterialApp الموحّد (توطين عربي وRTL وخط عربي مرفق)
        // — لا يُركَّب إلا بعد اكتمال الإقلاع كله (نجاحاً أو فشلاً).
        return buildHesabMaterialApp(_home);
      },
    );
  }

  /// الشاشة الحالية في المرحلة 2: نجاح → الهيكل؛ فشل → الشاشة الحمراء.
  Widget get _home {
    if (_booted) {
      return RootShell(appState: _state);
    }
    return FatalErrorScreen(error: _bootError!, stackTrace: _bootStack);
  }
}

/// الإطار الأول ASCII المضمون — البنية الحرفية التي أثبتت رسمها على
/// الجهاز الحقيقي في BOOT TEST 6.0.5+53 (Directionality RTL +
/// MaterialApp + Scaffold أحمر + نص ثابت ASCII).
///
/// حظر صارم: **لا رمز عربي إطلاقاً** في هذا الإطار — لا توطين ولا خط
/// مرفق ولا AppState ولا بيانات. بوابة الاختبار تفحص الخلو من الرموز
/// العربية في الشجرة المرسومة وترفض أي عودة للنص العربي هنا.
class _AsciiFirstFrame extends StatelessWidget {
  const _AsciiFirstFrame();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.red,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Text(
                  kAsciiBootTitle,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 16),
                Text(
                  kAsciiBootStatus,
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
                SizedBox(height: 12),
                Text(
                  'version $kAppVersion — first frame guaranteed',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// لوحة ASCII الحمراء لخطأ قاتل وقع قبل تركيب المرحلة 2 — نفس بنية
/// الإطار الأول المثبتة: Scaffold أحمر + نصوص، والعنوان ASCII. نص
/// الاستثناء وأثر المكدس يظهران كما هما (قد يحملان عربية من رسائل
/// التهيئة نفسها، والخط المرفق يغطيها بعد تركيب المرحلة 2 فقط).
class _AsciiFatalScreen extends StatelessWidget {
  final Object error;
  final StackTrace? stackTrace;

  const _AsciiFatalScreen({required this.error, required this.stackTrace});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: MaterialApp(
        home: Scaffold(
          backgroundColor: const Color(0xFF7F1D1D),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'FATAL BOOT ERROR — $kAsciiBootTitle',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Exception:',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$error',
                    style:
                        const TextStyle(color: Color(0xFFFECACA), fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'StackTrace:',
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
