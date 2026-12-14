/// بوابة سيادة البيانات قبل أي تصدير — لا تصدير بيانات خارج النظام
/// دون موافقة موثقة وسبب مسجل.
library;

class ExportBlockedException implements Exception {
  final String destination;
  final String cause;

  ExportBlockedException(this.destination, this.cause);

  @override
  String toString() =>
      'ExportBlockedException: التصدير إلى «$destination» مرفوض — $cause';
}

class DataSovereigntyGate {
  DataSovereigntyGate._();

  /// يفرض شروط التصدير: موافقة صريحة + سبب غير فارغ.
  static void assertExportAllowed({
    required bool approved,
    required String reason,
    required String destination,
  }) {
    if (!approved) {
      throw ExportBlockedException(destination, 'لا موافقة موثقة على التصدير');
    }
    if (reason.trim().isEmpty) {
      throw ExportBlockedException(destination, 'سبب التصدير فارغ');
    }
  }
}
