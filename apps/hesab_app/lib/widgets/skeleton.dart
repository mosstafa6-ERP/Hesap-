/// Skeletons واجهة 2026 — الهياكل العظمية الموحدة أثناء التحميل.
///
/// طبقة عرض حصراً: بلا حالة ولا خدمات ولا أي لمس للنواة أو [AppState].
/// الهدف: لا شاشة فارغة ولا مؤشر دوّار بلا سياق — القوائم أثناء التحديث
/// تعرض هياكل عظمية بنفس شكل بطاقاتها تقريباً فلا قفزة بصرية عند وصول
/// البيانات.
///
/// قرار تصميمي مقصود (2026-12-23): **لا حلقات حركة لا نهائية** هنا —
/// نبض الشكل العظمي انتقال لمرة واحدة يكتمل ويستقر (TweenAnimationBuilder)،
/// فلا يعلق `pumpAndSettle` في الاختبارات ولا يستهلك إطارات على الجهاز
/// إلى ما لا نهاية. الشكل نفسه يبقى واضحاً بلا وميض.
library;

import 'package:flutter/material.dart';

/// لون الهيكل العظمي القياسي — مشتق من ثيم الحالة الحالية حصراً ف يعمل
/// في الوضع الفاتح والليلي بالتباين الصحيح بلا ألوان ثابتة.
Color _skeletonColor(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return scheme.onSurface.withOpacity(0.10);
}

/// خط هيكلي عظمي واحد — مستطيل بحواف دائرية يقلد سطر نص أو رقماً.
///
/// [width] null يعني امتداداً كاملاً للأب (الاستخدام الشائع داخل أعمدة
/// مطروحة). الارتفاع الافتراضي 12 يقارب سطر نص عادي.
class SkeletonLine extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const SkeletonLine({
    super.key,
    this.width,
    this.height = 12,
    this.radius = 6,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      // انتقال لمرة واحدة من شفاف كامل إلى الظل النهائي — يستقر فوراً
      // ولا حلقة أبداً (pumpAndSettle آمن).
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: _skeletonColor(context),
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

/// بطاقة هيكلية عظمية — تقارب شكل بطاقة سجل (عنوان + سطران فرعيان) في
/// حاوية بحد خارجي ناعم، فتقف القائمة عند وصول البيانات بلا قفزة.
class SkeletonCard extends StatelessWidget {
  /// عدد أسطر البطاقة — 0 يعني بطاقة فارغة بهوامشها حصراً.
  final int lines;
  final EdgeInsets? padding;

  const SkeletonCard({super.key, this.lines = 3, this.padding});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: padding ?? const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: _skeletonColor(context).withOpacity(0.55),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.06),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // السطر الأول أعرض (العنوان) فالباقي تتدرج أقصر — نفس
            // إيقاع البطاقات الحقيقية بلا تفاصيل زائفة.
            SkeletonLine(height: 13, radius: 6),
            if (lines >= 2) ...[
              const SizedBox(height: 7),
              SkeletonLine(width: 200, height: 10, radius: 5),
            ],
            if (lines >= 3) ...[
              const SizedBox(height: 6),
              SkeletonLine(width: 132, height: 10, radius: 5),
            ],
          ],
        ),
      ),
    );
  }
}

/// قائمة هيكلية عظمية — [count] بطاقة هيكلية فوق بعضها، المرشح الافتراضي
/// لأي قائمة شاشة أثناء التحميل أو التحديث.
class SkeletonList extends StatelessWidget {
  final int count;
  final EdgeInsets? padding;

  const SkeletonList({
    super.key,
    this.count = 6,
    this.padding = const EdgeInsets.all(12),
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding ?? const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < count; i++) const SkeletonCard(lines: 3),
        ],
      ),
    );
  }
}

/// غلاف موحد للقوائم الحية: أثناء التحديث ([refreshing] true) تعرض
/// Skeletons بدل المحتوى فلا فراغ صامت ولا مؤشر دوّار بلا سياق، وعند
/// الاستقرار يظهر المحتوى الحقيقي كما هو بلا أي تغيير سلوكي.
///
/// [state.refreshing] مصدره [AppState.refresh] — الشاشة لا تدير علم
/// تحميل خاص إطلاقاً فلا تكرار منطق.
class SkeletonOverlay extends StatelessWidget {
  /// حالة التطبيق — تُقرأ منها حالة التحديث الحي فقط.
  final bool refreshing;

  /// المحتوى الحقيقي — يظهر كما هو حين لا تحديث جارٍ.
  final Widget child;

  /// عدد البطاقات الهيكلية المعروضة أثناء التحديث.
  final int skeletonCount;

  const SkeletonOverlay({
    super.key,
    required this.refreshing,
    required this.child,
    this.skeletonCount = 6,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        if (refreshing)
          Positioned.fill(
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface.withOpacity(0.85),
              child: SkeletonList(count: skeletonCount),
            ),
          ),
      ],
    );
  }
}
