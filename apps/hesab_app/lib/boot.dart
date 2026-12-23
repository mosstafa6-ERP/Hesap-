/// الإقلاع الآمن 6.2.2+61 — إطار أول ASCII + شاشة إقلاع حية بأزرار نجاة.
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
/// فتبقى شاشة الافتتاح النظامية (اللوجو) على الشاشة إلى الأبد.
///
/// القاعدة الذهبية 6.2.2+61 على ثلاث مراحل صارمة:
///
/// 1. **الإطار الأول ASCII حصراً:** البنية الحرفية نفسها التي أثبتت
///    رسمها على الجهاز (`Directionality` RTL + `MaterialApp` + `Scaffold`
///    أحمر + نص ثابت ASCII بلا أي رمز عربي ولا توطين ولا AppState) —
///    أي لقطة شاشة تُظهر «HESAB+ BUILD 77» تحدد البناء المثبت فوراً.
/// 2. **شاشة الإقلاع الحية بعد تقديم الإطار الأول مباشرة:** تُركّب
///    المرحلة 2 (MaterialApp بالتوطين العربي والـ RTL وخط NotoSansArabic
///    المرفق) فور اكتمال أول إطار، وتعرض شاشة الإقلاع [BootProgressScreen]
///    التي **تستمع إلى AppState عبر ListenableBuilder** وتعرض: نص
///    «جارٍ تشغيل حساب+...» + مؤشر دوران + سطر التشخيص الحي (الخطوة
///    الحالية + وقت الانتظار + أي خطأ) — فلا يبقى المستخدم أمام لوجو
///    جامد أبداً.
/// 3. **مهلة 6 ثوانٍ لكل خطوة + أزرار نجاة:** كل خطوة من خطوات
///    `initialize()` محكومة بـ `.timeout(6 ثوانٍ)`؛ تجاوز المهلة أو فشل
///    أي خطوة ينتقل فوراً إلى الشاشة الحمراء العربية [FatalErrorScreen]
///    باسم الخطوة ونص الاستثناء، وبزرين: «إعادة المحاولة» و«الدخول
///    بوضع آمن (Safe Mode)» — والوضع الآمن يفتح لوحة القيادة بقاعدة
///    مبسطة بلا أي تهيئة ثقيلة فلا يبقى المستخدم عالقاً أبداً.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_state.dart';
import 'diagnostics.dart';
import 'main.dart' show RootShell, buildHesabMaterialApp, hesabThemeModeFromPref;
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
const String kAsciiBootTitle = 'HESAB+ BUILD 77';

/// خط الإقلاع ASCII الثانوي.
const String kAsciiBootStatus = 'BOOT PATH OK — LOADING';

