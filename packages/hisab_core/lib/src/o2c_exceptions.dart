/// استثناءات مسار O2C (بطاقة T8) — رسائلها عربية موثقة لكل حالة رفض.
///
/// مندمجة من فرع c08-sales-customers-loyalty (2026-12-06) مع تكييفها على
/// اصطلاح main الأحدث (Last-Write-Wins): حساب الذمة `accounts-receivable-*`.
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
      'مرفوض قبل الصلاحيات ولا تجاوز إطلاقاً';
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
