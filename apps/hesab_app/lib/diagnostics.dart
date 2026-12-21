/// طبقة التشخيص المؤقتة — تُجعل كل ما يحدث داخل التطبيق مرئياً على الشاشة.
///
/// الخلفية: لوحة القيادة كانت تظهر شريط العنوان فقط وجسماً فارغاً على الهاتف
/// الحقيقي بينما الاختبارات 360×800 خضراء بالكامل — أي أن السبب لا يُرى من
/// الاختبارات وحدها. هذا الملف يضيف ثلاث طبقات حماية حاسمة:
///
/// 1. [installDiagnostics] (من نقاط الإقلاع الحقيقية): يعيد توجيه
///    `FlutterError.onError` ليلتقط آخر خطأ واجهة في [kLastUiError] مع
///    الإبقاء على السلوك الافتراضي، ويستبدل `ErrorWidget.builder` بلوحة خطأ
///    عربية مرئية — فلا يظهر أي استثناء كشاشة رمادية/فارغة في أي وضع بناء
///    (debug/profile/release) بعد الآن.
/// 2. [DiagnosticBar]: شريط مضغوط أعلى جسم الهيكل يعرض لحظياً: رقم البناء،
///    حالة الإقلاع، الدور الحالي، عدد الصناديق، عدد الفواتير — وعند النقر
///    تظهر التفاصيل وآخر خطأ واجهة إن وُجد. بهذا يعرف المستخدم من على الهاتف
///    مباشرة أي بناء يعمل وهل التهيئة والبيانات اكتملت فعلاً.
/// 3. [DiagnosticErrorPanel]: اللوحة العربية البديلة لأي استثناء رسم.
///
/// مهم: إطار الاختبار (flutter_test) يمنع تغيير `ErrorWidget.builder` داخل
/// نطاقات الاختبار ويؤكد ذلك بعد كل اختبار، لذا الاستبدال الكامل يجري حصراً
/// في نقاط الإقلاع الحقيقية (main الجذري للـ APK وmain التطبيق)، أما التقاط
/// الأخطاء [installErrorCapture] فهو آمن في كل المسارات بما فيها الاختبارات.
///
/// مؤقتة بحكم الوظيفة: تُحذف بعد استقرار الإقلاع على الأجهزة الحقيقية.
library;

import 'dart:async' show scheduleMicrotask, Timer;
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';

import 'app_state.dart';
import 'version.dart';

/// هل نعمل داخل إطار اختبار Flutter؟ — متغير البيئة الذي يضبطه مشغّل
/// flutter_test نفسه (النمط الموثق في مصدر Flutter)، فتُبقى نقاط الإقلاع
/// آمنة حرفياً في الاختبارات كما يوثّق رأس هذا الملف: الاستبدال الكامل
/// لـ ErrorWidget.builder يجري على الجهاز الحقيقي حصراً.
bool get _isTestEnvironment => Platform.environment.containsKey('FLUTTER_TEST');

/// آخر خطأ واجهة التُقط عبر `FlutterError.onError` — يظهر في [DiagnosticBar].
final ValueNotifier<Object?> kLastUiError = ValueNotifier<Object?>(null);

/// هل شريط التشخيص ظاهر؟ — مخفي افتراضياً على كل الشاشات العادية بعد
/// استقرار الإقلاع: بياناته محفوظة كاملة لكنه لا يشغل مساحة دائمة أعلى
/// كل شاشة. يُعرض من الإعدادات ← تشخيص متقدم (تفعيل/تعطيل محفوظ للجلسة)،
/// أو عند الضغط المطول على عنوان أي شاشة **لفترة مؤقتة** (8 ثوانٍ) فقط.
final ValueNotifier<bool> kDiagnosticsVisible = ValueNotifier<bool>(false);

/// مؤقّت الإخفاء التلقائي للعرض المؤقت (الضغط المطول) — يُلغى عند أي
/// تفعيل جديد أو تفعيل مفتاح الإعدادات فلا تتضارب المسارات.
Timer? _diagnosticsAutoHideTimer;

/// مدة العرض المؤقت للضغط المطول — ثماني ثوانٍ كافية لقراءة الحالة.
const Duration kDiagnosticsTemporaryDuration = Duration(seconds: 8);

/// إظهار/إخفاء شريط التشخيص دائماً — نقطة التحكم من مفتاح الإعدادات
/// («تشخيص متقدم»): الاختيار محفوظ للجلسة كلها حتى تغييره مرة أخرى.
void toggleDiagnosticsBar() {
  // أي تفعيل دائم يلغي العرض المؤقت المعلّق فلا تعود إخفاء مفاجئ.
  _diagnosticsAutoHideTimer?.cancel();
  _diagnosticsAutoHideTimer = null;
  kDiagnosticsVisible.value = !kDiagnosticsVisible.value;
}

