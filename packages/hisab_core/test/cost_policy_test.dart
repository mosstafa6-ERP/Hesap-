import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

/// اختبارات وحدة سياسة التكلفة الموحدة — المتوسط المرجح المتحرك
/// (قرار T5 الموثق: docs/قرار-سياسة-التكلفة-2026-12-05.md).
void main() {
  group('CostPolicy — المتوسط المرجح المتحرك', () {
    test('رصيد صفري قبل الشراء → تكلفة الدفعة الواردة', () {
      expect(
        CostPolicy.nextUnitCost(
          currentQty: 0,
          currentUnitCost: 900,
          incomingQty: 10,
          incomingUnitCost: 1250,
        ),
        1250,
        reason: 'لا يمكن دمج قيمة فوق رصيد صفري — الحالة الحدية الموثقة.',
      );
    });

    test('متوسط مرجح بسيط: (10×900 + 10×1100) ÷ 20 = 1000', () {
      expect(
        CostPolicy.nextUnitCost(
          currentQty: 10,
          currentUnitCost: 900,
          incomingQty: 10,
          incomingUnitCost: 1100,
        ),
        1000,
      );
    });

    test('تقريب نصف-لأعلى: (1×1 + 1×2) ÷ 2 = 1.5 → 2', () {
      expect(
        CostPolicy.nextUnitCost(
          currentQty: 1,
          currentUnitCost: 1,
          incomingQty: 1,
          incomingUnitCost: 2,
        ),
        2,
        reason: 'النصف يُقرَّب لأعلى حتمياً بحساب صحيح خالص.',
      );
    });

    test('تقريب نصف-لأعلى: (1×5 + 2×6) ÷ 3 = 17/3 → 6', () {
      expect(
        CostPolicy.nextUnitCost(
          currentQty: 1,
          currentUnitCost: 5,
          incomingQty: 2,
          incomingUnitCost: 6,
        ),
        6,
        reason: '17/3 ≈ 5.67 → 6 (نصف-لأعلى).',
      );
    });

    test('كمية واردة صفر → لا تغيير في التكلفة', () {
      expect(
        CostPolicy.nextUnitCost(
          currentQty: 5,
          currentUnitCost: 900,
          incomingQty: 0,
          incomingUnitCost: 3000,
        ),
        900,
        reason: 'سطر بلا كمية لا يمس التكلفة — الحالة الحدية الموثقة.',
      );
    });

    test('رصيد سالب قبل الشراء → تكلفة الدفعة الواردة (موثق)', () {
      expect(
        CostPolicy.nextUnitCost(
          currentQty: -3,
          currentUnitCost: 900,
          incomingQty: 5,
          incomingUnitCost: 700,
        ),
        700,
      );
    });

    test('انخفاض سعر الشراء → المتوسط ينخفض: (20×1000 + 20×500) ÷ 40 = 750',
        () {
      expect(
        CostPolicy.nextUnitCost(
          currentQty: 20,
          currentUnitCost: 1000,
          incomingQty: 20,
          incomingUnitCost: 500,
        ),
        750,
      );
    });

    test('تكلفة واردة سالبة → NegativeAmountException', () {
      expect(
        () => CostPolicy.nextUnitCost(
          currentQty: 5,
          currentUnitCost: 900,
          incomingQty: 1,
          incomingUnitCost: -1,
        ),
        throwsA(isA<NegativeAmountException>()),
      );
    });

    test('فيض 64-bit يُرفض لا يُحَاف — كل العملية عبر IntAudit', () {
      const huge = IntAudit.maxInt64 ~/ 2;
      expect(
        () => CostPolicy.nextUnitCost(
          currentQty: 2,
          currentUnitCost: huge,
          incomingQty: 2,
          incomingUnitCost: huge,
        ),
        throwsA(isA<OverflowException>()),
        reason: '2×(max/2) + 2×(max/2) تجاوز 64-bit — مرفوض.',
      );
    });

    test('اسم السياسة قيمة موثقة ثابتة', () {
      expect(CostPolicy.policyName, 'moving_weighted_average');
    });
  });
}
