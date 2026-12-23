/// مكونات واجهة 2026 المشتركة — الأغطية الموحدة للنوافذ والقوائم.
///
/// هذه الطبقة عرضية حصراً: لا تلمس النواة ولا [AppState] ولا أي خدمة —
/// كل شاشة تستدعي خدماتها كما هي. ضمانات النافذة السفلية وحوار التأكيد
/// تعيش حصراً في ملفيهما (Zero-Double):
/// • widgets/app_bottom_sheet.dart — AppBottomSheet (المقبض والعنوان
///   والإغلاق والتمرير ووعي لوحة المفاتيح).
/// • widgets/app_confirm_dialog.dart — AppConfirmDialog (تأكيد العمليات
///   الحرجة).
/// وهنا تفويض/إعادة تصدير صرفان فبقي كل استدعاء قائم يعمل حرفياً.
/// 7.2.0+76 أضاف فوقها: [AppPressableScale] زر العمليات الحرجة بمقياس
/// ضغط ناعم 0.98 ولمس اهتزازي، و[AppSectionTransition] انتقال دخول
/// سلس (Fade+Slide لمرة واحدة) بين أقسام لوحة القيادة دون التأثير على
/// زر الرجوع.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'app_bottom_sheet.dart' show AppBottomSheet;

// إعادة التصدير — كل من يستورد app_ui.dart يظل يرى الاسمين القديمين.
export 'app_bottom_sheet.dart' show AppBottomSheet;
export 'app_confirm_dialog.dart' show AppConfirmDialog;

/// نسبة الارتفاع الأقصى لأي نافذة/غلاف — من الشاشة الكاملة.
const double kMaxSheetHeightFactor = 0.90;

// ═══════════════════════════════════════════════════════════════════
// AppSheet — تفويض صرف إلى AppBottomSheet (المصدر الوحيد)
// ═══════════════════════════════════════════════════════════════════

/// نافذة سفلية منسدلة بمقبض سحب وعنوان عربي وزر إغلاق ومحتوى قابل للتمرير.
///
/// تنفيذها الكامل حصراً في [AppBottomSheet] — هذا الاسم مظلّة توافق
/// خلفية لكل مستدعي الإصدارات السابقة، بلا أي منطق مكرر هنا.
/// [initialHeight] نسبة ارتفاع الشاشة المطلوبة عند الفتح (0.1–0.9) —
/// والمحتوى الأطول يمرر داخلياً ولا يفيض أبداً؛ ولوحة المفاتيح تدفع
/// النافذة أعلى فلا حقل يختفي خلفها.
class AppSheet {
  AppSheet._();

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
    double initialHeight = 0.72,
    bool scrollable = true,
  }) {
    return AppBottomSheet.show<T>(
      context,
      title: title,
      builder: builder,
      initialHeight: initialHeight,
      scrollable: scrollable,
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// AppDialog — الغلاف الموحد لـ AlertDialog
// ═══════════════════════════════════════════════════════════════════════════

/// حوار منبثق بارتفاع أقصى مضمون ومحتوى قابل للتمرير واتجاه عربي.
class AppDialog {
  AppDialog._();

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
    List<Widget> actions = const [],
    double maxHeightFactor = 0.70,
  }) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title, style: const TextStyle(fontSize: 17)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 480,
              maxHeight:
                  MediaQuery.of(ctx).size.height * maxHeightFactor,
            ),
            child: SingleChildScrollView(child: builder(ctx)),
          ),
          actions: actions,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// AppConfirmDialog — يعاد تصديره من app_confirm_dialog.dart (المصدر الوحيد)
// ═══════════════════════════════════════════════════════════════════════════

// ═══════════════════════════════════════════════════════════════════════════
// AppActionMenu — قائمة «المزيد» الموحدة
// ═══════════════════════════════════════════════════════════════════════════

/// عنصر قائمة إجراء — أيقونة + تسمية عربية + دالة تنفيذ.
class AppAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  const AppAction(this.label, {required this.icon, required this.onTap, this.color});
}

