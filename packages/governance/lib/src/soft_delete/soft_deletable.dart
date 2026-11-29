/// **واجهة الحذف المنطقي — ميثاق الحوكمة 2026.**
///
/// القاعدة العليا: **ممنوع الحذف الفيزيائي نهائياً**. كل حذف يكون
/// منطقياً: `deleted = true` + سبب يُسجَّل في `audit_log`.
///
/// أي كيان قابل للحذف (صنف، فاتورة، عميل…) يُطبّق هذه الواجهة، فيُجبَر
/// الكود على توفير `deleteReason` ولا يوجد مسار لحذف فيزيائي.
abstract class SoftDeletable {
  /// هل حُذف منطقياً؟
  bool get deleted;

  /// سبب الحذف — إلزامي عند `deleted == true`.
  String? get deleteReason;

  /// يُرجع نسخة محذوفة منطقياً بالسبب المحدد. لا يُعدّل الكائن الحالي.
  SoftDeletable markDeleted(String reason);
}

/// مزيج (mixin) للحذف المنطقي على الأصناف القابلة للنسخ.
///
/// يُستخدم مع الكيانات الثابتة (immutable) التي تُنشئ نسخة معدّلة بدل
/// تعديل الحقل. مثال:
/// ```dart
/// class Product with SoftDeleteMixin {
///   final int id;
///   final bool deleted;
///   ...
///   @override
///   Product markDeleted(String reason) => Product(id: id, deleted: true, ...);
/// }
/// ```
mixin SoftDeleteMixin implements SoftDeletable {
  @override
  bool get deleted => false;

  @override
  String? get deleteReason => null;
}

/// مساعد للتحقق من أن كياناً لم يُحذف قبل استخدامه في عملية مالية.
/// يُرمى [StateError] لو حُذف — لا يُسمح بسداد فاتورة محذوفة مثلاً.
class SoftDeleteGuard {
  const SoftDeleteGuard._();

  /// يفحص أن الكيان نشط (غير محذوف) — يُستدعى قبل أي عملية عليه.
  static T requireActive<T extends SoftDeletable>(
    T entity, {
    String operation = 'operation',
  }) {
    if (entity.deleted) {
      throw StateError(
        'ممنوع $operation على كيان محذوف منطقياً '
        '(السبب: ${entity.deleteReason ?? "غير محدد"}).',
      );
    }
    return entity;
  }
}
