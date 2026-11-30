/// استثناءات دورة حياة الجلسة — ميثاق الحوكمة 2026 (Zero-Trust).
///
/// المبدأ: **الثقة الصفرية تعني أن الجلسة لا تعيش إلى الأبد**. جلسة منتهية
/// الصلاحية تُرفض في طبقة الخدمات عبر [RbacGuard] قبل أي فحص صلاحيات —
/// حتى لو كان الدور مديراً.
/// يُرمى حين تُمرَّر جلسة انتهت صلاحيتها إلى [RbacGuard.require].
///
/// القاعدة: انتهاء الصلاحية يُفحص **قبل** فحص الصلاحيات — لا معنى
/// لتقييم أذونات جلسة ميتة، والرد الموحّد يمنع تسريب معلومات عن
/// صلاحيات جلسة قديمة.
class SessionExpiredException implements Exception {
  const SessionExpiredException({
    required this.userId,
    required this.expiredAt,
    this.operation = 'unspecified',
  });

  /// معرّف صاحب الجلسة المنتهية.
  final int userId;

  /// لحظة انتهاء الصلاحية (UTC).
  final DateTime expiredAt;

  /// العملية التي حاولت استخدام الجلسة المنتهية.
  final String operation;

  @override
  String toString() =>
      'SessionExpired: الجلسة للمستخدم #$userId انتهت صلاحيتها في '
      '$expiredAt — العملية «$operation» مرفوضة. يجب تسجيل الدخول من جديد.';
}
