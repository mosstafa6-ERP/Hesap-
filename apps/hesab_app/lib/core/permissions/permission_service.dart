/// خدمة الأذونات الموحدة — بوابة عربية واحدة لكل طلبات الأذونات الحساسة.
///
/// العقد الصريح (6.8.0+73):
/// 1. **لا طلب جماعي إطلاقاً:** كل استدعاء [AppPermissionService.ensure]
///    يخدم إذناً واحداً محدداً فقط، والقراءة تسبق الطلب — الإذن الممنوح
///    سابقاً لا يلمس المنصة إطلاقاً.
/// 2. **الرفض المؤقت (denied):** SnackBar عربية مع زر «إعادة المحاولة»
///    يعيد الاستدعاء نفسه — لا مسار صامت.
/// 3. **الرفض الدائم (permanentlyDenied):** رسالة عربية وفتح إعدادات
///    النظام عبر [AppPermissionService.openSettings] — والمتصل يستطيع
///    إيقاف الفتح التلقائي (openSettingsOnPermanent) ليعرض نافذته الخاصة
///    (نقطة البيع تعرض نافذة بزِر «فتح الإعدادات»).
/// 4. **الوكيل المُحقن [PermissionGateway]:** كل الاختبارات تعمل فوق
///    واجهة وهمية بلا جهاز ولا منصة حقيقية.
library;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../../widgets/app_ui.dart' show showSnack;

/// الأذونات الحساسة التي يديرها التطبيق صراحةً — لا غيرها.
enum AppPermission {
  /// كاميرا مسح الباركود في نقطة البيع (CAMERA).
  camera,

  /// إشعارات أندرويد 13+ — تنبيهات المخزون والمستحقات
  /// (POST_NOTIFICATIONS).
  notifications,

  /// اختيار ملف (شعار/نسخة احتياطية) — READ_MEDIA_IMAGES على أندرويد
  /// 13+ والتخزين الأقدم داخلياً عبر الحزمة.
  files,
}

/// نتيجة [AppPermissionService.ensure] — ثلاث حالات صريحة لا غموض فيها.
enum AppPermissionStatus {
  /// ممنوح — تابع المسار العادي.
  granted,

  /// مرفوض مؤقتاً — SnackBar مع «إعادة المحاولة» من الخدمة.
  denied,

  /// مرفوض نهائياً — رسالة عربية وفتح إعدادات النظام.
  permanentlyDenied,
}

/// الرسالة العربية الافتراضية عند الرفض المؤقت — نصوص الحرفية التي
/// تعتمدها الشاشات (نقطة البيع تعتمد نص الكاميرا هذا حرفياً).
String defaultDeniedMessage(AppPermission permission) => switch (permission) {
      AppPermission.camera => 'إذن الكاميرا مرفوض — استخدم الإدخال اليدوي',
      AppPermission.notifications =>
        'إذن الإشعارات مرفوض — يمكنك تشغيله لاحقاً من بطاقة '
            '«تشغيل الإشعارات» في الإعدادات',
      AppPermission.files =>
        'إذن الملفات مرفوض — يمكنك نسخ النسخة يدوياً من النافذة التالية',
    };

/// الرسالة العربية الافتراضية عند الرفض الدائم.
String defaultPermanentlyDeniedMessage(AppPermission permission) =>
    switch (permission) {
      AppPermission.camera =>
        'إذن الكاميرا مرفوض نهائياً — فعّله من إعدادات النظام ثم عد للمسح',
      AppPermission.notifications =>
        'إذن الإشعارات مرفوض نهائياً — فُتحت إعدادات التطبيق لتفعيله يدوياً',
      AppPermission.files =>
        'إذن الملفات مرفوض نهائياً — فُتحت إعدادات التطبيق لتفعيله يدوياً',
    };

/// الوكيل المُحقَن فوق منصة الأذونات — بلا أنواع الحزمة في توقيعه ليظل
/// الاختبار الوهمي بلا استيراد أي منصة حقيقية.
abstract class PermissionGateway {
  /// الحالة الحالية للإذن — قراءة فقط بلا أي طلب.
  Future<AppPermissionStatus> statusOf(AppPermission permission);

  /// طلب نقدي واحد للإذن — لا جماعي.
  Future<AppPermissionStatus> request(AppPermission permission);

  /// فتح إعدادات النظام لهذا التطبيق (عند الرفض الدائم أو يدوياً).
  Future<bool> openAppSettings();
}

/// الوكيل الحقيقي فوق حزمة permission_handler — موافقة مالك 2026-12-22.
class PermissionHandlerGateway implements PermissionGateway {
  const PermissionHandlerGateway();

