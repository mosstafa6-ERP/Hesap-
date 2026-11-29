import 'period_status.dart';

/// فترة مالية مقفلة أو مفتوحة — تُخزَّن في جدول `fiscal_periods`.
class FiscalPeriod {
  const FiscalPeriod({
    required this.id,
    required this.name,
    required this.startDate,
    required this.endDate,
    required this.status,
  });

  final int id;
  final String name;
  final DateTime startDate;
  final DateTime endDate;
  final PeriodStatus status;

  /// هل التاريخ يقع داخل هذه الفترة (شامل البداية، حصري النهاية)?
  bool covers(DateTime date) {
    final d = date.toUtc();
    return !d.isBefore(startDate.toUtc()) && d.isBefore(endDate.toUtc());
  }

  /// هل الفترة مغلقة (closed أو locked)?
  bool get isClosed =>
      status == PeriodStatus.closed || status == PeriodStatus.locked;

  @override
  String toString() =>
      'FiscalPeriod($name $startDate→$endDate [$status])';
}
