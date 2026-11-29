import 'permission.dart';
import 'role.dart';

/// تُرمى حين يحاول سياق ما تجاوز صلاحياته عبر [RbacGuard.requirePermission].
///
/// يجب أن تُرفض العملية فوراً ولا تُسجَّل في سجل الأعمال كنجاح — لكن
/// **محاولة الاختراق نفسها تُسجَّل** في audit_log بوصها وصولاً مرفوضاً.
class AccessDeniedException implements Exception {
  const AccessDeniedException({
    required this.role,
    required this.permission,
    required this.operation,
    this.actorId,
  });

  /// الدور الذي حاول التنفيذ.
  final Role role;

  /// الصلاحية المطلوبة وغير الممنوحة.
  final Permission permission;

  /// اسم العملية التي حاولت التنفيذ (للسجل).
  final String operation;

  /// معرّف المستخدم إن وُجد (لربط السجل).
  final int? actorId;

  @override
  String toString() {
    final who = roleLabelAr(role);
    final what = permissionLabelAr(permission);
    return 'AccessDenied: الدور «$who» لا يملك صلاحية «$what» '
        'لتنفيذ العملية «$operation»'
        '${actorId == null ? '' : ' (المستخدم #$actorId)'}';
  }
}