/// نقطة الإقلاع الآمنة الوحيدة للتطبيق — يركبها main الجذري وmain حزمة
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
  /// استثناء خطوة إقلاع — يعرض [FatalErrorScreen] بأزرارها عند عدم
  /// تساويه null.
  Object? _bootError;

  /// أثر مكدس استثناء الإقلاع — يُعرض كاملاً في الشاشة الحمراء.
  StackTrace? _bootStack;

  /// الحالة التي بُنيت خلال الإقلاع — تُمرّر إلى RootShell عند النجاح.
  AppState? _state;

  /// آخر تفضيل وضع ليلي مرسوم — لنُعيد بناء MaterialApp حصراً عند
  /// تغيّره فعلاً (7.2.0+76: تطبيق الوضع الليلي الحي من نقطة الإقلاع
  /// الحقيقية نفسها بلا أي مسار موازٍ).
  String _themePrefCache = 'system';

  /// اكتمل الإقلاع بنجاح — الشاشة الرئيسية [RootShell].
  bool _booted = false;

  /// قُدّم الإطار الأول ASCII فعلياً على الشاشة — بعده حصراً تُركّب
  /// المرحلة 2 (التوطين العربي والـ RTL وشاشة الإقلاع الحية). هذا هو
  /// العقد المثبت على الجهاز: لا نص عربي قبل تقديم الإطار الأول.
  bool _firstFramePresented = false;

  @override
  void initState() {
    super.initState();
    // التقاط أخطاء الواجهة فوراً (بعد وجود الشجرة — main ركبنا قبل هذا
    // الصف): آمن داخل الاختبارات لأنه لا يلمس ErrorWidget.builder.
    installErrorCapture();
    // الطبقة 1: أي استثناء هارب على المنصة يعرض لوحة الخطأ فوراً.
    // إعادة التعيين آمنة — نفس الدالة تُعين ولا تُكدّس طبقات.
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      _reportFatal(error, stack);
      return true; // تمت المعالجة والعرض — لا شاشة بيضاء أبداً.
    };
    // التهيئة بعد أول إطار مكتمل حصراً: الإطار الأول ASCII يُرسم ويُقدّم
    // للشاشة قبل أي عمل فعلي مهما كان.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // تقديم الإطار الأول مؤكد الآن: تُركّب المرحلة 2 فوراً بشاشة
      // الإقلاع الحية العربية، ثم تبدأ الخطوات المسمّاة بمهلها الست.
      setState(() => _firstFramePresented = true);
      unawaited(_runBootSteps());
    });
  }

  /// استماع الإقلاع لحالة التطبيق — يعيد البناء حصراً عند تغيّر تفضيل
  /// الوضع الليلي فعلاً، فتتغير واجهة MaterialApp الحية فوراً من
  /// الإعدادات بلا أي مسار موازٍ ولا إشعارات مالية تعيد بناء الثيم.
  void _onBootStateThemeChanged() {
    if (!mounted || _state == null) return;
    final pref = _state!.themeModePref;
    if (pref != _themePrefCache) {
      setState(() => _themePrefCache = pref);
    }
  }

  /// تسجيل خطأ قاتل عبر المسار الصحيح لكل مرحلة:
  /// - قبل تقديم الإطار الأول: لوحة ASCII عبر [kFatalError] (بنية BOOT
  ///   TEST المثبتة — بلا نص عربي في الإطار قبل تقديمه).
  /// - أثناء الإقلاع (بعد الإطار الأول وقبل النجاح): شاشة الخطأ الحمراء
  ///   العربية **بأزرارها** عبر [_bootError] محلياً — بلا لمس
  ///   [kFatalError] حتى لا تسبق بوابة [FatalErrorGate] الشاشة
  ///   المزوّدة بالأزرار وتفقدها.
  /// - بعد نجاح الإقلاع: خطأ وقت تشغيل — عبر [kFatalError] وبوابة
  ///   [FatalErrorGate] داخل MaterialApp.
  void _reportFatal(Object error, StackTrace stack) {
    if (!_firstFramePresented || _booted) {
      reportFatalError(error, stack);
      return;
    }
    if (mounted) {
      setState(() {
        _bootError = error;
        _bootStack = stack;
      });
    }
  }

  /// خطوات الإقلاع الفعلية — بعد أول إطار، كل خطوة في try/catch خاص
  /// ومهلة 6 ثوانٍ خاصة بها داخل [AppState.initialize] نفسها.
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
      // الحالة الحقيقية فوق مخزن البيانات الفعلي — البوابة المؤهّلة
      // (7.0.0+74): لا جلسة افتراضية إطلاقاً — شاشة إنشاء المالك أو
      // الدخول تفتح حصراً. المنشئ يربط الخدمات فقط ولا يرمي أبداً،
      // والالتقاط هنا ضمانة إن تغيّر ذلك مستقبلاً.
      _state = widget.appState ?? AppState(authGateEnabled: true);
      // استماع بثيم الإقلاع: تغيّر تفضيل الوضع الليلي يعيد بناء MaterialApp
      // من هنا حصراً — إشعارات الحالة المالية لا تلمس هذه الواجهة.
      _state!.addListener(_onBootStateThemeChanged);
      unawaited(_state!.loadThemeModePref());
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
    }

    try {
      // انتظار التهيئة الفعلي (خطوات مسمّاة: مخزن → جلسة → بذر، كل خطوة
      // بمهلة 6 ثوانٍ): هذه هي التهيئة الوحيدة في التطبيق كله — RootShell
      // لا يكررها، وinitialize نفسها idempotent فلا تُنفّذ مرتين.
      await _state!.initialize();
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
    }

    // initialize تلتقط أخطاءها الداخلية (بما فيها تجاوز المهلة) في
    // bootError ولا تُلقي — الفشل الداخلي يُعرض بنفس الشاشة الحمراء
    // الكاملة بنصه وأثره وأزرارها.
    final Object? internalError = _state!.bootError;
    if (internalError != null) {
      _reportFatal(internalError, _state!.bootErrorStack ?? StackTrace.empty);
      return;
    }

    if (mounted) {
      setState(() => _booted = true);
    }
  }

  /// زر «إعادة المحاولة» على شاشة الخطأ — يعيد خطوات الإقلاع نفسها
  /// فوق الحالة الحية (ready يُصفّر والعطل يُمسح ثم initialize من جديد).
  Future<void> _retryBoot() async {
    final state = _state;
    if (state == null) return;
    if (mounted) {
      setState(() {
        _bootError = null;
        _bootStack = null;
        _booted = false;
      });
    }
    try {
      await state.retryBoot();
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
    }
    final Object? internalError = state.bootError;
    if (internalError != null) {
      _reportFatal(internalError, state.bootErrorStack ?? StackTrace.empty);
      return;
    }
    if (mounted) {
      setState(() => _booted = true);
    }
  }

  /// زر «الدخول بوضع آمن (Safe Mode)» — يضمن ألا يبقى المستخدم عالقاً
  /// أبداً: حالة جديدة بقاعدة مبسطة حصراً (بلا فحص مخزن وبلا بذرة ولا
  /// أي تهيئة ثقيلة) ثم لوحة القيادة فوراً.
  Future<void> _enterSafeMode() async {
    if (mounted) {
      setState(() {
        _bootError = null;
        _bootStack = null;
        _booted = false;
      });
    }
    try {
      // الوضع الآمن فوق البوابة نفسها (7.0.0+74): بلا مستخدمين تفتح
      // شاشة إنشاء المالك (في قاعدة الوضع الآمن المؤقتة) — لا جلسة
      // تتجاوز بوابة الدخول أبداً حتى في مسار النجاة.
      final safeState =
          AppState(safeMode: true, authGateEnabled: true);
      _state = safeState;
      await safeState.initialize();
    } catch (error, stack) {
      _reportFatal(error, stack);
      return;
    }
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
        // خطأ قاتل قبل تقديم الإطار الأول: لوحة ASCII حمراء — بلا نص
        // عربي في الإطار قبل تقديمه، بنفس بساطة مسار BOOT TEST المثبت.
        if (fatal != null && !_firstFramePresented) {
          return _AsciiFatalScreen(error: fatal, stackTrace: kFatalStack.value);
        }
        // الإطار الأول ASCII حصراً — البنية الحرفية التي أثبتت رسمها على
        // الجهاز الحقيقي، بلا أي رمز عربي ولا توطين ولا AppState.
        if (!_firstFramePresented) {
          return const _AsciiFirstFrame();
        }
        // المرحلة 2: MaterialApp الموحّد (توطين عربي وRTL وخط عربي مرفق)
        // — يُركّب فور تقديم الإطار الأول، وشاشته تتغير حيّاً مع خطوات
        // الإقلاع.
        return buildHesabMaterialApp(
          _stage2Home,
          themeMode: hesabThemeModeFromPref(
              _state?.themeModePref ?? _themePrefCache),
        );
      },
    );
  }

  /// شاشة المرحلة 2 الحية: إقلاع جارٍ → شاشة التقدم المستمِعة؛ فشل →
  /// الشاشة الحمراء بأزرار النجاة؛ نجاح → الهيكل الكامل.
  Widget get _stage2Home {
    if (_booted) {
      // نقطة الإقلاع الحقيقية حصراً — هنا وحده يُفعّل حوار الإشعارات
      // اللطيف (أول تشغيل بعد اكتمال الإقلاع)؛ كل مسارات الاختبار
      // التي تضخ RootShell/HesabApp مباشرة تبقى صامتة كالسابق.
      return RootShell(appState: _state, showNotificationsPrompt: true);
    }
    if (_bootError != null) {
      return FatalErrorScreen(
        error: _bootError!,
        stackTrace: _bootStack,
        failedStep: _state?.bootStep,
        onRetry: _retryBoot,
        onSafeMode: _enterSafeMode,
      );
    }
    return BootProgressScreen(state: _state);
  }
}

