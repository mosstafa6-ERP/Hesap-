/// حوار الإشعارات اللطيف — وحدة مستقلة واحدة تحمل علامة الإقلاع والحوار
/// نفسه (6.8.0+73).
///
/// العقد الصريح:
/// 1. الطلب الأولى لطيف عبر حوار يشرح الفائدة («لتصلك تنبيهات المخزون
///    والمستحقات») قبل أي نداء للمنصة — لا طلب جماعي ولا صمت.
/// 2. رفض المستخدم («لاحقاً») يُسجَّل في [NotificationsPromptState] فيصمت
///    الطلب التلقائي بعده حصراً في هذا الإقلاع؛ التشغيل اليدوي يبقى من
///    بطاقة «تشغيل الإشعارات» في الإعدادات دائماً.
/// 3. التخزين في التطبيق كله داخل الذاكرة (InMemoryDb) — فعلامة الإقلاع
///    هنا هي المستوى الصحيح الوحيد بلا أي اعتماد تخزين جديد.
library;

import 'package:flutter/material.dart';

import 'permission_service.dart';

/// علامة رفض حوار الإشعارات لهذا الإقلاع — نقطة التحكم الواحدة من زر
/// «لاحقاً»؛ الاختبارات تصفّرها في بدايتها لعزل كل حالة.
class NotificationsPromptState {
  NotificationsPromptState._();

  /// رُفض الحوار في هذا الإقلاع — الطلب التلقائي يصمت بعده حصراً.
  static bool dismissed = false;

  /// تسجيل الرفض.
  static void dismiss() {
    dismissed = true;
  }
}

/// حوار الفائدة اللطيف — يعيد true عند «تمكين الإشعارات» وfalse عند
/// «لاحقاً» وnull عند أي إغلاق خارجي.
Future<bool?> showNotificationsBenefitDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('تشغيل الإشعارات؟'),
        content: const Text(
            'لتصلك تنبيهات المخزون والمستحقات ومتابعة العمليات لحظياً '
            '— يمكنك تعطيلها لاحقاً من بطاقة «تشغيل الإشعارات» في '
            'الإعدادات.'),
        actions: [
          TextButton(
            key: const ValueKey('notifications-prompt-later'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('لاحقاً'),
          ),
          FilledButton(
            key: const ValueKey('notifications-prompt-enable'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('تمكين الإشعارات'),
          ),
        ],
      ),
    ),
  );
}

/// مسار الحوار الكامل: الحوار ثم الطلب النقدي عبر الخدمة الموحدة عند
/// التمكين، أو تسجيل الرفض عند «لاحقاً». أي فشل مبتلع بالكامل — غياب
/// الإذن لا يكسر أي شاشة إطلاقاً (الإشعارات المحلية تعمل بلا منصة
/// الإشعارات، والبطاقة اليدوية تبقى البديل الدائم).
Future<void> runNotificationsPrompt(
  BuildContext context,
  AppPermissionService service,
) async {
  try {
    final bool? enable = await showNotificationsBenefitDialog(context);
    if (!context.mounted) return;
    if (enable == true) {
      await service.ensure(AppPermission.notifications, context: context);
    } else {
      NotificationsPromptState.dismiss();
    }
  } on Object {
    // بلا أي كسر — الرفض أو الفشل يترك كل شيء يعمل كالسابق.
  }
}
