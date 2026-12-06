/// استثناءات مسار O2C (بطاقة T8) — رسائلها عربية موثقة لكل حالة رفض.
/// الرفض في طبقة الخدمة والنماذج حصراً — لا واجهة (القاعدة 9 / البند 9 Block D).
library;

/// تجاوز حد الائتمان — يُفرض قبل الصلاحيات ولا يُتجاوز بأي دور (المخرج 2).
class CreditLimitExceededException implements Exception {
  final String customerId;
  final int outstandingMinor;
  final int creditLimitMinor;
  final int requestedCreditMinor;

  CreditLimitExceededException(
      this.customerId, this.outstandingMinor, this.creditLimitMinor, this.requestedCreditMinor);

  @override
  String toString() =>
      'CreditLimitExceededException: العميل «$customerId» حدّه الائتماني $creditLimitMinor '
      'ورصيده المستحق $outstandingMinor والجزء الآجل المطلوب $requestedCreditMinor — '
      'مرفوض قبل الصلاحيات ولا تجاوز إطلاقاً في هذه البطاقة';
}

/// قبض زائد فوق المتبقي — النمط الموثق د18.
class OverpaymentException implements Exception {
  final String customerId;
  final int outstandingMinor;
  final int requestedMinor;

  OverpaymentException(this.customerId, this.outstandingMinor, this.requestedMinor);

  @override
  String toString() =>
      'OverpaymentException: قبض $requestedMinor على العميل «$customerId» متجاوز المتبقي '
      '$outstandingMinor — الزائد مرفوض والقبض الجزئي مسموح';
}

/// حذف منطقي لعميل عليه رصيد — منع ترك ذمة يتيمة (قرار وثيقة T8).
class CustomerHasOutstandingBalanceException implements Exception {
  final String customerId;
  final int outstandingMinor;

  CustomerHasOutstandingBalanceException(this.customerId, this.outstandingMinor);

  @override
  String toString() =>
      'CustomerHasOutstandingBalanceException: العميل «$customerId» عليه رصيد مستحق '
      '$outstandingMinor — الحذف المنطقي مرفوض حتى تصفير الذمة';
}

/// عميل غير موجود.
class CustomerNotFoundException implements Exception {
  final String customerId;
  CustomerNotFoundException(this.customerId);

  @override
  String toString() => 'CustomerNotFoundException: العميل «$customerId» غير موجود';
}

/// عملة مخالفة للعملة التعاقدية الواحدة للعميل (نمط المورد T7).
class ContractCurrencyMismatchException implements Exception {
  final String customerId;
  final String contractCurrency;
  final String documentCurrency;

  ContractCurrencyMismatchException(this.customerId, this.contractCurrency, this.documentCurrency);

  @override
  String toString() =>
      'ContractCurrencyMismatchException: العميل «$customerId» عملته التعاقدية '
      '$contractCurrency والمستند بعملة $documentCurrency — مخالفة مرفوضة';
}

/// فاتورة غير موجودة.
class InvoiceNotFoundException implements Exception {
  final String invoiceId;
  InvoiceNotFoundException(this.invoiceId);

  @override
  String toString() => 'InvoiceNotFoundException: الفاتورة «$invoiceId» غير موجودة';
}

/// مرتجع فوق المباع — تراكمياً لكل سطر (المخرج 5).
class ReturnQuantityExceededException implements Exception {
  final String invoiceId;
  final int lineIndex;
  final int soldQty;
  final int alreadyReturnedQty;
  final int requestedQty;

  ReturnQuantityExceededException(
      this.invoiceId, this.lineIndex, this.soldQty, this.alreadyReturnedQty, this.requestedQty);

  @override
  String toString() =>
      'ReturnQuantityExceededException: الفاتورة «$invoiceId» سطر $lineIndex مباع $soldQty '
      'والمُرجع سابقاً $alreadyReturnedQty والمطلوب $requestedQty — المرتجع لا يتجاوز المباع';
}

/// خصم سطري فوق قيمة السطر (هجوم red_team موثق).
class LineDiscountExceededException implements Exception {
  final int lineIndex;
  final int grossMinor;
  final int requestedDiscountMinor;

  LineDiscountExceededException(this.lineIndex, this.grossMinor, this.requestedDiscountMinor);

  @override
  String toString() =>
      'LineDiscountExceededException: السطر $lineIndex إجماليه $grossMinor وخصمه المطلوب '
      '$requestedDiscountMinor — الخصم فوق قيمة السطر مرفوض';
}

/// خصم فاتورة فوق الصافي قبل الخصم.
class InvoiceDiscountExceededException implements Exception {
  final int netBeforeDiscountMinor;
  final int requestedDiscountMinor;

  InvoiceDiscountExceededException(this.netBeforeDiscountMinor, this.requestedDiscountMinor);

  @override
  String toString() =>
      'InvoiceDiscountExceededException: صافي الفاتورة قبل الخصم $netBeforeDiscountMinor '
      'والخصم المطلوب $requestedDiscountMinor — مرفوض';
}

/// بيع آجل بلا عميل مسجل — البند 9 من البطاقة: لا مجهول (نمط POS).
class DeferredSaleWithoutCustomerException implements Exception {
  final int creditMinor;

  DeferredSaleWithoutCustomerException(this.creditMinor);

  @override
  String toString() =>
      'DeferredSaleWithoutCustomerException: جزء آجل بقيمة $creditMinor بلا عميل مسجل — '
      'الآجل يسجل على العميل عبر customerId حصراً (تكامل POS)';
}
