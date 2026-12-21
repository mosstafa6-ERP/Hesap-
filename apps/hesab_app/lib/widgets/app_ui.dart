/// مكونات واجهة 2026 المشتركة — الأغطية الموحدة للنوافذ والقوائم.
///
/// هذه الطبقة عرضية حصراً: لا تلمس النواة ولا [AppState] ولا أي خدمة —
/// كل شاشة تستدعي خدماتها كما هي، والنوافذ هنا غلاف موحد يضمن على كل
/// مسار في التطبيق:
/// 1. RTL صريح واتجاه عربي واحد.
/// 2. حاوية مقيدة بارتفاع أقصى 90% من الشاشة مع تمرير داخلي.
/// 3. وعي بلوحة المفاتيح (viewInsets) فلا حقل يُحجب خلفها.
/// 4. مقبض سحب + عنوان عربي + زر إغلاق ظاهران في كل نافذة.
/// 5. SnackBar موحد: نجاح أخضر وخطأ أحمر بلا نصوص تشخيص دائمة.
library;

import 'package:flutter/material.dart';

/// نسبة الارتفاع الأقصى لأي نافذة/غلاف — من الشاشة الكاملة.
const double kMaxSheetHeightFactor = 0.90;

// ═══════════════════════════════════════════════════════════════════════════
// AppSheet — الغلاف الموحد للنوافذ السفلية (Bottom Sheet)
// ═══════════════════════════════════════════════════════════════════════════

/// نافذة سفلية منسدلة بمقبض سحب وعنوان عربي وزر إغلاق ومحتوى قابل للتمرير.
///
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
    assert(initialHeight > 0 && initialHeight <= kMaxSheetHeightFactor);
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.55),
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: _AppSheetFrame(
          title: title,
          initialHeight: initialHeight,
          scrollable: scrollable,
          child: builder(ctx),
        ),
      ),
    );
  }
}

class _AppSheetFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final double initialHeight;
  final bool scrollable;

  const _AppSheetFrame({
    required this.title,
    required this.child,
    required this.initialHeight,
    required this.scrollable,
  });

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // السقف المضمون: 90% من الشاشة مطروحاً منه لوحة المفاتيح — فلا
    // يُقص رأس النافذة فوق الحافة العلوية حين تنشط اللوحة.
    final available =
        mq.size.height * kMaxSheetHeightFactor - mq.viewInsets.bottom;
    final maxHeight = available.clamp(280.0, mq.size.height);
    final targetHeight =
        (mq.size.height * initialHeight).clamp(200.0, maxHeight);
    return Padding(
      // وعي لوحة المفاتيح: النافذة ترتفع فوق اللوحة ولا تحجب حقولها.
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        height: targetHeight,
        decoration: const BoxDecoration(
          boxShadow: [
            BoxShadow(color: Colors.black38, blurRadius: 18),
          ],
        ),
        // Material داخل الإطار: ListTile وأثر الحبر يرسم على أقرب
        // Material — بلا него يخفي خلفية الإطار التفاعل (تحذير إطار
        // Flutter) فلا يظهر اللصق ولا الموجات.
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // مقبض السحب — إشارة واضحة أن النافذة تسحب للأسفل للإغلاق.
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            // الترويسة: العنوان + زر الإغلاق — ثابتة فوق المحتوى.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // المحتوى: تمرير داخلي حصراً — لا فيض مهما طال.
            Expanded(
              child: scrollable
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: child,
                    )
                  : Padding(padding: const EdgeInsets.all(14), child: child),
            ),
          ],
        ),
        ),
      ),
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
// AppConfirmDialog — تأكيد العمليات الحساسة
// ═══════════════════════════════════════════════════════════════════════════

/// تأكيد موحد للعمليات الحساسة (حذف منطقي/إقفال/إلغاء/استعادة) —
/// يعيد true عند التأكيد وfalse عند الإلغاء ولا يفرق أي مسار آخر.
class AppConfirmDialog {
  AppConfirmDialog._();

  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'تأكيد',
    bool danger = false,
  }) async {
    final result = await AppDialog.show<bool>(
      context,
      title: title,
      builder: (ctx) => Text(message, style: const TextStyle(fontSize: 14)),
      actions: [
        TextButton(
          key: const ValueKey('confirm-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey('confirm-accept'),
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700)
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    );
    return result ?? false;
  }
}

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
