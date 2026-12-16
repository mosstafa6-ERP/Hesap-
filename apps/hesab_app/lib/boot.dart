/// بوابة الإقلاع الجذرية — كل استثناء غير ملتقط يظهر شاشة حمراء لا بيضاء.
///
/// الخلفية الموثقة: على الجهاز الحقيقي ظلّت لوحة القيادة بيضاء تحت شريط
/// العنوان بينما كل الاختبارات خضراء. أي استثناء غير ملتقط في مسار الإقلاع
/// (مهام غير متزامنة، مستمعون، مؤقّتات) كان يبتلع بإطار الرسم صامتاً —
/// هذا الملف يسدّ الباب بالكامل عبر ثلاث طبقات إلزامية:
///
/// 1. `PlatformDispatcher.instance.onError`: أي استثناء غير متزامن هارب من
///    التطبيق يُلتقط ويعرض [FatalErrorScreen] الحمراء بنص الاستثناء
///    وStackTrace الكامل — لا شاشة بيضاء في أي وضع بناء.
/// 2. `runZonedGuarded`: يغلف نقطة الإقلاع نفسها فيلتقط ما يهرب من النطاق.
/// 3. [FatalErrorGate]: بوابة داخل شجرة الواجهة عبر `MaterialApp.builder`
///    تُبدّل كامل الشاشة باللوحة الحمراء لحظة تسجيل خطأ قاتل.
///
/// كذلك [bootHesabApp] يرسم **أول إطار بدائي** لا يعتمد على أي شيء («تشخيص:
/// بدأ الإقلاع») قبل أي انتظار، ثم ينتظر اكتمال تهيئة البيانات والجلسة
/// (خطوات مسمّاة في [AppState.initialize]) قبل تركيب التطبيق الحقيقي —
/// أثناءه يظهر مؤشر تحميل صريح، وعند الفشل رسالة عربية مع إعادة محاولة.
library;

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app_state.dart';
import 'diagnostics.dart';
import 'main.dart' show HesabApp;

/// آخر خطأ قاتل غير ملتقط — يشغّل [FatalErrorGate].
final ValueNotifier<Object?> kFatalError = ValueNotifier<Object?>(null);

/// تتبّع الاستثناء القاتل الأخير — يُعرض كاملاً في [FatalErrorScreen].
final ValueNotifier<StackTrace?> kFatalStack = ValueNotifier<StackTrace?>(null);

/// تسجيل خطأ قاتل — نقطة التقاء المعالجين الثلاثة كلهم.
void reportFatalError(Object error, StackTrace stack) {
  kFatalError.value = error;
  kFatalStack.value = stack;
}

