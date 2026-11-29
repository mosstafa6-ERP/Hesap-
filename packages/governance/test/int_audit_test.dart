import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  group('IntAudit.add', () {
    test('جمع عادي', () {
      expect(IntAudit.add(100, 200), 300);
      expect(IntAudit.add(-50, 50), 0);
    });

    test('فيض موجب مرفوض', () {
      expect(
        () => IntAudit.add(IntAudit.maxInt64, 1),
        throwsA(isA<OverflowException>()),
      );
    });

    test('فيض سالب مرفوض', () {
      expect(
        () => IntAudit.add(IntAudit.minInt64, -1),
        throwsA(isA<OverflowException>()),
      );
    });
  });

  group('IntAudit.multiply', () {
    test('ضرب عادي', () {
      expect(IntAudit.multiply(3, 4), 12);
      expect(IntAudit.multiply(0, 999), 0);
    });

    test('ضرب يفيض 64-bit مرفوض', () {
      // 2^32 × 2^32 = 2^64 — يفيض
      const big = 1 << 32; // 4294967296
      expect(
        () => IntAudit.multiply(big, big),
        throwsA(isA<OverflowException>()),
      );
    });
  });

  group('IntAudit.requireNonNegative', () {
    test('صفر وموجب مقبولان', () {
      expect(IntAudit.requireNonNegative(0), 0);
      expect(IntAudit.requireNonNegative(500), 500);
    });

    test('سالب مرفوض', () {
      expect(
        () => IntAudit.requireNonNegative(-1, field: 'invoiceAmount'),
        throwsA(isA<NegativeAmountException>()),
      );
    });
  });

  group('IntAudit.requireWithin', () {
    test('ضمن الميزانية مقبول', () {
      expect(IntAudit.requireWithin(50, 100), 50);
      expect(IntAudit.requireWithin(100, 100), 100); // مساوي مسموح
    });

    test('فوق الميزانية مرفوض (سداد > فاتورة)', () {
      expect(
        () => IntAudit.requireWithin(150, 100, field: 'paymentAmount'),
        throwsA(isA<BudgetExceededException>()),
      );
    });
  });

  group('IntAudit.requireIntMoney (ممنوع double)', () {
    test('int مقبول', () {
      expect(IntAudit.requireIntMoney(250), 250);
    });

    test('double مرفوض نهائياً حتى لو .0', () {
      expect(
        () => IntAudit.requireIntMoney(250.0, field: 'price'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
      expect(
        () => IntAudit.requireIntMoney(3.14, field: 'rate'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
    });
  });

  group('IntAudit.rateToMicro / applyRate', () {
    test('rateToMicro يحوّل 3.75 إلى 3750000', () {
      expect(IntAudit.rateToMicro(3.75), 3750000);
    });

    test('applyRate يحوّل 100 سنت بمعدل 0.30 → 30 سنت', () {
      // amountMinor=100, rateMicro=300000 (0.30 × 1e6)
      // result = 100 × 300000 ÷ 1e6 = 30
      expect(IntAudit.applyRate(100, 300000), 30);
    });

    test('applyRate يرفض الفيض', () {
      expect(
        () => IntAudit.applyRate(IntAudit.maxInt64, 2000000),
        throwsA(isA<OverflowException>()),
      );
    });
  });
}
