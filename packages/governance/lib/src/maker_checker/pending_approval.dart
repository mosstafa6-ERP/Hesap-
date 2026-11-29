import 'approval_status.dart';

/// مستند في دورة الاعتماد (طلب شراء، مرتجع كبير، تسوية كبيرة…).
///
/// **عقد البيانات**: لا يُسمح بتغيير `amount` أو `makerId` بعد الإنشاء —
/// فهما وثيقة الطلب الأصلية. التغيير الوحيد المسموح هو انتقال `status`
/// من PendingApproval إلى Approved/Rejected بواسطة [MakerCheckerService].
class PendingApproval {
  const PendingApproval({
    required this.id,
    required this.documentType,
    required this.makerId,
    required this.amountMinor,
    required this.currencyCode,
    required this.status,
    required this.createdAt,
    this.approverId,
    this.decidedAt,
    this.payloadJson,
    this.rejectionReason,
  });

  /// معرّف المستند (UUID أو تسلسل).
  final String id;

  /// نوع المستند: 'purchase', 'purchase_return', 'settlement'…
  final String documentType;

  /// من أنشأ الطلب (الصانع).
  final int makerId;

  /// المبلغ بوحدات صغرى صحيحة (لا double) — للتحقق من تجاوز الحد.
  final int amountMinor;

  /// رمز العملة (SAR, USD…) — لأن الحد قد يختلف بين العملات.
  final String currencyCode;

  /// الحالة الحالية.
  final ApprovalStatus status;

  /// وقت الإنشاء (UTC).
  final DateTime createdAt;

  /// من اعتمد/رفض (المقرر) — null حتى يُقرّر.
  final int? approverId;

  /// وقت القرار — null حتى يُقرّر.
  final DateTime? decidedAt;

  /// حمولة المستند كـ JSON (تفاصيل الأصناف…) — يُجمَّد عند الإنشاء.
  final String? payloadJson;

  /// سبب الرفض إن وُجد.
  final String? rejectionReason;

  /// هل أُعتمد ويمكن ترحيله للمخزون/القيود؟
  bool get isApproved => status == ApprovalStatus.approved;

  /// هل ما زال بانتظار قرار المدير؟
  bool get isPending => status == ApprovalStatus.pendingApproval;

  PendingApproval copyWith({
    ApprovalStatus? status,
    int? approverId,
    DateTime? decidedAt,
    String? rejectionReason,
  }) {
    return PendingApproval(
      id: id,
      documentType: documentType,
      makerId: makerId,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      status: status ?? this.status,
      createdAt: createdAt,
      approverId: approverId ?? this.approverId,
      decidedAt: decidedAt ?? this.decidedAt,
      payloadJson: payloadJson,
      rejectionReason: rejectionReason ?? this.rejectionReason,
    );
  }

  @override
  String toString() =>
      'PendingApproval($id $documentType amount=$amountMinor $currencyCode '
      'status=${approvalStatusAr(status)} maker=#$makerId)';
  }
}