/// شاشة الإقلاع الحية — تستمع إلى [AppState] عبر [ListenableBuilder]
/// وتعرض بوضوح: «جارٍ تشغيل حساب+...» + مؤشر دوران + سطر التشخيص الحي:
/// الخطوة الحالية (bootStep) + وقت الانتظار + أي bootError.
///
/// لا تُخفي المستخدم خلف لوجو جامد أبداً: كل تحديث خطوة من
/// [AppState.initialize] يعيد رسمها فوراً، ومؤقت الثانية يحدّث زمن
/// الانتظار حياً حتى لو علّقت خطوة واحدة طويلاً.
class BootProgressScreen extends StatefulWidget {
  /// حالة الإقلاع المستمَعة إليها — null قبل إنشائها (بداية المرحلة 2).
  final AppState? state;

  const BootProgressScreen({super.key, this.state});

  @override
  State<BootProgressScreen> createState() => _BootProgressScreenState();
}

class _BootProgressScreenState extends State<BootProgressScreen> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // نبضة الثانية لتحديث «وقت الانتظار» حياً — تُلغى فور إلغاء التركيب
    // (الشاشة تُستبدل باللوحة أو بشاشة الخطأ فتُلغى تلقائياً).
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: state == null
              // قبل إنشاء AppState: مؤشر الحياة الأساسي حصراً.
              ? const _ProgressCore(stepAr: 'تهيئة مسار الإقلاع', waitSeconds: 0)
              : ListenableBuilder(
                  listenable: state,
                  builder: (context, _) {
                    return _ProgressCore(
                      stepAr: state.bootStep,
                      waitSeconds: state.bootWaitSeconds,
                      bootError: state.bootError,
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// جسم شاشة التقدم — النص العربي والمؤشر وسطر التشخيص الحي.
class _ProgressCore extends StatelessWidget {
  final String stepAr;
  final int waitSeconds;
  final Object? bootError;

  const _ProgressCore({
    required this.stepAr,
    required this.waitSeconds,
    this.bootError,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'جارٍ تشغيل حساب+...',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 20),
        const CircularProgressIndicator(),
        const SizedBox(height: 20),
        Text(
          'الخطوة الحالية: $stepAr',
          style: const TextStyle(fontSize: 14, color: Color(0xFF334155)),
        ),
        const SizedBox(height: 4),
        Text(
          'وقت الانتظار: $waitSeconds ث',
          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
        if (bootError != null) ...[
          const SizedBox(height: 8),
          Text(
            'خطأ الإقلاع: $bootError',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)),
          ),
        ],
      ],
    );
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

/// لوحة ASCII الحمراء لخطأ قاتل وقع قبل تقديم الإطار الأول — نفس بنية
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
/// تعرض اسم الخطوة الفاشلة ونص الاستثناء وStackTrace كاملين قابلين
/// للتمرير والتحديد، في أي وضع بناء (debug/profile/release) — المستخدم
/// يصوّرها ويُرسلها للمطوّر. وعلى مسار الإقلاع تحمل **زرين للنجاة**:
/// «إعادة المحاولة» و«الدخول بوضع آمن (Safe Mode)» (يظهران حصراً عند
/// تمرير المستدعيات — مسار بوابة وقت التشغيل يبقى كما هو).
class FatalErrorScreen extends StatelessWidget {
  final Object error;
  final StackTrace? stackTrace;

  /// اسم خطوة الإقلاع الفاشلة — يظهر فوق نص الاستثناء عند توفره.
  final String? failedStep;

  /// زر إعادة المحاولة — مسار الإقلاع حصراً.
  final VoidCallback? onRetry;

  /// زر الدخول بوضع آمن — مسار الإقلاع حصراً.
  final VoidCallback? onSafeMode;

  const FatalErrorScreen({
    super.key,
    required this.error,
    required this.stackTrace,
    this.failedStep,
    this.onRetry,
    this.onSafeMode,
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
                if (failedStep != null) ...[
                  Text(
                    'الخطوة الفاشلة: $failedStep',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFDE68A),
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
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
                if (onRetry != null || onSafeMode != null) ...[
                  const SizedBox(height: 20),
                  if (onRetry != null)
                    FilledButton.icon(
                      key: const ValueKey('boot-retry-button'),
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                  if (onSafeMode != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('boot-safe-mode-button'),
                      onPressed: onSafeMode,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white),
                      ),
                      icon: const Icon(Icons.shield_outlined),
                      label: const Text('الدخول بوضع آمن (Safe Mode)'),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
