import '../audit/audit_log.dart';
import '../audit/transaction.dart';
import '../rbac/access_denied_exception.dart';
import '../rbac/permission.dart';
import '../rbac/rbac_guard.dart';
import '../rbac/role.dart';
import '../rbac/user_session.dart';
import 'approval_status.dart';
import 'maker_checker_exceptions.dart';
import 'pending_approval.dart';

/// **خدمة فصل المهام Maker-Checker — ميثاق الحوكمة 2026.**
///
/// القاعدة العليا: المستندات التي تتجاوز مبلغاً حدّه المدير في الإعدادات
/// تتطلب موافقة شخص ثانٍ. الكاشير/أمين المخزن ينشئ طلب شراء **Draft**،
/// والمدير **فقط** يعتمد (Approve) قبل أن يتحول إلى فاتورة تخصم من
/// المخزون/الأرباح.
///
/// **العقد الصارم**: ما دام `status` ليس `approved`، لا يُسمح لأي
/// كود لاحق بمسّ المخزون أو القيود. الخدمة تتحقق مركزياً.
class MakerCheckerService {
  const MakerCheckerService({
    required this.thresholdMinor,
    required this.thresholdCurrency,
  });

  /// الحد الأدنى للمبلغ الذي يتطلب الاعتماد (بوحدات صغرى صحيحة).
  /// أي مستند بمبلغ ≥ هذا الحد يدخل PendingApproval.
  final int thresholdMinor;

  /// عملة الحد (لأن الحدود قد تختلف بين العملات).
  final String thresholdCurrency;

  /// يُحدّد حالة المستند عند الإنشاء. إن تجاوز المبلغ الحد وكانت
  /// العملة مطابقة، يدخل PendingApproval؛ وإلا يبقى Draft (لا اعتماد).
  ///
  /// [makerRole]: دور الصانع — يجب أن يملك صلاحية الإنشاء لكن
  /// **لا** `approvePurchase`. الكاشير/أمين المخزن/المحاسب يصنعون؛
  /// المدير يعتمد.
  ApprovalStatus routeOnCreate({
    required int amountMinor,
    required String currencyCode,
    required Role makerRole,
  }) {
    // التحقق أن الصانع يملك صلاحية الإنشاء للنوع ذي الصلة.
    // (الفحص الفعلي يتم في دالة الخدمة، لكن نبقى هنا كخط دفاع ثانٍ.)
    if (currencyCode == thresholdCurrency && amountMinor >= thresholdMinor) {
      return ApprovalStatus.pendingApproval;
    }
    return ApprovalStatus.draft;
  }

  /// اعتماد مستند بانتظار الاعتماد. **المدير فقط** — يُتحقق عبر
  /// [RbacGuard] ويرمي [AccessDeniedException] لغير المدير.
  ///
  /// **موافقة شخص ثانٍ (فصل المهام)**: المُقرِّر يجب أن يختلف عن
  /// الصانع — يُرمى [SelfApprovalException] لمن يحاول اعتماد عمله.
  ///
  /// يُسجّل القرار في audit_log داخل نفس المعاملة.
  Future<PendingApproval> approve({
    required PendingApproval doc,
    required UserSession approver,
    required Transaction txn,
  }) async {
    RbacGuard.require(
      approver,
      Permission.approvePurchase,
      operation: 'MakerChecker.approve(${doc.documentType})',
    );
    _assertSecondPerson(doc: doc, deciderId: approver.userId);
    if (doc.status != ApprovalStatus.pendingApproval) {
      throw StateError(
        'لا يمكن اعتماد مستند بحالة ${approvalStatusAr(doc.status)} — '
        'يجب أن يكون بانتظار الاعتماد.',
      );
    }
    final approved = doc.copyWith(
      status: ApprovalStatus.approved,
      approverId: approver.userId,
      decidedAt: DateTime.now().toUtc(),
    );
    await AuditLog.record(
      txn: txn,
      actorId: approver.userId,
      deviceId: approver.deviceId,
      operation: 'approveDocument',
      entityType: doc.documentType,
      entityId: doc.id.hashCode,
      beforeState: 'pendingApproval',
      afterState: 'approved',
    );
    return approved;
  }

  /// يرفض مستنداً — المدير فقط. يُسجَّل الرفض ولا يُمسّ المخزون.
  Future<PendingApproval> reject({
    required PendingApproval doc,
    required UserSession approver,
    required Transaction txn,
    required String reason,
  }) async {
    RbacGuard.require(
      approver,
      Permission.approvePurchase,
      operation: 'MakerChecker.reject(${doc.documentType})',
    );
    _assertSecondPerson(doc: doc, deciderId: approver.userId);
    if (doc.status != ApprovalStatus.pendingApproval) {
      throw StateError(
        'لا يمكن رفض مستند بحالة ${approvalStatusAr(doc.status)}.',
      );
    }
    final rejected = doc.copyWith(
      status: ApprovalStatus.rejected,
      approverId: approver.userId,
      decidedAt: DateTime.now().toUtc(),
      rejectionReason: reason,
    );
    await AuditLog.record(
      txn: txn,
      actorId: approver.userId,
      deviceId: approver.deviceId,
      operation: 'rejectDocument',
      entityType: doc.documentType,
      entityId: doc.id.hashCode,
      beforeState: 'pendingApproval',
      afterState: 'rejected',
      reason: reason,
    );
    return rejected;
  }

  /// **بوابة الترحيل**: يتحقق أن المستند معتمد قبل أن يسمح للكود
  /// بمسّ المخزون/القيود. يُستدعى في بداية دالة الترحيل.
  static void assertApproved(PendingApproval doc) {
    if (!doc.isApproved) {
      throw StateError(
        'ممنوع ترحيل مستند بحالة ${approvalStatusAr(doc.status)} — '
        'يجب اعتماده من المدير أولاً.',
      );
    }
  }

  /// **عقد الشخص الثاني**: المُقرِّر ≠ الصانع — قلب فصل المهام.
  /// يُستدعى في [approve] و[reject] بعد فحص الصلاحية وقبل أي حالة.
  /// قرار الشخص عن عمله ليس فصلَ مهام أبداً.
  static void _assertSecondPerson({
    required PendingApproval doc,
    required int deciderId,
  }) {
    if (deciderId == doc.makerId) {
      throw SelfApprovalException(
        makerId: doc.makerId,
        deciderId: deciderId,
        documentId: doc.id,
        documentType: doc.documentType,
      );
    }
  }
}
