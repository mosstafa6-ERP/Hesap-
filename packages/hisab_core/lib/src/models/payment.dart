/// سداد على فاتورة — المبلغ صحيح بوحدات صغرى، ولا يتجاوز المتبقي.
class Payment {
  const Payment({
    required this.id,
    required this.invoiceId,
    required this.amountMinor,
    required this.currencyCode,
    required this.dateUtc,
    required this.actorId,
  });

  final int id;
  final int invoiceId;
  final int amountMinor;
  final String currencyCode;
  final DateTime dateUtc;

  /// من نفّذ السداد — يُسجّل في audit_log أيضاً.
  final int actorId;

  @override
  String toString() =>
      'Payment#$id invoice#$invoiceId amount=$amountMinor '
      '$currencyCode by #$actorId';
}
