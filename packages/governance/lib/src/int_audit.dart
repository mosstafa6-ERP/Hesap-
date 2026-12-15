/// قواعد المال في «حساب+»: أعداد صحيحة بالوحدة الصغرى حصراً (هللة/cent).
///
/// القاعدة 1 من الميثاق: ممنوع استخدام النوع العشري في أي مسار مالي أو فوترة.
/// كل بناء لمبلغ مالي يمر عبر [IntAudit.requireIntMoney] أو أشقائها، وأي تمرير
/// لقيمة عشرية يرمي [DoubleMoneyForbiddenException] فوراً قبل أي كتابة.
library;

/// يرمى عند محاولة تمرير قيمة عشرية في مسار مالي (بوابة القاعدة 1).
class DoubleMoneyForbiddenException implements Exception {
  final String parameterName;
  final Object value;

  DoubleMoneyForbiddenException(this.parameterName, this.value);

  @override
  String toString() =>
      'DoubleMoneyForbiddenException: الحقل «$parameterName» استقبل قيمة عشرية '
      '(${value.runtimeType}) — المال بالوحدة الصغرى int حصراً (القاعدة 1)';
}

class IntAudit {
  IntAudit._();

  /// يفرض أن القيمة عدد صحيح غير سالب بالوحدة الصغرى.
  ///
  /// أي قيمة عشرية ترمي [DoubleMoneyForbiddenException]، وأي سالب يرفض.
  ///
  /// منصة-وِعي: فحص `is int` يتقدم على `is double` عن قصد. على الآلة
  /// الأصلية (VM/AOT) الـ double لا يحقق `is int` أبداً فيرفض حصراً
  /// (القاعدة 1)، وعلى الويب (dart2js) كل رقم JSNumber يحقق `is double`
  /// حتى المتكامل منه — فالرقم المتكامل على الويب int دلالياً ويُقبل،
  /// وذي الكسر لا يحقق `is int` فيرفض كقيمة عشرية حقيقية.
  static int requireIntMoney(Object? value, {String name = 'amount'}) {
    if (value is int) {
      if (value.isNegative) {
        throw ArgumentError.value(value, name, 'المبلغ لا يقبل أن يكون سالباً');
      }
      return value;
    }
    if (value is double) {
      throw DoubleMoneyForbiddenException(name, value);
    }
    throw ArgumentError.value(value, name, 'المال يجب أن يكون int بالوحدة الصغرى');
  }

  /// مبلغ موجب حصراً (قبض، سداد، عهدة، أسعار...).
  static int requirePositive(Object? value, {String name = 'amount'}) {
    final v = requireIntMoney(value, name: name);
    if (v <= 0) {
      throw ArgumentError.value(value, name, 'المبلغ يجب أن يكون أكبر من صفر');
    }
    return v;
  }

  /// قيمة صحيحة موقّعة (فروق داخلية مشتقة، أرصدة، انحرافات) — ترفض العشري فقط.
  ///
  /// نفس ترتيب الفحص المنصة-وِعي في [requireIntMoney]: `is int` أولاً.
  static int requireSignedInt(Object? value, {String name = 'value'}) {
    if (value is int) {
      return value;
    }
    if (value is double) {
      throw DoubleMoneyForbiddenException(name, value);
    }
    throw ArgumentError.value(value, name, 'القيمة يجب أن تكون int');
  }

  /// قسمة صحيحة بتقريب نصف الوحدة أو أكثر لأعلى (القرار د2).
  ///
  /// مثال موثق: (333 + 334) ÷ 2 = 333.5 → 334.
  static int roundHalfUpDiv(int numerator, int denominator) {
    if (denominator <= 0) {
      throw ArgumentError('المقام يجب أن يكون موجباً');
    }
    if (numerator < 0) {
      throw ArgumentError('البسط سالب — هذه الدالة للمبالغ غير السالبة');
    }
    return (numerator * 2 + denominator) ~/ (denominator * 2);
  }

  /// تحويل نسبة مئوية صحيحة (مثل 15) إلى ميكرو (150000). ميكرو المئة = 1000000.
  static int rateToMicro(int percent) {
    if (percent < 0 || percent > 100) {
      throw ArgumentError('النسبة المئوية بين 0 و 100');
    }
    return percent * 10000;
  }

  /// تحويل نقاط أساس إلى ميكرو: 1500 نقطة أساس = 150000 ميكرو (15%).
  static int rateFromBasisPoints(int basisPoints) {
    if (basisPoints < 0 || basisPoints > 10000) {
      throw ArgumentError('نقاط الأساس بين 0 و 10000');
    }
    return basisPoints * 100;
  }

  /// تطبيق نسبة بالميكرو على مبلغ بالوحدة الصغرى بتقريب نصف وحدة أو أكثر لأعلى.
  ///
  /// مثال موثق في بطاقة T8: قيمة 100000 (1000.00) بنسبة 15% → ضريبة 15000.
  static int applyRate(int amountMinor, int rateMicro) {
    requireIntMoney(amountMinor, name: 'amountMinor');
    if (rateMicro < 0 || rateMicro > 1000000) {
      throw ArgumentError('النسبة بالميكرو بين 0 و 1000000');
    }
    return roundHalfUpDiv(amountMinor * rateMicro, 1000000);
  }
}
