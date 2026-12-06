/// Maker-Checker: المُقرِّر لا يساوي الصانع.
library;

class SelfApprovalException implements Exception {
  final String makerId;
  final String approverId;
  final String context;

  SelfApprovalException(this.makerId, this.approverId, this.context);

  @override
  String toString() =>
      'SelfApprovalException: الاعتماد الذاتي مرفوض في «$context» — '
      'الصانع $makerId والمُقرِّر $approverId واحد';
}

class MakerChecker {
  MakerChecker._();

  /// يفرض أن المعتمِر مختلف عن الصانع — يرمي [SelfApprovalException] عند المساواة.
  static void requireApproverDifferentFromMaker({
    required String makerId,
    required String approverId,
    String context = 'اعتماد',
  }) {
    if (makerId == approverId) {
      throw SelfApprovalException(makerId, approverId, context);
    }
  }
}