/// نقطة الإقلاع الوحيدة للتطبيق — يفوق APK الهاتف والاختبار الجذري.
///
/// الترتيب حرفياً (6.0.5+53 — لا شاشة بيضاء أبداً):
/// 1. معالج `PlatformDispatcher.instance.onError` — قبل أي شيء آخر.
/// 2. `runZonedGuarded` يغلف التهيئة والتشغيل معاً.
/// 3. `WidgetsFlutterBinding.ensureInitialized` قبل أي واجهة.
/// 4. `runApp` بأول إطار بدائي [PrimitiveBootScreen] **قبل أي تهيئة**
///    — بلا MaterialApp ولا حالة ولا بيانات ولا شرط ولا انتظار قبله؛
///    إن ظهر نصه على الهاتف فمحرك العرض وrunApp يعملان قطعاً.
/// 5. try/catch يلف كل خطوات التهيئة (installDiagnostics، AppState،
///    `await state.initialize()`) — وعند أي خطأ يُعرض عبر `runApp`
///    مباشرة شاشة حمراء كاملة [FatalErrorScreen] بنص الخطأ وStackTrace
///    (بلا اعتماد على ValueNotifier قبل وجود شجرة واجهة).
/// 6. `runApp` ثانٍ يركّب التطبيق الحقيقي فوق الحالة المكتملة — التهيئة
///    الوحيدة تجري هنا، وRootShell لا يستدعي initialize مرة ثانية.
Future<void> bootHesabApp() async {
  // الطبقة 1: أي استثناء هارب على المنصة يعرض الشاشة الحمراء فوراً.
  // إعادة التركيب المتكررة آمنة — نفس الدالة تُعين ولا تُكدِّس.
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    reportFatalError(error, stack);
    return true; // تمت المعالجة والعرض — لا شاشة بيضاء بعد الآن.
  };

  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // الإطار الأول البدائي فوراً وقبل أي تهيئة وبلا أي شرط أو انتظار
    // قبله: لا يعتمد إلا على المحرك نفسه. إن ظهر نصه على الهاتف فالمحرك
    // وrunApp يعملان والعطل إن وُجد في التهيئة بعدهما؛ وإن لم يظهر إطلاقاً
    // (شاشة بيضاء صرفة) فالعطل في المحرك/نقطة الدخول لا في منطق Dart.
    runApp(const PrimitiveBootScreen());

    try {
      // كل خطوات التهيئة داخل try/catch واحد — أي فشل فيها يعرض عبر
      // runApp مباشرة الشاشة الحمراء الكاملة بنص الاستثناء وStackTrace.
      installDiagnostics();

      // الحالة الحقيقية فوق مخزن البيانات الفعلي للتطبيق — لا Mocks.
      final AppState state = AppState();

      // انتظار التهيئة الفعلي: خطوات مسمّاة (مخزن → جلسة → بذر). هذه
      // هي التهيئة الوحيدة في التطبيق كله — RootShell لا يكررها.
      await state.initialize();

      // التطبيق الحقيقي فوق الحالة: جاهز → اللوحة الكاملة؛ فاشل → شاشة
      // الخطأ العربية مع إعادة المحاولة؛ أي استثناء قاتل لاحق → الشاشة
      // الحمراء عبر FatalErrorGate داخل بوابات التطبيق نفسها.
      runApp(HesabApp(appState: state));
    } catch (error, stack) {
      // شاشة حمراء كاملة عبر runApp مباشرة — لا اعتماد على ValueNotifier
      // قبل وجود شجرة واجهة، ولا شاشة بيضاء في أي حال.
      runApp(FatalErrorScreen(error: error, stackTrace: stack));
    }
  }, (Object error, StackTrace stack) {
    // الطبقة 2: ما هرب من النطاق يُسجَّل قاتلاً — وبما أن أول runApp
    // يجري قبل أي تهيئة فالشجرة موجودة غالباً وFatalErrorGate يعرض
    // الشاشة الحمراء عبر المُسجِّلات. وللأمان قبل وجود أي شجرة أيضاً
    // يُحاول تركيب الشاشة الحمراء مباشرة عبر runApp (لا يضر إن كانت
    // الشجرة موجودة — نفس النتيجة بصرياً).
    reportFatalError(error, stack);
    try {
      runApp(FatalErrorScreen(error: error, stackTrace: stack));
    } catch (_) {
      // لا binding بعد أو runApp ممنوع في هذا السياق — التسجيل أعلاه
      // يكفي لأن الشجرة إن وُجدت تعرض الخطأ عبر FatalErrorGate.
    }
  });
}

/// أول إطار بدائي على الإطلاق — لا يعتمد على أي شيء في التطبيق كله.
///
/// Scaffold ونص ثابت فقط: بلا MaterialApp ولا Theme ولا AppState ولا
/// قاعدة بيانات ولا أي حالة. وظيفته التشخيصية الحاسمة على الجهاز الحقيقي:
/// إن ظهر «تشخيص: بدأ الإقلاع» فمحرك العرض وrunApp يعملان والعطل إن وُجد
/// في التهيئة بعدهما؛ وإن لم يظهر إطلاقاً (شاشة بيضاء صرفة) فالعطل في
/// محرك الرسم (Impeller/Vulkan) أو نقطة الدخول لا في منطق Dart — وهذا
/// يميز الحالتين بدقة من أول نظرة على الهاتف.
class PrimitiveBootScreen extends StatelessWidget {
  const PrimitiveBootScreen({super.key});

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
                Icons.power_settings_new,
                color: Color(0xFF7DD3FC),
                size: 40,
              ),
              SizedBox(height: 12),
              Text(
                'تشخيص: بدأ الإقلاع',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 6),
              Text(
                'محرك العرض يعمل — تُركَّب الواجهة الكاملة بعد لحظات…',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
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

/// الشاشة الحمراء الكاملة — بديل أي شاشة بيضاء/رمادية عند خطأ غير ملتقط.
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
