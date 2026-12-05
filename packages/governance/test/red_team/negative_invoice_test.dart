// ===================================================================
// اختبار هجومي (Red Team) #1 — فاتورة بمبلغ سالب
// الهجوم: مهاجم يحاول إنشاء فاتورة بمبلغ سالب (لعكس تدفق المال أو
//         استغلال خطأ في التحقق).
// التوقع: تُرفض العملية بقاطع عبر IntAudit.requireNonNegative.
// النتيجة: ✅ مرفوض
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  test('هجوم: فاتورة بمبلغ سالب → مرفوضة', () {
    // المهاجم يحاول تمرير مبلغ سالب كإجمالي فاتورة.
    const invoiceAmountMinor = -5000; // سالب

    expect(
      () => IntAudit.requireNonNegative(invoiceAmountMinor,
          field: 'invoiceTotal'),
      throwsA(isA<NegativeAmountException>()),
      reason: 'الفاتورة ذات المبلغ السالب يجب أن تُرفض قبل أي كتابة.',
    );
  });

  test('هجوم: كمية صنف سالبة في فاتورة → مرفوضة', () {
    const qty = -3;
    expect(
      () => IntAudit.requireNonNegative(qty, field: 'quantity'),
      throwsA(isA<NegativeAmountException>()),
    );
  });

  test('هجوم: سداد بمبلغ سالب → مرفوض', () {
    const paymentMinor = -100;
    expect(
      () => IntAudit.requireNonNegative(paymentMinor, field: 'paymentAmount'),
      throwsA(isA<NegativeAmountException>()),
    );
  });
}