/// قائمة «المزيد» الموحدة — نافذة سفلية بأزرار قائمة بدل صفوف الكبسولات
/// الطويلة: كل إجراء سطر ListTile واضح بالأيقونة واللون.
class AppActionMenu {
  AppActionMenu._();

  static Future<void> show(
    BuildContext context, {
    required String title,
    required List<AppAction> actions,
  }) {
    return AppSheet.show<void>(
      context,
      title: title,
      initialHeight: 0.5,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final a in actions)
            ListTile(
              key: ValueKey('action-${a.label}'),
              leading: Icon(a.icon, color: a.color),
              title: Text(a.label, style: TextStyle(color: a.color)),
              trailing: const Icon(Icons.chevron_left, size: 18),
              onTap: () {
                Navigator.of(ctx).pop();
                a.onTap();
              },
            ),
          if (actions.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا إجراءات متاحة حالياً'),
            ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// التغذية الراجعة الموحدة — SnackBar أخضر للنجاح وأحمر للرفض
// ═══════════════════════════════════════════════════════════════════════════

/// SnackBar موحد: النجاح أخضر والرفض أحمر — يُستخدم من كل الشاشات
/// بدل نصوص `_feedback` الدائمة التي تشغل مساحة الشاشة.
void showSnack(
  BuildContext context,
  String message, {
  bool ok = true,

  /// هامش سفلي اختياري — للشاشات ذات الشريط ثابت أسفلها (نقطة البيع
  /// مثلاً) حتى لا يغطي الـ SnackBar العائم زر التنفيذ ويستولي على
  /// النقرة؛ الشاشات الأخرى تتركه صفراً فيلتصق أسفل الشاشة.
  double bottomMargin = 0,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: ok ? Colors.green.shade700 : Colors.red.shade700,
        behavior: SnackBarBehavior.floating,
        margin: bottomMargin > 0
            ? EdgeInsets.fromLTRB(12, 0, 12, bottomMargin)
            : null,
        duration: Duration(seconds: ok ? 3 : 5),
      ),
    );
}

/// تنسيق عرضي مجمّع للآلاف: 225000000 مصغر → «2,250,000.00».
/// للعرض حصراً — المال يبقى int بالوحدة الصغرى في كل الحسابات، والتنسيق
/// لا يلمس القيمة المخزنة إطلاقاً.
String formatMinorGrouped(int minor) {
  final plain = '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}';
  final dot = plain.indexOf('.');
  final whole = dot == -1 ? plain : plain.substring(0, dot);
  final frac = dot == -1 ? '' : plain.substring(dot);
  final buffer = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    final remaining = whole.length - i;
    buffer.write(whole[i]);
    if (remaining > 1 && remaining % 3 == 1) buffer.write(',');
  }
  return '$buffer$frac';
}

/// هل الرسالة نجاح؟ — استنتاج لون SnackBar من أول كلمة عربية للرسالة
/// (نفس قواعد الألوان القديمة في الشاشات المحولة حرفياً).
bool snackIsOk(String message) {
  const okPrefixes = [
    'تم', 'أُضيف', 'حُفظ', 'سُجّل', 'حُذف', 'زيادة', 'نقص', 'الجرد',
    'رُبط', 'عُلّقت', 'استُعيد', 'أُنشئت', 'أُقفلت', 'أُعيد', 'نُفّذ',
    'سند القبض', 'سند الصرف', 'فاتورة آجلة', 'عُلّقت', 'حُدّث',
  ];
  for (final p in okPrefixes) {
    if (message.startsWith(p)) return true;
  }
  return false;
}

// ═══════════════════════════════════════════════════════════════════════════
// AppPressableScale — زر العمليات الحرجة بمقياس ضغط ناعم (2026)
// ═══════════════════════════════════════════════════════════════════════════

/// زر حرج بتغذية راجعة لمسية مزدوجة: اهتزاز خفيف لحظة الضغط + انكماش
/// ناعم إلى 0.98 طالما الضغط مستمر ثم عودة مرنة — إحساس 2026 بلا أي
/// تغيير سلوكي ولا تعارض ساحرة إشارات مع الزر الداخلي (الضغط يُرصد
/// بـ Listener صرف لا GestureDetector).
///
/// [busy] true يعطّل الزر بصرياً وبفعلياً (منع النقر المزدوج على
/// العمليات الحرجة: تنفيذ البيع/السداد/الإقفال) ويحفظ المساحة نفسها
/// فلا قفزة تخطيط أثناء التنفيذ. الباني [builder] يستلم الـ callback
/// الفعّال: نفس [onPressed] حين صالح للضغط وnull أثناء التعطيل —
/// فالزر الداخلي يُبنى بذلك الـ callback مباشرة بلا تكرار منطق.
class AppPressableScale extends StatefulWidget {
  final Widget Function(VoidCallback? effectiveOnPressed) builder;
  final VoidCallback? onPressed;

