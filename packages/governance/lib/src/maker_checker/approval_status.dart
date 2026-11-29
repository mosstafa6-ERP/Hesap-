/// حالة اعتماد المستند في سير عمل Maker-Checker.
///
/// المستندات الكبيرة (فوق حد يعيّنه المدير) تمرّ عبر دورة:
/// Draft → PendingApproval → Approved (أو Rejected).
/// **لا تُمسّ المخزون/القيود إلا بعد Approved**.
enum ApprovalStatus {
  /// مسودة أنشأها صانع (كاشير/أمين مخزن/محاسب) — لم تُقدَّم للاعتماد بعد.
  draft,

  /// قُدّمت للاعتماد وتنتظر قرار المدير — لا أثر على المخزون/القيود.
  pendingApproval,

  /// اعتمدها المدير — يمكن ترحيلها للمخزون/القيود الآن.
  approved,

  /// رفضها المدير — تبقى مسجَّلة لكن لا أثر مالي.
  rejected,
}

/// التسمية العربية للحالة.
String approvalStatusAr(ApprovalStatus s) {
  switch (s) {
    case ApprovalStatus.draft:
      return 'مسودة';
    case ApprovalStatus.pendingApproval:
      return 'بانتظار الاعتماد';
    case ApprovalStatus.approved:
      return 'معتمد';
    case ApprovalStatus.rejected:
      return 'مرفوض';
  }
}
