import 'role.dart';

/// جلسة المستخدم النشطة — تُمرَّر إلى كل دوال الخدمات للتحقق من الصلاحية.
///
/// تُمثّل السياق الأمني للطلب الحالي: من، بدور ما، على جهاز محدد، في وردية
/// محددة. لا تُخزَّن كلمة السر ولا أي سر هنا — فقط المعرّفات.
class UserSession {
  const UserSession({
    required this.userId,
    required this.role,
    required this.deviceId,
    required this.shiftId,
    required this.branchId,
  });

  /// معرّف المستخدم (مفتاح أساسي في جدول users).
  final int userId;

  /// دور المستخدم الفعّال في هذه الجلسة.
  final Role role;

  /// بصمة الجهاز — تُسجَّل في audit_log لكل عملية.
  final String deviceId;

  /// الوردية النشطة — لتقييد الكاشير بورديته فقط.
  final int shiftId;

  /// الفرع النشط — للعزل متعدد الفروع.
  final int branchId;

  @override
  String toString() =>
      'UserSession(userId: $userId, role: ${roleLabelAr(role)}, '
      'deviceId: $deviceId, shiftId: $shiftId, branchId: $branchId)';
}
