/// حوار تأكيد العمليات الحرجة واجهة 2026 — AppConfirmDialog.
///
/// المصدر الوحيد (Zero-Double) لتأكيد العمليات الحساسة: بيع، سداد، إقفال
/// فترة، تعطيل موظف/صندوق/أصل، عكس مستند. يعيد true عند التأكيد وfalse
/// عند الإلغاء ولا يفرق أي مسار آخر. RTL صريح واتجاه عربي واحد وارتفاع
/// أقصى مضمون ومحتوى قابل للتمرير — وبيان الأثر الإجباري إن مُمرَّر.
library;

import 'package:flutter/material.dart';

/// حوار تأكيد موحد — [title] و[message] إلزاميان، و[details] سطر الأثر
/// الاختياري (مثل «سيُقلب قيد متوازن ويُحدَّث المخزون») يظهر في صندوق
/// هادئ تحت الرسالة، و[danger] يحوّل زر التأكيد أحمر للعمليات المدمرة
/// (تعطيل/عكس/إقفال)، و[confirmLabel] نص زر التأكيد.
class AppConfirmDialog {
  AppConfirmDialog._();

  static Future<bool> show(
    BuildContext context, {
    required String title,
    required String message,
    String confirmLabel = 'تأكيد',
    bool danger = false,
    String? details,
  }) async {
    final result = await showDialog<bool>(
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
                  MediaQuery.of(ctx).size.height * 0.70,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(message, style: const TextStyle(fontSize: 14)),
                  if (details != null && details.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(ctx)
                            .colorScheme
                            .surfaceContainerHighest
                            .withOpacity(0.6),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        details,
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey('confirm-cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              key: const ValueKey('confirm-accept'),
              style: danger
                  ? FilledButton.styleFrom(
                      backgroundColor: Colors.red.shade700)
                  : null,
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ),
    );
    return result ?? false;
  }
}
