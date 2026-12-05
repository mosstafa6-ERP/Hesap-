import 'package:governance/governance.dart';

/// **سياسة التكلفة الموحّدة — المتوسط المرجح المتحرك (قرار T5 موثق).**
///
/// القرار المعماري الموثق (الوثيقة الكاملة:
/// `docs/قرار-سياسة-التكلفة-2026-12-05.md`): تكلفة الوحدة تُحدَّث
/// بالمتوسط المرجح المتحرك على مستوى الصنف، بالوحدة الصغرى (عدد صحيح
/// خالص — ممنوع double نهائياً)، فور ترحيل كل دفعة شراء معتمدة.
///
/// الصيغة عند وصول دفعة شراء:
/// ```
/// التكلفة_الجديدة = round_half_up(
///   (الرصيد_قبل × التكلفة_القديمة + الكمية_الواردة × تكلفة_الواردة)
///   ÷ (الرصيد_قبل + الكمية_الواردة))
/// ```
///
/// **لماذا ليس FIFO؟** FIFO يتطلب طبقات تكلفة لكل دفعة (lots) مع
/// استهلاك مرتّب لكل سطر بيع وعكسه عند الحذف — تعقيد عالٍ ومخاطر
/// أعلى في بيئة متعددة المستأجرين بلا تتبع دفعات، والمردود المحاسبي
/// له محدود في قطاع التجارة الصغيرة المستهدف. المتوسط المرجح يجري
/// تحديثاً ذرياً بسيطاً قابلاً للتدقيق. الخيار موثق لا مخمَّن،
/// ويمكن مستقبلاً أن يصبح سياسة لكل منشأة دون تغيير العقد.
///
/// الحالات الحدية الموثقة:
///  - رصيد قبل ≤ 0 (صفري أو سالب): التكلفة الجديدة = تكلفة الدفعة
///    الواردة — لا يمكن إعادة بناء تاريخ سليم فوق رصيد غير صالح.
///  - كمية واردة ≤ 0: لا تغيير — سطر بلا كمية لا يمس التكلفة.
///  - التقريب: نصف-لأعلى حتمي بحساب صحيح خالص — لا فواصل عائمة.
///  - كل عملية عبر [IntAudit] — فيض 64-bit يُرفض ولا يُحَاف.
class CostPolicy {
  const CostPolicy._();

  /// اسم السياسة — قيمة موثقة تُخزَّن مع الإعدادات مستقبلاً.
  static const String policyName = 'moving_weighted_average';

  /// يُحسب تكلفة الوحدة الجديدة بعد دفعة شراء وفق المتوسط المرجح المتحرك.
  ///
  /// [currentQty]: رصيد الصنف قبل الحركة (قد يكون 0 أو سالباً).
  /// [currentUnitCost]: تكلفة الوحدة الحالية بالوحدة الصغرى (≥ 0).
  /// [incomingQty]: كمية الدفعة الواردة.
  /// [incomingUnitCost]: تكلفة وحدة الدفعة الواردة بالوحدة الصغرى (≥ 0).
  ///
  /// يُرجع تكلفة الوحدة الجديدة بعد الدمج (≥ 0).
  static int nextUnitCost({
    required int currentQty,
    required int currentUnitCost,
    required int incomingQty,
    required int incomingUnitCost,
  }) {
    IntAudit.requireNonNegative(currentUnitCost, field: 'currentUnitCost');
    IntAudit.requireNonNegative(incomingUnitCost, field: 'incomingUnitCost');

    // دفعة بلا كمية لا تمس التكلفة (حالة حدية موثقة).
    if (incomingQty <= 0) return currentUnitCost;

    // رصيد قبل غير صالح (صفري أو سالب) → تكلفة الدفعة الواردة
    // (حالة حدية موثقة — لا إعادة بناء تاريخ فوق رصيد غير سليم).
    if (currentQty <= 0) return incomingUnitCost;

    // تجميع قيمة المخزون الحالي والوارد بحساب صحيح آمن من الفيض.
    final currentPool = IntAudit.multiply(
      currentQty,
      currentUnitCost,
      op: 'wac.currentPool',
    );
    final incomingPool = IntAudit.multiply(
      incomingQty,
      incomingUnitCost,
      op: 'wac.incomingPool',
    );
    final poolTotal =
        IntAudit.add(currentPool, incomingPool, op: 'wac.poolTotal');
    final poolQty = IntAudit.add(currentQty, incomingQty, op: 'wac.poolQty');

    // تقريب نصف-لأعلى حتمي: floor((2×البسط + المقام) ÷ (2×المقام))
    // — حساب صحيح خالص، لا double.
    final doubledNumerator = IntAudit.add(
      IntAudit.add(poolTotal, poolTotal, op: 'wac.poolTotalDouble'),
      poolQty,
      op: 'wac.roundNumerator',
    );
    final doubledDenominator =
        IntAudit.add(poolQty, poolQty, op: 'wac.roundDenominator');
    return doubledNumerator ~/ doubledDenominator;
  }
}
