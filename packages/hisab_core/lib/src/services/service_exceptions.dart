/// استثناءات طبقة الخدمات — كلها تُرفض قبل أي كتابة، وتُسجّل محاولتها
/// في audit_log عند الحاجة.
library;

/// صنف غير موجود.
class ProductNotFoundException implements Exception {
  const ProductNotFoundException(this.productId);
  final int productId;
  @override
  String toString() => 'ProductNotFound: الصنف #$productId غير موجود.';
}

/// مخزون غير كافٍ لكمية البيع.
class InsufficientStockException implements Exception {
  const InsufficientStockException(this.productId, this.requested, this.available);
  final int productId;
  final int requested;
  final int available;
  @override
  String toString() =>
      'InsufficientStock: الصنف #$productId مطلوب $requested والمتاح '
      '$available فقط.';
}

/// فاتورة غير موجودة.
class InvoiceNotFoundException implements Exception {
  const InvoiceNotFoundException(this.invoiceId);
  final int invoiceId;
  @override
  String toString() => 'InvoiceNotFound: الفاتورة #$invoiceId غير موجودة.';
}

/// عملة السداد لا تطابق عملة الفاتورة.
class CurrencyMismatchException implements Exception {
  const CurrencyMismatchException(this.paymentCurrency, this.invoiceCurrency);
  final String paymentCurrency;
  final String invoiceCurrency;
  @override
  String toString() =>
      'CurrencyMismatch: السداد بـ $paymentCurrency بينما الفاتورة '
      'بـ $invoiceCurrency.';
}