  /// تحويل حالة الحزمة إلى حالة الخدمة: الممنوح والمحدود جزئياً
  /// والمؤقت نظامياً (provisional) تكفيهما الأذونات المعلنة،
  /// والمقيّد نظامياً (restricted) يُعامل كمرفوض مؤقتاً.
  AppPermissionStatus _map(ph.PermissionStatus status) => switch (status) {
        ph.PermissionStatus.granted ||
        ph.PermissionStatus.limited ||
        ph.PermissionStatus.provisional =>
          AppPermissionStatus.granted,
        ph.PermissionStatus.permanentlyDenied =>
          AppPermissionStatus.permanentlyDenied,
        ph.PermissionStatus.denied || ph.PermissionStatus.restricted =>
          AppPermissionStatus.denied,
      };

  ph.Permission _resolve(AppPermission permission) => switch (permission) {
        AppPermission.camera => ph.Permission.camera,
        AppPermission.notifications => ph.Permission.notification,
        // قراءة الصور (READ_MEDIA_IMAGES على أندرويد 13+)؛ الحزمة تربطها
        // بالتخزين الأقدم داخلياً وفق إصدار النظام.
        AppPermission.files => ph.Permission.photos,
      };

  @override
  Future<AppPermissionStatus> statusOf(AppPermission permission) async =>
      _map(await _resolve(permission).status);

  @override
  Future<AppPermissionStatus> request(AppPermission permission) async =>
      _map(await _resolve(permission).request());

  @override
  Future<bool> openAppSettings() => ph.openAppSettings();
}

/// الخدمة الموحدة — نقطة الدخول الوحيدة لأي إذن في التطبيق كله.
class AppPermissionService {
  /// الوكيل المحقون — الافتراضي الوكيل الحقيقي فوق المنصة؛ الاختبارات
  /// تحقن وكيلاً وهمياً.
  const AppPermissionService({PermissionGateway? gateway})
      : gateway = gateway ?? const PermissionHandlerGateway();

  final PermissionGateway gateway;

  /// ضمان الإذن الواحد المطلوب فقط: قراءة أولاً، وطلب نقدي عند الرفض
  /// المؤقت حصراً، ورسائل عربية واضحة مع مخرج بديل في كل حالة.
  ///
  /// [context] اختياري — حين يُمرَّر تُعرض الرسائل العربية فوق
  /// Scaffold الحالي؛ والشاشات التي تبني UX الخاص بها (نقطة البيع
  /// ونافذة «فتح الإعدادات») تمرره null وتدير العرض بنفسها.
  Future<AppPermissionStatus> ensure(
    AppPermission permission, {
    BuildContext? context,
    String? deniedMessage,
    String? permanentlyDeniedMessage,
    bool openSettingsOnPermanent = true,
  }) async {
    var status = await gateway.statusOf(permission);
    // الإذن الممنوح سابقاً لا يُلمس — لا نافذة نظام ولا وميض إذن.
    if (status == AppPermissionStatus.denied) {
      status = await gateway.request(permission);
    }
    if (status == AppPermissionStatus.granted) {
      return AppPermissionStatus.granted;
    }
    final bool permanent = status == AppPermissionStatus.permanentlyDenied;
    if (permanent && openSettingsOnPermanent) {
      await gateway.openAppSettings();
    }
    if (context != null && context.mounted) {
      if (permanent) {
        showSnack(
          context,
          permanentlyDeniedMessage ??
              defaultPermanentlyDeniedMessage(permission),
          ok: false,
        );
      } else {
        _showDeniedWithRetry(
          context,
          permission,
          deniedMessage ?? defaultDeniedMessage(permission),
        );
      }
    }
    return status;
  }

  /// فتح إعدادات النظام يدوياً — لزر «فتح الإعدادات» في نوافذ الرفض
  /// الدائم التي تبنيها الشاشات بنفسها.
  Future<void> openSettings() => gateway.openAppSettings();

  /// SnackBar الرفض المؤقت — نص عربي واضح وزر «إعادة المحاولة» يعيد
  /// الاستدعاء نفسه (طلب نقدي جديد على الإذن نفسه لا أكثر).
  void _showDeniedWithRetry(
    BuildContext context,
    AppPermission permission,
    String message,
  ) {
    final ScaffoldMessengerState? messenger =
        ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red.shade700,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'إعادة المحاولة',
            onPressed: () {
              ensure(
                permission,
                context: context,
                deniedMessage: message,
              );
            },
          ),
        ),
      );
  }
}
