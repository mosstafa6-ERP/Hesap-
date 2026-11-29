/// استثناءات تدقيق الأعداد الصحيحة — ميثاق الحوكمة 2026.
library;

/// فيض حساب 64-bit عند جمع/طرح/ضرب أعداد صحيحة مالية.
class OverflowException implements Exception {
  const OverflowException(this.operation, this.detail);
  final String operation;
  final String detail;
  @override
  String toString() =>
      'Overflow: $operation تجاوز حد 64-bit الموقّع. $detail';
}

/// مبلغ سالب في سياق يرفض السلب (فاتورة، سداد، كمية…).
class NegativeAmountException implements Exception {
  const NegativeAmountException(this.field, this.value);
  final String field;
  final int value;
  @override
  String toString() =>
      'NegativeAmount: الحقل «$field» = $value — المبالغ سالبة مرفوضة.';
}

/// مبلغ يتجاوز سقفاً (سداد أكبر من الفاتورة، خصم أكبر من الرصيد…).
class BudgetExceededException implements Exception {
  const BudgetExceededException(this.field, this.value, this.budget);
  final String field;
  final int value;
  final int budget;
  @override
  String toString() =>
      'BudgetExceeded: الحقل «$field» = $value يتجاوز السقف $budget.';
}

/// نوع مالي غير صحيح — استُخدم double حيث لا يُسمح إلا أعداد صحيحة
/// بوحدات صغرى. خطأ برمجي قاطع يُرفض معه الكود.
class DoubleMoneyForbiddenException implements Exception {
  const DoubleMoneyForbiddenException(this.field);
  final String field;
  @override
  String toString() =>
      'DoubleMoneyForbidden: الحقل «$field» من نوع double — المال '
      'بوحدات صغرى صحيحة فقط (rateMicro = rate × 1,000,000). ممنوع double.';
}
