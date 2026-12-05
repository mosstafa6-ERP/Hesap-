/// **حركة مخزون — سجل إلحاقي (Append-only) — قرار T5 موثق.**
///
/// قاعدة T5 العليا: حركات المخزون لا تُعدَّل ولا تُحذف أبداً — التصحيح
/// يحدث بحركة جديدة موثقة بمستند، لا بتعديل القديمة، انسجاماً مع سجل
/// التدقيق غير القابل للتعديل في الميثاق. الإلحاقية مفروضة **بالبناء**:
/// واجهة [AppTransaction] لا تعرّف أصلاً أي تحديث أو حذف لحركات
/// المخزون — فقط إلحاق وقراءة.
library;

/// نوع حركة المخزون.
enum InventoryMovementType {
  /// وارد بترحيل شراء معتمد (زيادة رصيد + تحديث التكلفة).
  purchaseIn,

  /// صادر ببيع عبر فاتورة (خصم رصيد، بتكلفة لحظة البيع).
  saleOut,

  /// زيادة جرد — الفعلي أكبر من الدفتري.
  stocktakeSurplus,

  /// نقص جرد — الفعلي أقل من الدفتري.
  stocktakeShortage,
}

/// سطر واحد في دفتر حركات المخزون — يوثّق «ماذا تغيّر، بمقدار كم،
/// بموجب أي مستند، وبأي تكلفة».
class InventoryMovement {
  const InventoryMovement({
    required this.seq,
    required this.atUtc,
    required this.productId,
    required this.qtyDelta,
    required this.unitCostMinor,
    required this.stockAfter,
    required this.movementType,
    required this.docType,
    required this.docId,
    required this.actorId,
  });

  /// تسلسل إلحاقي متزايد (يصدره مزوّد قاعدة البيانات داخل المعاملة).
  final int seq;

  /// لحظة الحركة (UTC).
  final DateTime atUtc;

  /// الصنف المتأثر.
  final int productId;

  /// التغيير بالكمية: موجب = وارد، سالب = صادر.
  final int qtyDelta;

  /// تكلفة الوحدة المطبقة على هذه الحركة (بعد تحديث المتوسط المرجح
  /// لحركة الشراء؛ تكلفة لحظة البيع لحركة الصادر).
  final int unitCostMinor;

  /// الرصيد الدفتري بعد الحركة — لأي فحص توافقي لاحق.
  final int stockAfter;

  /// نوع الحركة.
  final InventoryMovementType movementType;

  /// نوع المستند المرجعي: purchase | invoice | stocktake | manualAdjustment.
  final String docType;

  /// معرّف المستند المرجعي — كل حركة موثقة بمستند (قرار T5).
  final String docId;

  /// من نفّذ العملية (UserSession.userId).
  final int actorId;

  @override
  String toString() =>
      'Movement#$seq p#$productId Δ$qtyDelta @$unitCostMinor '
      'stockAfter=$stockAfter type=${movementType.name} '
      'doc=$docType:$docId';
}
