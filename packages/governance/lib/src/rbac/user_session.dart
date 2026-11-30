import 'role.dart';
import 'session_exceptions.dart';

/// جلسة المستخدم النشطة — تُمرَّر إلى كل دوال الخدمات للتحقق من الصلاحية.
///
/// تُمثّل السياق الأمني للطلب الحالي: من، بدور ما، على جهاز محدد، في وردية
/// محددة. لا تُخزَّن كلمة السر ولا أي سر هنا — فقط المعرّفات.
///
/// **دورة الحياة (Zero-Trust)**: الجلسة قد تحمل نافذة صلاحية
/// (`issuedAt` → `expiresAt`). الجلسة بلا `expiresAt` (وضع التوافق
/// القديم) لا تنتهي أبداً — لكن الكود الجديد يجب أن يُنشئ الجلسات عبر
/// [UserSession.open] لتضمن النافذة الزمنية؛ فالجلسة الخالدة تخالف
/// مبدأ الثقة الصفرية.
class UserSession {
  const UserSession({
    required this.userId,
    required this.role,
    required this.deviceId,
    required this.shiftId,
    required this.branchId,
    this.issuedAt,
    this.expiresAt,
  });

  /// تُنشئ جلسة عمل بنافذة صلاحية — المسار الموصى به للكود الجديد.
  ///
  /// [duration]: عمر الجلسة المطلوب (افتراضياً 12 ساعة = وردية مزدوجة).
  /// [now]: لحظة الإصدار — تُحقن للاختبار.
  factory UserSession.open({
    required int userId,
    required Role role,
    required String deviceId,
    required int shiftId,
    required int branchId,
    Duration duration = const Duration(hours: 12),
    DateTime? now,
  }) {
    if (duration.isNegative || duration.inMicroseconds == 0) {
      throw ArgumentError.value(
        duration,
        'duration',
        'duration must be positive - zero or inverted validity window is invalid',
      );
    }
    final issued = now ?? DateTime.now().toUtc();
    return UserSession(
      userId: userId,
      role: role,
      deviceId: deviceId,
      shiftId: shiftId,
      branchId: branchId,
      issuedAt: issued,
      expiresAt: issued.add(duration),
    );
  }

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

  /// لحظة إصدار الجلسة (UTC) — null في وضع التوافق القديم.
  final DateTime? issuedAt;

  /// لحظة انتهاء صلاحية الجلسة (UTC) — null = جلسة بلا نافذة (قديمة).
  final DateTime? expiresAt;

  /// هل الجلسة منتهية عند اللحظة المحددة؟
  ///
  /// جلسة بلا `expiresAt` لا تنتهي أبداً (توافق قديم) — يُرجع false.
  /// في `[now]` تُحقن لحظة الفحص للاختبار الحتمي.
  bool isExpired([DateTime? now]) {
    final exp = expiresAt;
    if (exp == null) return false;
    // Inverted window (bad direct construction) = expired immediately - fail closed.
    final issued = issuedAt;
    if (issued != null && exp.isBefore(issued)) return true;
    final moment = now ?? DateTime.now().toUtc();
    return !moment.isBefore(exp);
  }

  /// **يرمي [SessionExpiredException] إن كانت الجلسة منتهية** — يُستدعى
  /// من [RbacGuard.require] في بداية كل فحص.
  void assertActive({
    DateTime? now,
    String operation = 'unspecified',
  }) {
    if (isExpired(now)) {
      throw SessionExpiredException(
        userId: userId,
        expiredAt: expiresAt!,
        operation: operation,
      );
    }
  }

  @override
  String toString() =>
      'UserSession(userId: $userId, role: ${roleLabelAr(role)}, '
      'deviceId: $deviceId, shiftId: $shiftId, branchId: $branchId'
      '${expiresAt == null ? '' : ', expiresAt: $expiresAt'})';
}
