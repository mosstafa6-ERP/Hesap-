import 'access_denied_exception.dart';
import 'permission.dart';
import 'role.dart';
import 'role_permissions.dart';
import 'user_session.dart';

/// **البوابة المركزية للتحقق من الصلاحيات — ميثاق الحوكمة 2026.**
///
/// القاعدة العليا: **ممنوع إخفاء الأزرار كحماية**. التحقق يتم في طبقة
/// الخدمات عبر استدعاء [requirePermission] في **بداية كل دالة كتابة أو
/// قراءة حساسة**. الواجهة قد تخفي الأزرار لتجربة المستخدم، لكن الخدمة
/// تتحقق مركزياً ولا تثق بالواجهة أبداً.
///
/// مثال الاستخدام:
/// ```dart
/// Future<Invoice> createInvoice(InvoiceDraft draft, UserSession s) async {
///   RbacGuard.requirePermission(s.role, Permission.createSale, s.userId,
///       operation: 'createInvoice');
///   // ... المنطق ...
/// }
/// ```
class RbacGuard {
  const RbacGuard._();

  /// **تتحقق أن الدور يملك الصلاحية، وإلا تُرمي [AccessDeniedException].**
  ///
  /// تُستدعى في بداية كل دالة خدمة حساسة (كتابة أو قراءة). لا قيمة
  /// مرتجعة — إما تمرّ أو تُرمى. هذا قصد: الاستدعاء وحده وثيقة أن
  /// التحقق تمّ، ولا يمكن نسيانه بصمت.
  static void requirePermission(
    Role role,
    Permission permission, {
    int? actorId,
    String operation = 'unspecified',
  }) {
    if (!RolePermissions.has(role, permission)) {
      throw AccessDeniedException(
        role: role,
        permission: permission,
        operation: operation,
        actorId: actorId,
      );
    }
  }

  /// نسخة تأخذ [UserSession] كاملةً — مفضّلة في دوال الخدمات.
  static void require(
    UserSession session,
    Permission permission, {
    String operation = 'unspecified',
  }) {
    requirePermission(
      session.role,
      permission,
      actorId: session.userId,
      operation: operation,
    );
  }

  /// فحص لين يُرجع bool دون رمي — يُستخدم لإظهار/إخفاء عناصر الواجهة
  /// فقط (تحسين تجربة المستخدم). **لا يُستخدم أبداً كبديل للتحقق في
  /// الخدمة** — الخدمة تستدعي [requirePermission] دائماً.
  static bool can(Role role, Permission permission) =>
      RolePermissions.has(role, permission);

  /// فحص لين لجلسة كاملة.
  static bool sessionCan(UserSession session, Permission permission) =>
      can(session.role, permission);
}
