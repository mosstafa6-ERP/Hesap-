/// استثناءات سيادة البيانات — ميثاق الحوكمة 2026.
library;

/// محاولة تصدير/مزامنة بيانات حساسة دون موافقة صريحة — مرفوضة.
///
/// الميثاق: «لا إرسال بيانات حساسة دون موافقة». [CloudSyncGuard] يفحص
/// كل سجل قبل التصدير ويرفض إن كان يحوي حقلاً حساساً (أو مقيداً) ولم
/// يوافق المستخدم صراحةً على مزامنة فئته.
class MissingConsentException implements Exception {
  const MissingConsentException({
    required this.dataClass,
    required this.recordType,
    required this.fieldName,
  });
  final String dataClass;
  final String recordType;
  final String fieldName;
  @override
  String toString() =>
      'MissingConsent: تصدير سجل «$recordType» يتضمن حقلاً «$fieldName» '
      'من فئة «$dataClass» — لا موافقة صريحة على مزامنة هذه الفئة.';
}

/// محاولة تصدير بيانات مقيدة (restricted) — مرفوضة قاطعاً مهما كانت
/// الموافقة. البيانات المقيدة لا تغادر الجهاز أبداً.
class RestrictedDataExportBlockedException implements Exception {
  const RestrictedDataExportBlockedException({
    required this.recordType,
    required this.fieldName,
  });
  final String recordType;
  final String fieldName;
  @override
  String toString() =>
      'RestrictedDataBlocked: سجل «$recordType» يتضمن حقلاً «$fieldName» '
      'من فئة restricted — ممنوع تصديرها مهما كانت الموافقة.';
}

/// قاعدة البيانات غير مشفّرة في وضع الراحة — مرفوض.
///
/// الميثاق: «SQLite مشفرة SQLCipher (مستمدة من PIN المستخدم أو Keystore)».
/// [CloudSyncGuard] يفحص مصدر مفتاح التشفير عند الإقلاع ويرفض إن كان
/// المفتاح ثابتاً في الكود أو فارغاً.
class UnencryptedAtRestException implements Exception {
  const UnencryptedAtRestException(this.reason);
  final String reason;
  @override
  String toString() =>
      'UnencryptedAtRest: قاعدة البيانات غير مشفّرة كما يُلزم الميثاق. '
      '$reason';
}

/// محاولة إبطال موافقة قديمة لا وجود لها — تحذير برمجي.
class ConsentNotGrantedException implements Exception {
  const ConsentNotGrantedException(this.dataClass);
  final String dataClass;
  @override
  String toString() =>
      'ConsentNotGranted: لا توجد موافقة مسبقة على فئة «$dataClass» '
      'لإبطائها.';
}
