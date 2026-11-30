import 'access_denied_exception.dart';
import 'permission.dart';
import 'role.dart';
import 'role_permissions.dart';
import 'session_exceptions.dart';
import 'user_session.dart';

/// **البوابة المركزية للتحقق من الصلاحيات — ميثاق الحوكمة 2026.**
///
/// القاعدة العليا: **ممنوع إخفاء الأزرار كحماية**. التحقق يتم في طبقة
/// الخدمات عبر استدعاء [requirePermission] في **بداية كل دالة كتابة أو
/// قراءة حساسة**. الواجهة قد تخفي الأزرار لتجربة المستخدم، لكن الخدمة
/// تتحقق مركزياً ولا تثق بالواجهة أبداً.
///
/// **خطّا الدفاع في [require] بالترتيب**:
/// 1. انتهاء صلاحية الجلسة → [SessionExpiredException] (قبل أي فحص أدوار).
/// 2. ملكية الصلاحية → [AccessDeniedException].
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

  /// **خطاف تسجيل الرفض** — يُستدعى تلقائياً عند كل رفض صلاحية.
  ///
  /// طبقة الخدمات تربط هذا الخطاف بكتابة سطر `outcome=denied` في
  /// audit_log (انظر [AuditLog.recordDenied])، فتصبح **كل محاولة اختراق
  /// مسجَّلة بلا استثناء** دون أن يتذكر كل مطوّر catch block يدوياً.
  /// فارغ = لا تسجيل (وضع المكتبة الخالص).
  ///
  /// يُستدعى متزامناً وقبل رمي الاستثناء — لا يلغي الرمي أبداً.
  static void Function(AccessDeniedException denial)? deniedSink;

  /// تتحقق أن الدور يملك الصلاحية، وإلا تُرمي [AccessDeniedException].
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
      final denial = AccessDeniedException(
        role: role,
        permission: permission,
        operation: operation,
        actorId: actorId,
      );
      deniedSink?.call(denial);
      throw denial;
    }
  }

  /// نسخة تأخذ [UserSession] كاملةً — مفضّلة في دوال الخدمات.
  ///
  /// تُفحص دورة حياة الجلسة أولاً ([SessionExpiredException] لجلسة
  /// منتهية)، ثم الصلاحية. الجلسة القديمة بلا نافذة زمنية تمرّ بالفحص
  /// الأول — التوافق مع الكود السابق محفوظ.
  static void require(
    UserSession session,
    Permission permission, {
    String operation = 'unspecified',
  }) {
    session.assertActive(operation: operation);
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

  /// فحص لين لجلسة كاملة — يُرجع false لجلسة منتهية أيضاً.
  static bool sessionCan(UserSession session, Permission permission) =>
      !session.isExpired() && can(session.role, permission);
}
