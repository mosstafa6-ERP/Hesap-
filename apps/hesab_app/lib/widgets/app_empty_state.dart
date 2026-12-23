/// حالة الفراغ الموحدة واجهة 2026 — AppEmptyState.
///
/// طبقة عرض حصراً: لا تلمس النواة ولا [AppState] ولا أي خدمة. نمط واحد
/// لكل شاشة: دائرة أيقونة ناعمة + عنوان عربي بارز + سطر توضيحي هادئ +
/// زر إجراء اختياري. بلا ألوان ثابتة — كل شيء من الثيم الحالي ف يعمل
/// في الوضع الفاتح والليلي بالتباين الصحيح.
///
/// قرار تصميمي مقصود: لا حركة لا نهائية ولا وميض — انتقال دخول لمرة
/// واحدة يكتمل ويستقر فلا يعلق `pumpAndSettle` في الاختبارات.
library;

import 'package:flutter/material.dart';

/// حالة فراغ موحدة — تُستبدل بكل «لا توجد…» نصية مبعثرة في الشاشات.
///
/// [icon] أيقونة دلالية، [title] العنوان القصير، [subtitle] التوضيح
/// العربي الطويل، [actionLabel]/[onAction] زر الإجراء الرئيسي (اختياري —
/// مثل «ابدأ البيع» أو «إضافة صنف»)، و[actionKey] مفتاح اختبار الزر.
class AppEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Key? actionKey;

  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
    this.actionKey,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 200),
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Center(
        child: SingleChildScrollView(
          // AlwaysScrollable: الشاشة الفارغة تظل قابلة للسحب للأسفل
          // فيعمل Pull-to-refresh الموحد حتى بلا أي بيانات.
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: scheme.primary.withOpacity(0.10),
                ),
                child: Icon(icon, size: 34, color: scheme.primary),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  button: true,
                  label: actionLabel,
                  child: FilledButton.icon(
                    key: actionKey,
                    onPressed: onAction,
                    icon: const Icon(Icons.play_arrow, size: 20),
                    label: Text(actionLabel!),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
