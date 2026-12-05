/// سجل تدقيق واحد — غير قابل للتعديل ولا للحذف الفيزيائي.
///
/// يُكتب داخل نفس الـ Transaction الذي عدّل البيانات. كل حقل قابل
/// للقراءة لكن **لا حقل قابل للكتابة بعد الإنشاء** — هذا قصد لمنع
/// التلاعب بأثر العملية.
class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.actorId,
    required this.deviceId,
    required this.timestamp,
    required this.operation,
    required this.entityType,
    required this.entityId,
    this.beforeState,
    this.afterState,
    this.outcome = AuditOutcome.success,
    this.reason,
  });

  /// معرّف السجل (مفتاح أساسي، Auto-increment).
  final int id;

  /// من نفّذ العملية (UserSession.userId).
  final int actorId;

  /// بصمة الجهاز — لربط العملية بالجهاز فعلياً لا بالادعاء.
  final String deviceId;

  /// وقت العملية بتوقيت UTC (يُخزَّن كـ ISO-8601 نصاً في SQL).
  final DateTime timestamp;

  /// اسم العملية (مثل createInvoice, settlePayment, deleteProduct).
  final String operation;

  /// نوع الكيان المتأثر (invoice, payment, product, setting...).
  final String entityType;

  /// معرّف الكيان المتأثر.
  final int entityId;

  /// الحالة قبل التعديل (JSON نصاً أو null للإنشاء).
  final String? beforeState;

  /// الحالة بعد التعديل (JSON نصاً أو null للحذف المنطقي).
  final String? afterState;

  /// نتيجة العملية: نجاح أم رفض (محاولة اختراق مرفوضة تُسجَّل برفض).
  final AuditOutcome outcome;

  /// سبب الحذف المنطقي أو الرفض (اختياري).
  final String? reason;

  @override
  String toString() =>
      'AuditEntry(#$id $operation → $entityType#$entityId by #$actorId '
      '@ $timestamp [$outcome])';
}

/// نتيجة العملية المسجَّلة — التدقيق يسجّل النجاح **و** الرفض.
enum AuditOutcome {
  /// العملية نجحت وعدّلت البيانات.
  success,

  /// العملية رُفضت (اختراق صلاحية، فترة مقفلة، مبلغ سالب…) — تُسجَّل
  /// كأثر أمني للمراجعة.
  denied,

  /// العملية فشلت لخطأ تقني.
  error,
}
