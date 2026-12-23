/// الغلاف الموحد للنوافذ السفلية واجهة 2026 — AppBottomSheet.
///
/// المصدر الوحيد (Zero-Double) لضمانات النافذة السفلية على كل مسار في
/// التطبيق — الانتقال من `AppSheet` في app_ui.dart إليه تفويضاً صرفاً
/// فبقي كل استدعاء قائم يعمل حرفياً بلا تغيير:
/// 1. RTL صريح واتجاه عربي واحد.
/// 2. حاوية مقيدة بارتفاع أقصى 90% من الشاشة مع تمرير داخلي.
/// 3. وعي بلوحة المفاتيح (viewInsets) فلا حقل يُحجب خلفها.
/// 4. مقبض سحب + عنوان عربي + زر إغلاق ظاهران في كل نافذة.
/// 5. زر الرجوع يغلق النافذة حصراً (مسار Navigator مستقل فوق الجذر) —
///    ولا يخرج من التطبيق إطلاقاً.
/// 6. Material داخل الإطار فأثر الحبر واللصق يظهران بلا تحذير إطار.
library;

import 'package:flutter/material.dart';

/// نسبة الارتفاع الأقصى لأي نافذة — من الشاشة الكاملة.
const double kAppSheetMaxHeightFactor = 0.90;

/// الغلاف الموحد للنوافذ السفلية — `showModalBottomSheet` بضمانات ثابتة.
class AppBottomSheet {
  AppBottomSheet._();

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required WidgetBuilder builder,
    double initialHeight = 0.72,
    bool scrollable = true,
  }) {
    assert(initialHeight > 0 && initialHeight <= kAppSheetMaxHeightFactor);
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.55),
      shape: const RoundedRectangleBorder(),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: _AppBottomSheetFrame(
          title: title,
          initialHeight: initialHeight,
          scrollable: scrollable,
          child: builder(ctx),
        ),
      ),
    );
  }
}

class _AppBottomSheetFrame extends StatelessWidget {
  final String title;
  final Widget child;
  final double initialHeight;
  final bool scrollable;

  const _AppBottomSheetFrame({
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
        mq.size.height * kAppSheetMaxHeightFactor - mq.viewInsets.bottom;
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