/// إظهار مؤقت للشريط — مسار الضغط المطول على عنوان أي شاشة: يظهر فوراً
/// ثم يختفي وحده بعد ثماني ثوانٍ فلا يبقى ظاهراً بالخطأ أبداً، وضغط
/// مطول ثانٍ يخفيه فوراً (إلغاء المؤقّت) — نفس سلوك التبديل القديم
/// مع إضافة الإخفاء التلقائي.
void showDiagnosticsBarTemporarily() {
  if (kDiagnosticsVisible.value) {
    // ضغط مطول ثانٍ أثناء العرض المؤقت = إخفاء فوري بلا انتظار.
    _diagnosticsAutoHideTimer?.cancel();
    _diagnosticsAutoHideTimer = null;
    kDiagnosticsVisible.value = false;
    return;
  }
  kDiagnosticsVisible.value = true;
  _diagnosticsAutoHideTimer?.cancel();
  _diagnosticsAutoHideTimer = Timer(kDiagnosticsTemporaryDuration, () {
    kDiagnosticsVisible.value = false;
  });
}

/// إلغاء المؤقّت المعلّق — نقطة تنظيف للاختبارات والإغلاق فلا يبقى
/// مؤقّت معلّق بعد نهاية أي اختبار.
void cancelDiagnosticsAutoHide() {
  _diagnosticsAutoHideTimer?.cancel();
  _diagnosticsAutoHideTimer = null;
}

/// المعالج المُركَّب حالياً — لمنع تكديس طبقات فوق بعضها عند تعدد مسارات
/// الإقلاع (main الجذري + main التطبيق + إعادة تركيب الهيكل في الاختبارات):
/// إذا كان `FlutterError.onError` هو معالجنا نفسه فالتركيب قد تم ولا يُعاد.
void Function(FlutterErrorDetails)? _installedErrorHandler;

/// تركيب **التقاط** الأخطاء فقط — يُسجل آخر استثناء واجهة في [kLastUiError]
/// ويمرره للمعالج السابق دون أي تغيير في سلوك العرض.
///
/// آمنة داخل نطاقات الاختبار: لا تلمس `ErrorWidget.builder` إطلاقاً (إطار
/// الاختبار يمنع تغييره داخل الاختبارات ويؤكد ذلك بعد كل اختبار)، وهي
/// الواجهة التي يستدعيها الهيكل عند إطاره ضماناً لأي مسار إقلاع بديل.
/// مركَّبة مرة واحدة لكل عملية: الاستدعاء المتكرر لا يُكدِّس المعالجات.
void installErrorCapture() {
  if (identical(FlutterError.onError, _installedErrorHandler)) return;
  final previousHandler = FlutterError.onError;
  void handler(FlutterErrorDetails details) {
    // التأجيل بميكروتاسك إلزامي: أخطاء الرسم (overflow مثلاً) تُبلَّغ أثناء
    // مرحلة الطلاء من الإطار — الإسناد المتزامن لـ [kLastUiError] هنا يشغّل
    // setState في ValueListenableBuilder أثناء الإطار نفسه فترمي «Build
    // scheduled during frame». الميكروتاسك يعمل بعد اكتمال الإطار بأمان.
    scheduleMicrotask(() {
      kLastUiError.value = details.exception;
    });
    if (previousHandler != null) {
      previousHandler(details);
    } else {
      FlutterError.presentError(details);
    }
  }

  _installedErrorHandler = handler;
  FlutterError.onError = handler;
}

/// تركيب طبقات التشخيص الكاملة — لنقاط الإقلاع الحقيقية فقط (خارج نطاقات
/// الاختبار): التقاط الأخطاء أعلاه + استبدال `ErrorWidget.builder` بلوحة
/// الخطأ العربية [DiagnosticErrorPanel] فلا يظهر أي استثناء شاشة رمادية/
/// فارغة في أي وضع بناء (debug/profile/release) على الجهاز الحقيقي.
///
/// لا تُلقي أبداً ولا تكسر السلوك الافتراضي: الخطأ يُسجل في [kLastUiError]
/// ثم يُمرر للمعالج السابق (السجل/الإطار) كما هو.
void installDiagnostics() {
  installErrorCapture();
  // داخل نطاقات الاختبار: لا استبدال للباني إطلاقاً — إطار الاختبار يؤكد
  // بقاءه الافتراضياً بعد كل اختبار (والاستعادة عبر addTearDown تأتي بعد
  // التحقق في بعض الإصدارات). الاستبدال الكامل مسار الجهاز الحقيقي حصراً،
  // ولوحة الخطأ العربية تُفحص في الاختبارات باستدعاء الباني مباشرة.
  if (_isTestEnvironment) return;
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return DiagnosticErrorPanel(exception: details.exception);
  };
}

/// لوحة الخطأ العربية البديلة — تظهر مكان أي ويدجت فشل رسمه.
///
/// الهدف: لا فراغ صامت إطلاقاً. أي استثناء يظهر نصّه الكامل بالأحمر داخل
/// حدود الشاشة، قابل للتمرير إن طال، في أي وضع بناء.
class DiagnosticErrorPanel extends StatelessWidget {
  final Object exception;

