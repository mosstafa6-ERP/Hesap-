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
/// كذلك [bootHesabApp] ينتظر اكتمال تهيئة البيانات والجلسة (خطوات مسمّاة
/// في [AppState.initialize]) قبل أن ترسم اللوحة محتواها — أثناءه يظهر مؤشر
/// تحميل صريح، وعند الفشل رسالة عربية مع إعادة محاولة.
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
/// الترتيب حرفياً:
/// 1. معالج `PlatformDispatcher.instance.onError` — قبل أي شيء آخر.
/// 2. `runZonedGuarded` يغلف التهيئة والتشغيل معاً.
/// 3. `WidgetsFlutterBinding.ensureInitialized` قبل أي واجهة.
/// 4. تركيب طبقة التشخيص (FlutterError.onError + ErrorWidget.builder).
/// 5. `runApp` بأول إطار من حالة التحميل الصريحة — لا فراغ أبداً.
/// 6. `await initialize()` — التهيئة والجلسة والبذرة مُنتظَرة فعلياً؛
///    أول إطار للوحة لا يُرسم قبل اكتمالها.
Future<void> bootHesabApp() async {
  // الطبقة 1: أي استثناء هارب على المنصة يعرض الشاشة الحمراء فوراً.
  // إعادة التركيب المتكررة آمنة — نفس الدالة تُعين ولا تُكدِّس.
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    reportFatalError(error, stack);
    return true; // تمت المعالجة والعرض — لا شاشة بيضاء بعد الآن.
  };

  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    installDiagnostics();

    // الحالة الحقيقية فوق مخزن البيانات الفعلي للتطبيق — لا Mocks.
    final AppState state = AppState();

    // الإطار الأول: شاشة تحميل صريحة داخل بوابات RootShell الصريحة.
    runApp(HesabApp(appState: state));

    // انتظار التهيئة الفعلي: خطوات مسمّاة (مخزن → جلسة → بذر) — أول إطار
    // للوحة لا يُرسم قبل اكتمالها. الفشل يعرض رسالة عربية + إعادة محاولة.
    await state.initialize();
  }, (Object error, StackTrace stack) {
    // الطبقة 2: ما هرب من النطاق يعرض الشاشة الحمراء نفسها.
    reportFatalError(error, stack);
  });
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
