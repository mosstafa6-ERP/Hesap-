/// طبقة الحوكمة والأمان والامتثال التجاري لحساب+ — v3.2.0
///
/// تصدّر هذه المكتبة الواجهات العامة لطبقة الحوكمة:
///  - [RbacGuard]: التحقق المركزي من الصلاحيات في طبقة الخدمات (لا في الواجهة).
///  - [AuditLog]: سجل تدقيق غير قابل للتعديل يُكتب داخل نفس الـ Transaction.
///  - [MakerCheckerService]: فصل المهام للمستندات الكبيرة (Pending Approval).
///  - [PeriodLockingService]: قفل الفترات المالية ورفض القيود في فترات مقفلة.
///  - [IntAudit]: عمليات أعداد صحيحة آمنة (رفض فيض 64-bit، ممنوع double نهائياً).
///  - [SoftDeletable]: واجهة الحذف المنطقي (ممنوع الحذف الفيزيائي نهائياً).
library;

export 'src/rbac/role.dart';
export 'src/rbac/permission.dart';
export 'src/rbac/role_permissions.dart';
export 'src/rbac/user_session.dart';
export 'src/rbac/rbac_guard.dart';
export 'src/rbac/access_denied_exception.dart';

export 'src/audit/audit_entry.dart';
export 'src/audit/audit_log.dart';
export 'src/audit/audit_log_schema.dart';
export 'src/audit/transaction.dart';

export 'src/maker_checker/approval_status.dart';
export 'src/maker_checker/pending_approval.dart';
export 'src/maker_checker/maker_checker_service.dart';

export 'src/period_locking/fiscal_period.dart';
export 'src/period_locking/period_status.dart';
export 'src/period_locking/closed_period_exception.dart';
export 'src/period_locking/period_locking_service.dart';

export 'src/int_audit/int_audit.dart';
export 'src/int_audit/audit_exceptions.dart';

export 'src/soft_delete/soft_deletable.dart';