  const DiagnosticErrorPanel({super.key, required this.exception});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: const Color(0xFF7F1D1D),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.bug_report, color: Colors.white, size: 18),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'حدث خطأ في الواجهة — هذا النص بديل الشاشة الفارغة:',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SelectableText(
                '$exception',
                style: const TextStyle(color: Color(0xFFFECACA), fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// شريط التشخيص المضغوط — يُبنى من [AppState] الحية لا من نسخ مجمدة.
///
/// مخفي افتراضياً ([kDiagnosticsVisible] = false): لا يشغل مساحة دائمة
/// أعلى كل شاشة بعد استقرار الإقلاع — بياناته محفوظة كاملة ويظهر فوراً
/// عند الضغط المطول على عنوان AppBar أو من مفتاح الإعدادات. وصف واحد
/// ملفوف يقبل الانكسار لأكثر من سطر على أضيق الشاشات (Wrap لا Row)،
/// والنقر عليه يبدّل بين المختصر والتفصيل (بما فيه آخر خطأ واجهة).
class DiagnosticBar extends StatefulWidget {
  final AppState state;

  const DiagnosticBar({super.key, required this.state});

  @override
  State<DiagnosticBar> createState() => _DiagnosticBarState();
}

class _DiagnosticBarState extends State<DiagnosticBar> {
  bool _expanded = false;

  String get _bootStateAr {
    if (widget.state.bootError != null) return 'خطأ إقلاع';
    if (!widget.state.ready) return 'قيد التهيئة';
    return 'جاهز';
  }

  /// لقطة العدادات الحية — آمنة: أي فشل يظهر كعلامة «؟» ولا يُسقط الشريط.
  (int, int, int) get _counts {
    try {
      return (
        widget.state.registers.length,
        widget.state.items.length,
        widget.state.invoices.length,
      );
    } catch (_) {
      return (-1, -1, -1);
    }
  }

  @override
  Widget build(BuildContext context) {
    // المخفي افتراضياً: صفّر كامل المساحة — البيانات باقية والمفتاح
    // (الضغط المطول على العنوان / مفتاح الإعدادات) يعيده في أي لحظة.
    return ValueListenableBuilder<bool>(
      valueListenable: kDiagnosticsVisible,
      builder: (context, visible, _) {
        if (!visible) return const SizedBox.shrink();
        return _buildBar(context);
      },
    );
  }

  Widget _buildBar(BuildContext context) {
    final (registersCount, itemsCount, invoicesCount) = _counts;
    final bootError = widget.state.bootError;
    // ListenableBuilder فوق الجلسة الحية: تغيير الدور من أي شاشة يعيد
    // بناء الشريط فوراً — فلا يظهر دور قديم بينما الجلسة الحالية محاسب
    // (إصلاح عدم تطابق الدور المعروض).
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) => Material(
      color: const Color(0xFF0F172A),
      child: SafeArea(
        top: false,
        child: ValueListenableBuilder<Object?>(
          valueListenable: kLastUiError,
          builder: (context, lastError, _) {
            return InkWell(
              onTap: () => setState(() => _expanded = !_expanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Icon(Icons.monitor_heart_outlined,
                            size: 14, color: Color(0xFF7DD3FC)),
                        _chip('البناء $kAppBuild'),
                        _chip('الحالة: $_bootStateAr'),
                        _chip('الدور: ${widget.state.session.role.ar}'),
                        _chip('صناديق: ${registersCount < 0 ? "؟" : registersCount}'),
                        _chip('أصناف: ${itemsCount < 0 ? "؟" : itemsCount}'),
                        _chip('فواتير: ${invoicesCount < 0 ? "؟" : invoicesCount}'),
                        _chip('الخطوة: ${widget.state.bootStep}'),
                        Icon(
                          _expanded
                              ? Icons.expand_less
                              : Icons.expand_more,
                          size: 16,
                          color: const Color(0xFF7DD3FC),
                        ),
                      ],
                    ),
                    if (_expanded) ...[
                      const SizedBox(height: 4),
                      Text(
                        'المستخدم: ${widget.state.session.userId} — القسم: ${widget.state.selectedSection.titleAr}',
                        style: const TextStyle(
                            color: Color(0xFF94A3B8), fontSize: 11),
                      ),
                      if (bootError != null)
                        Text(
                          'خطأ الإقلاع: $bootError',
                          style: const TextStyle(
                              color: Color(0xFFFCA5A5), fontSize: 11),
                        ),
                      if (lastError != null)
                        Text(
                          'آخر خطأ واجهة: $lastError',
                          style: const TextStyle(
                              color: Color(0xFFFCA5A5), fontSize: 11),
                        ),
                      if (bootError == null && lastError == null)
                        const Text(
                          'لا أخطاء مسجلة حتى الآن.',
                          style: TextStyle(
                              color: Color(0xFF94A3B8), fontSize: 11),
                        ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
      ),
    );
  }

  Widget _chip(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFFE2E8F0),
        fontSize: 11,
      ),
    );
  }
}
