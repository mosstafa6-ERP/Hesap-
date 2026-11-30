/// طبقة الحوكمة والأمان والامتثال التجاري لحساب+ — v3.3.0
///
/// تصدّر هذه المكتبة الواجهات العامة لطبقة الحوكمة:
///  - [RbacGuard]: التحقق المركزي من الصلاحيات في طبقة الخدمات (لا في الواجهة).
///  - [AuditLog]: سجل تدقيق غير قابل للتعديل يُكتب داخل نفس الـ Transaction.
///  - [MakerCheckerService]: فصل المهام للمستندات الكبيرة (Pending Approval).
///  - [PeriodLockingService]: قفل الفترات المالية ورفض القيود في فترات مقفلة.
///  - [IntAudit]: عمليات أعداد صحيحة آمنة (رفض فيض 64-bit، ممنوع double نهائياً).
///  - [SoftDeletable]: واجهة الحذف المنطقي (ممنوع الحذف الفيزيائي نهائياً).
///  - [DependencyPolicyGuard]: سياسة الاعتماديات (قائمة موثوقة + تثبيت إصدارات).
///  - [SecretScanner]: فاحص الأسرار في الكود (ممنوع باتاً أي سرّ).
///  - [CloudSyncGuard]: سيادة البيانات (موافقة Opt-in + منع تصدير المقيد).
///  - [ConsentRegistry]: سجل الموافقات على مزامنة فئات البيانات.
library;

export 'src/rbac/role.dart';
export 'src/rbac/permission.dart';
export 'src/rbac/role_permissions.dart';
export 'src/rbac/user_session.dart';
export 'src/rbac/rbac_guard.dart';
export 'src/rbac/access_denied_exception.dart';
export 'src/rbac/session_exceptions.dart';

export 'src/audit/audit_entry.dart';
export 'src/audit/audit_log.dart';
export 'src/audit/audit_log_schema.dart';
export 'src/audit/transaction.dart';

export 'src/maker_checker/approval_status.dart';
export 'src/maker_checker/pending_approval.dart';
export 'src/maker_checker/maker_checker_service.dart';
export 'src/maker_checker/maker_checker_exceptions.dart';

export 'src/period_locking/fiscal_period.dart';
export 'src/period_locking/period_status.dart';
export 'src/period_locking/closed_period_exception.dart';
export 'src/period_locking/period_locking_service.dart';

export 'src/int_audit/int_audit.dart';
export 'src/int_audit/audit_exceptions.dart';

export 'src/soft_delete/soft_deletable.dart';

export 'src/dependency_policy/dependency_exceptions.dart';
export 'src/dependency_policy/trusted_packages.dart';
export 'src/dependency_policy/dependency_policy_guard.dart';
export 'src/dependency_policy/secret_scanner.dart';

export 'src/data_sovereignty/sovereignty_exceptions.dart';
export 'src/data_sovereignty/data_class.dart';
export 'src/data_sovereignty/record_schema.dart';
export 'src/data_sovereignty/consent_registry.dart';
export 'src/data_sovereignty/cloud_sync_guard.dart';
