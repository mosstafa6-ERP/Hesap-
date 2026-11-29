import 'fiscal_period.dart';

/// تُرمى حين يحاول كود إنشاء/تعديل قيد أو فاتورة بتاريخ داخل فترة
/// مقفلة، دون أن يكون قيد تسوية خاصاً بالمدير.
class ClosedPeriodException implements Exception {
  const ClosedPeriodException({
    required this.period,
    required this.operation,
    required this.date,
    this.actorId,
  });

  final FiscalPeriod period;
  final String operation;
  final DateTime date;
  final int? actorId;

  @override
  String toString() =>
      'ClosedPeriod: العملية «$operation» بتاريخ $date تقع داخل فترة '
      'مقفلة «${period.name}» (${period.status}) — ممنوعة إلا قيد تسوية '
      'بصلاحية المدير.'
      '${actorId == null ? '' : ' (المستخدم #$actorId)'}';
}
