// ===================================================================
// اختبار هجومي (Red Team) #4 — سداد أكبر من الفاتورة + سداد فاتورة ملغاة
// الهجوم (أ): سداد بمبلغ يتجاوز إجمالي الفاتورة (لاسترجاع أموال زائدة).
// الهجوم (ب): محاولة سداد فاتورة حُذفت منطقياً (ملغاة).
// التوقع: (أ) BudgetExceededException، (ب) StateError من SoftDeleteGuard.
// النتيجة: ✅ مرفوض
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  test('هجوم (أ): سداد أكبر من الفاتورة → مرفوض', () {
    const invoiceTotalMinor = 100000; // 1000.00
    const attemptedPaymentMinor = 150000; // 1500.00 — تجاوز

    expect(
      () => IntAudit.requireWithin(
        attemptedPaymentMinor,
        invoiceTotalMinor,
        field: 'paymentAmount',
      ),
      throwsA(isA<BudgetExceededException>()),
      reason: 'السداد لا يتجاوز إجمالي الفاتورة.',
    );
  });

  test('تحقق إيجابي: سداد مساوٍ للفاتورة مقبول', () {
    expect(
      IntAudit.requireWithin(100000, 100000, field: 'payment'),
      100000,
    );
  });

  group('هجوم (ب): سداد فاتورة محذوفة منطقياً', () {
    // نموذج فاتورة بسيط يُطبّق SoftDeletable.
    const activeInvoice = _Invoice(
      id: 201,
      totalMinor: 50000,
      deleted: false,
      deleteReason: null,
    );
    const deletedInvoice = _Invoice(
      id: 202,
      totalMinor: 50000,
      deleted: true,
      deleteReason: 'إلغاء العميل',
    );

    test('فاتورة نشطة — السداد مسموح', () {
      expect(
        () => SoftDeleteGuard.requireActive<_Invoice>(
          activeInvoice,
          operation: 'createPayment',
        ),
        returnsNormally,
      );
    });

    test('هجوم: سداد فاتورة محذوفة → مرفوض', () {
      expect(
        () => SoftDeleteGuard.requireActive<_Invoice>(
          deletedInvoice,
          operation: 'createPayment',
        ),
        throwsA(isA<StateError>()),
        reason: 'لا سداد على فاتورة ملغاة (محذوفة منطقياً).',
      );
    });
  });
}

/// نموذج فاتورة تجريبي يُطبّق SoftDeletable.
class _Invoice implements SoftDeletable {
  const _Invoice({
    required this.id,
    required this.totalMinor,
    required this.deleted,
    required this.deleteReason,
  });

  final int id;
  final int totalMinor;

  @override
  final bool deleted;

  @override
  final String? deleteReason;

  @override
  _Invoice markDeleted(String reason) => _Invoice(
        id: id,
        totalMinor: totalMinor,
        deleted: true,
        deleteReason: reason,
      );
}
