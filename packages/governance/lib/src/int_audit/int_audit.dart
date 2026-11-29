import 'audit_exceptions.dart';

/// **تدقيق الأعداد الصحيحة المالية — ميثاق الحوكمة 2026.**
///
/// القواعد العليا:
///  1. كل الأرقام عبر [IntAudit] بحدود 64-bit موقّعة — رفض فيض Overflow.
///  2. المال أعداد صحيحة بوحدات صغرى فقط (fils/halala/cent) — **ممنوع
///     double نهائياً**؛ `rateMicro = rate × 1,000,000`.
///  3. رفض المبالغ السالبة في فاتورة/سداد/كمية.
///  4. رفض سداد أكبر من الفاتورة (تجاوز الميزانية).
///
/// هذه الطبقة **لا تثق بالواجهة** — كل تحويل/تحقق يمرّ هنا.
class IntAudit {
  const IntAudit._();

  /// حدود 64-bit الموقّعة (Dart `int` على VM الـ64 هو 64-bit موقّع).
  static const int maxInt64 = 0x7FFFFFFFFFFFFFFF; // 9223372036854775807
  static const int minInt64 = -0x8000000000000000; // -9223372036854775808

  /// جمع آمن — يرمي [OverflowException] عند الفيض.
  static int add(int a, int b, {String op = 'add'}) {
    if (b > 0 && a > maxInt64 - b) {
      throw OverflowException(op, '$a + $b > maxInt64');
    }
    if (b < 0 && a < minInt64 - b) {
      throw OverflowException(op, '$a + $b < minInt64');
    }
    return a + b;
  }

  /// طرح آمن.
  static int subtract(int a, int b, {String op = 'subtract'}) {
    if (b < 0 && a > maxInt64 + b) {
      throw OverflowException(op, '$a - $b > maxInt64');
    }
    if (b > 0 && a < minInt64 + b) {
      throw OverflowException(op, '$a - $b < minInt64');
    }
    return a - b;
  }

  /// ضرب آمن — فحص الفيض قبل الضرب.
  static int multiply(int a, int b, {String op = 'multiply'}) {
    if (a == 0 || b == 0) return 0;
    final result = a * b;
    // فحص عكسي: إن أعاد القسمة قيمة مختلفة فقد فيض.
    if (result ~/ a != b) {
      throw OverflowException(op, '$a × $b تجاوز 64-bit');
    }
    return result;
  }

  /// يرفض المبلغ السالب — للفواتير/السدادات/الكميات.
  static int requireNonNegative(int value, {String field = 'amount'}) {
    if (value < 0) throw NegativeAmountException(field, value);
    return value;
  }

  /// يرفض الصفر أو السالب — للمعرّفات والكميات الإلزامية.
  static int requirePositive(int value, {String field = 'value'}) {
    if (value <= 0) throw NegativeAmountException(field, value);
    return value;
  }

  /// يرفض المبلغ الذي يتجاوز سقفاً (سداد > فاتورة، خصم > رصيد).
  static int requireWithin(
    int value,
    int budget, {
    String field = 'amount',
  }) {
    if (value > budget) {
      throw BudgetExceededException(field, value, budget);
    }
    return value;
  }

  /// **يرفض أي قيمة double** في حقل مالي — يجب استخدام int بوحدات صغرى.
  /// يُستدعى عند الحدود بين الكود القديم/الجديد لفرض القاعدة.
  static int requireIntMoney(num value, {String field = 'money'}) {
    if (value is double) {
      // double ممنوع نهائياً حتى لو كان .0 — يُجبر المطور على int.
      throw DoubleMoneyForbiddenException(field);
    }
    final i = value.toInt();
    requireNonNegative(i, field: field);
    return i;
  }

  /// يحوّل معدل عشري إلى rateMicro صحيح: rateMicro = rate × 1,000,000.
  /// يُستخدم لمعدلات الصرف اليدوية (لا double في التخزين).
  static int rateToMicro(num rate) {
    if (rate is double) {
      // معدل الصرف قد يكون عشرياً في الإدخال، لكن يُخزَّن صحيحاً.
      final micro = (rate * 1000000).round();
      if (micro < 0) throw NegativeAmountException('rateMicro', micro);
      return micro;
    }
    // rate هو int هنا (لأن num = int|double وأخذنا double).
    final r = rate as int;
    return multiply(r, 1000000, op: 'rateToMicro');
  }

  /// يطبّق معدل صرف على مبلغ بوحدات صغرى: result = amount × rateMicro ÷ 1e6.
  /// يُرجع int صحيحاً، يفحص الفيض.
  static int applyRate(int amountMinor, int rateMicro) {
    requireNonNegative(amountMinor, field: 'amountMinor');
    requireNonNegative(rateMicro, field: 'rateMicro');
    // الترتيب: اضرب أولاً (قد يفيض) ثم اقسم.
    final product = multiply(amountMinor, rateMicro, op: 'applyRate.multiply');
    return product ~/ 1000000;
  }
}
