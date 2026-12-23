/// حالة الخطأ الموحدة واجهة 2026 — AppErrorState.
///
/// طبقة عرض حصراً: لا تلمس النواة ولا [AppState]. نمط واحد لكل مسار فشل
/// داخل الشاشات: أيقونة تحذير واضحة (نصية لا لونية حصراً — قاعدة إتاحة
/// «لا تمييز باللون وحده») + رسالة عربية مفهومة + تفاصيل اختيارية
/// قابلة للتمرير + زر إعادة المحاولة بمساحة لمس ≥ 44 بكسل.
library;

import 'package:flutter/material.dart';

/// حالة خطأ موحدة — رسالة عربية + زر «إعادة المحاولة» + تفاصيل اختيارية.
///
/// [message] الرسالة العربية المفهومة للمستخدم، [onRetry] إجراء إعادة
/// المحاولة، [details] تفصيل تقني اختياري (نص الاستثناء) يظهر بحجم صغير
/// تحت الرسالة، [retryLabel] نص الزر (الافتراضي «إعادة المحاولة»)، و
/// [retryKey] مفتاح اختبار الزر.
class AppErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final String? details;
  final String retryLabel;
  final Key? retryKey;

  const AppErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.details,
    this.retryLabel = 'إعادة المحاولة',
    this.retryKey,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final errorColor = scheme.error;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 72,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: errorColor.withOpacity(0.10),
              ),
              child: Icon(Icons.error_outline, size: 36, color: errorColor),
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: errorColor,
                  ),
            ),
            if (details != null) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 120),
                child: SingleChildScrollView(
                  child: Text(
                    details!,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            // مساحة لمس مضمونة ≥ 44 بكسل ارتفاعاً — قاعدة الإتاحة.
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Semantics(
                button: true,
                label: retryLabel,
                child: FilledButton.icon(
                  key: retryKey,
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh, size: 20),
                  label: Text(retryLabel),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
