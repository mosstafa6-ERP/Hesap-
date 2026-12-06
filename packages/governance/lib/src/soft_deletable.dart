/// الحذف المنطقي الإجباري — القاعدة 2 من الميثاق: لا حذف نهائي لأي مستند.
///
/// أي كيان تجاري يحمل [SoftDeleteState] ويُعطَّل بحفظ حالة الحذف (المنفذ،
/// السبب، الوقت) ويبقى في القوائم. القراءة تطبق الحذف المنطقي كما تكتبه
/// (إصلاح م1 الموثق في بطاقة T8: getInvoice لا يعرض الفاتورة المحذوفة).
library;

/// حالة الحذف المنطقي — قيمة غير قابلة للتعديل تُحمل داخل النماذج الثابتة.
class SoftDeleteState {
  final DateTime? deletedAt;
  final String? deletedBy;
  final String? deletedReason;

  const SoftDeleteState() : deletedAt = null, deletedBy = null, deletedReason = null;

  const SoftDeleteState.deleted({
    required DateTime this.deletedAt,
    required String this.deletedBy,
    required String this.deletedReason,
  });

  bool get isDeleted => deletedAt != null;

  @override
  String toString() =>
      isDeleted ? 'محذوف منطقياً بواسطة $deletedBy: $deletedReason' : 'غير محذوف';
}

/// واجهة الكيانات القابلة للحذف المنطقي.
abstract class SoftDeletable {
  SoftDeleteState get deletion;
  bool get isDeleted => deletion.isDeleted;
}

/// يرمى عند محاولة قراءة أو كتابة على كيان محذوف منطقياً.
class DeletedEntityException implements Exception {
  final String entityType;
  final String entityId;
  final String reason;

  DeletedEntityException(this.entityType, this.entityId, this.reason);

  @override
  String toString() =>
      'DeletedEntityException: $entityType «$entityId» محذوف منطقياً — $reason';
}