  /// علم التنفيذ الجاري — يتعطل الزر ويعود تلقائياً بعد انتهاء العملية.
  final bool busy;
  final String? semanticsLabel;

  const AppPressableScale({
    super.key,
    required this.builder,
    required this.onPressed,
    this.busy = false,
    this.semanticsLabel,
  });

  @override
  State<AppPressableScale> createState() => _AppPressableScaleState();
}

class _AppPressableScaleState extends State<AppPressableScale> {
  bool _pressed = false;

  bool get _enabled => widget.onPressed != null && !widget.busy;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: _enabled,
      label: widget.semanticsLabel,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        // الرصد للعرض حصراً (مقياس + اهتزاز) — لا يدخل ساحرة الإشارات
        // فلا يعترض نقرة الزر الداخلي ولا يكرر تنفيذاً أبداً.
        onPointerDown: (_) {
          if (!_enabled) return;
          // لمس اهتزازي خفيف على العمليات الحرجة — يُلتقط بصمت في
          // الاختبارات والمنصات بلا رجل اهتزاز.
          HapticFeedback.selectionClick();
          setState(() => _pressed = true);
        },
        onPointerUp: (_) {
          if (!_pressed) return;
          setState(() => _pressed = false);
        },
        onPointerCancel: (_) {
          if (!_pressed) return;
          setState(() => _pressed = false);
        },
        child: AnimatedScale(
          scale: _pressed ? 0.98 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: AnimatedOpacity(
            opacity: widget.busy ? 0.6 : 1.0,
            duration: const Duration(milliseconds: 110),
            child: widget.builder(_enabled ? widget.onPressed : null),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// AppSectionTransition — انتقال دخول سلس بين الشاشات الرئيسية
// ═══════════════════════════════════════════════════════════════════════════

/// انتقال Fade + Slide لمرة واحدة عند تغيّر المفتاح (القسم الحالي) —
/// بديل PageRouteBuilder لأن التنقل في حساب+ استبدال قسم لا دفع مسار:
/// لا تُدفع أي route فلا يتأثر زر الرجوع إطلاقاً (مسار الرجوع القائم
/// القاعدة الذهبية باقٍ حرفياً)، والانتقال دخول فقط يكتمل ويستقر فلا
/// يعلق `pumpAndSettle` ولا يحفظ شاشتين حيتين معاً.
///
/// RTL: الانزلاق من أسفل قليلاً مع صعود — اتجاه محايد لا يعكس معنى
/// في العربية ولا يكسر أي تخطيط.
class AppSectionTransition extends StatelessWidget {
  /// مفتاح القسم الحالي — تغيّره يعيد تشغيل الانتقال مرة واحدة حصراً،
  /// وأي إشعار حالة آخر لا يعيد الحركة أبداً.
  final Key sectionKey;
  final Widget child;

  const AppSectionTransition({
    super.key,
    required this.sectionKey,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: sectionKey,
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 14),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
