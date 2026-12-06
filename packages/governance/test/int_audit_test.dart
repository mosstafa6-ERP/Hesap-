// اختبارات المال الصحيح — القاعدة 1 والقرار د1.
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  group('IntAudit.requireIntMoney', () {
    test('يقبل عدداً صحيحاً بالوحدة الصغرى', () {
      expect(IntAudit.requireIntMoney(115000, name: 'total'), 115000);
      expect(IntAudit.requireIntMoney(0, name: 'zero'), 0);
    });

    test('يرفض العشري حتى لو كان قيمة صحيحة ظاهرياً (1.0)', () {
      expect(
        () => IntAudit.requireIntMoney(1.0, name: 'amount'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
      expect(
        () => IntAudit.requireIntMoney(15.2, name: 'amount'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
    });

    test('يرفض السالب وغير العدد', () {
      expect(
        () => IntAudit.requireIntMoney(-1, name: 'amount'),
        throwsArgumentError,
      );
      expect(
        () => IntAudit.requireIntMoney('100', name: 'amount'),
        throwsArgumentError,
      );
    });

    test('requirePositive يرفض الصفر والسالب', () {
      expect(() => IntAudit.requirePositive(0), throwsArgumentError);
      expect(() => IntAudit.requirePositive(-5), throwsArgumentError);
      expect(IntAudit.requirePositive(15000), 15000);
    });

    test('requireSignedInt يقبل الموقع ويرفض العشري', () {
      expect(IntAudit.requireSignedInt(-3300, name: 'net'), -3300);
      expect(
        () => IntAudit.requireSignedInt(2.5, name: 'net'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
    });
  });

  group('التقريب والتكلفة المرجحة (القرار د2)', () {
    test('roundHalfUpDiv: (333+334)÷2 → 334', () {
      expect(IntAudit.roundHalfUpDiv(667, 2), 334);
      expect(IntAudit.roundHalfUpDiv(666, 2), 333);
    });

    test('التقريب نصف وحدة أو أكثر لأعلى', () {
      expect(IntAudit.roundHalfUpDiv(1, 2), 1); // 0.5 → 1
      expect(IntAudit.roundHalfUpDiv(3, 2), 2); // 1.5 → 2
      expect(IntAudit.roundHalfUpDiv(4, 2), 2); // 2.0 → 2
    });

    test('مثال تحديث التكلفة الموثق: (100×900+100×1200)÷200 = 1050', () {
      final wac = IntAudit.roundHalfUpDiv(100 * 900 + 100 * 1200, 200);
      expect(wac, 1050);
    });
  });

  group('أدوات النسب (تُفعَّل كاملة في T9، وتستخدم للضريبة في T8)', () {
    test('rateToMicro: 15% → 150000', () {
      expect(IntAudit.rateToMicro(15), 150000);
      expect(IntAudit.rateToMicro(0), 0);
      expect(() => IntAudit.rateToMicro(101), throwsArgumentError);
      expect(() => IntAudit.rateToMicro(-1), throwsArgumentError);
    });

    test('rateFromBasisPoints: 1500 نقطة أساس → 150000', () {
      expect(IntAudit.rateFromBasisPoints(1500), 150000);
      expect(() => IntAudit.rateFromBasisPoints(10001), throwsArgumentError);
    });

    test('applyRate: 100000 بنسبة 15% → 15000 (مثال T8 الموثق)', () {
      expect(IntAudit.applyRate(100000, 150000), 15000);
    });

    test('applyRate بتقريب نصف وحدة لأعلى: 15.45 → 15 و 15.5 → 16', () {
      // 103 × 0.15 = 15.45 → 15
      expect(IntAudit.applyRate(103, 150000), 15);
      // 104 × 0.15 = 15.6 → 16
      expect(IntAudit.applyRate(104, 150000), 16);
    });

    test('applyRate يرفض نسبة سالبة أو فوق المئة', () {
      expect(
        () => IntAudit.applyRate(100, -1),
        throwsArgumentError,
      );
      expect(
        () => IntAudit.applyRate(100, 1000001),
        throwsArgumentError,
      );
      // ملاحظة: تمرير عشري للمبلغ يرفضه المحول الثابت نفسه (النوع int
      // في التوقيع) — وتمرير قيمة ديناميكية عشرية ترفض عبر requireIntMoney.
      expect(
        () => IntAudit.requireIntMoney(100.5, name: 'amountMinor'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
    });
  });

  group('بوابة DoubleMoneyForbiddenException', () {
    test('رسالة الخطأ تحمل اسم الحقل ونوع القيمة', () {
      try {
        IntAudit.requireIntMoney(0.99, name: 'vatMinor');
        fail('كان يجب أن يرمي');
      } on DoubleMoneyForbiddenException catch (e) {
        expect(e.parameterName, 'vatMinor');
        expect(e.toString(), contains('vatMinor'));
      }
    });
  });
}
