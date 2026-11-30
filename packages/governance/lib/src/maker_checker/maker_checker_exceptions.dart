/// استثناءات فصل المهام Maker-Checker — ميثاق الحوكمة 2026.
///
/// القاعدة: المستند فوق الحد يتطلب موافقة **شخص ثانٍ** — أي أن المُقرِّر
/// (معتمِداً كان أو رافضاً) يجب أن يكون مختلفاً عن الصانع [makerId].
/// قرار الشخص عن عمله ليس فصلَ مهام أبداً.
/// تُرمى حين يحاول صانع المستند اعتمادَه أو رفضه بنفسه — انتهاك مباشر
/// لفصل المهام (موافقة شخص ثانٍ).
class SelfApprovalException implements Exception {
  const SelfApprovalException({
    required this.makerId,
    required this.deciderId,
    required this.documentId,
    required this.documentType,
  });

  /// معرّف صانع المستند.
  final int makerId;

  /// معرّف من حاول القرار (هو نفسه الصانع).
  final int deciderId;

  /// معرّف المستند محل القرار.
  final String documentId;

  /// نوع المستند.
  final String documentType;

  @override
  String toString() =>
      'SelfApproval: المستند «$documentType» ($documentId) — الصانع '
      '#$makerId حاول اتخاذ القرار بنفسه. فصل المهام يتطلب موافقة '
      'شخص ثانٍ (مُقرِّر ≠ صانع).';
}
