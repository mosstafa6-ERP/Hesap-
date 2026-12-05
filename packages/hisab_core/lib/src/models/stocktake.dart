/// **الجرد بالفرق — مستند موثق بقيدين متوازنين إلحاقيين (قرار T5).**
///
/// لكل جرد:
///  - الفارق = المعدود − الدفتري لكل صنف.
///  - **قيد الزيادات**: مدين «المخزون» / دائن «إيراد تسوية الجرد».
///  - **قيد النقص**: مدين «مصروف نقص الجرد» / دائن «المخزون».
///  - قيمة الفرق تُقيَّم بتكلفة الوحدة الحالية — الجرد يعدّل الكمية
///    والقيمة، ولا يغيّر تكلفة الوحدة (حالة موثقة في وثيقة القرار).
///  - القيدان إلحاقيان: لا تعديل ولا حذف — التصحيح بقيد جديد.
library;

import 'package:governance/governance.dart';

import 'inventory_movement.dart';
import 'product.dart';

/// سطر جرد وارد من الواجهة: الكمية الفعلية المعدودة.
class StocktakeLine {
  const StocktakeLine({required this.productId, required this.countedQty});

  final int productId;

  /// الكمية الفعلية المعدودة — غير سالبة.
  final int countedQty;
}

/// نوع القيد المحاسبي للجرد.
enum StocktakeEntryKind {
  /// قيد الزيادات (فارق موجب).
  surplus,

  /// قيد النقص (فارق سالب).
  shortage,
}

/// طرف في القيد: الحساب الموجَّه + إجمالي قيمته + أطرافه التفصيلية.
class StocktakeEntrySide {
  const StocktakeEntrySide({
    required this.account,
    required this.totalMinor,
    required this.lines,
  });

  /// اسم الحساب: inventory | stocktake_surplus_income |
  /// stocktake_shortage_expense.
  final String account;

  /// إجمالي قيمة الطرف بالوحدات الصغرى.
  final int totalMinor;

  /// الأطراف التفصيلية (سطر لكل صنف؛ الطرف المُجمَّع سطر واحد
  /// بـ productId = 0 توثيقاً أنه مُجمَّع لا صنف بعينه).
  final List<StocktakeEntryLine> lines;
}

/// طرف تفصيلي داخل قيد الجرد — يربط صنفاً بفارق كميته وقيمته.
class StocktakeEntryLine {
  const StocktakeEntryLine({
    required this.productId,
    required this.qtyDelta,
    required this.unitCostMinor,
    required this.valueMinor,
  });

  final int productId;

  /// فارق الكمية بإشارته: زيادة موجبة، نقص سالب، 0 للطرف المُجمَّع.
  final int qtyDelta;

  /// تكلفة الوحدة المطبقة عند التقييم.
  final int unitCostMinor;

  /// القيمة = |Δqty| × تكلفة الوحدة — محسوبة عبر IntAudit.
  final int valueMinor;
}

/// **قيد جرد متوازن — التوازن شرط بناء لا نتيجة حظ.**
///
/// كل [StocktakeEntry] يحمل طرفين (مدين/دائن) وإجمالاهما متساويان
/// إلزامياً؛ أي محاولة بناء قيد غير متوازن أو بقيمة صفر تُرفض فوراً
/// بـ [StateError] — لا يمكن أن يولد النظام قيداً غير متوازن.
class StocktakeEntry {
  /// يبني قيداً متوازناً — يرمي [StateError] عند عدم التوازن أو الصفر.
  StocktakeEntry({
    required this.id,
    required this.kind,
    required this.debit,
    required this.credit,
    required this.createdAtUtc,
  }) {
    if (debit.totalMinor != credit.totalMinor) {
      throw StateError(
        'قيد غير متوازن مرفوض: مدين=${debit.totalMinor} '
        'دائن=${credit.totalMinor} (القيد $id).',
      );
    }
    if (debit.totalMinor <= 0) {
      throw StateError('قيد بقيمة غير موجبة مرفوض: ${debit.totalMinor}.');
    }
  }

  final String id;
  final StocktakeEntryKind kind;
  final StocktakeEntrySide debit;
  final StocktakeEntrySide credit;
  final DateTime createdAtUtc;

  /// شرط التوازن — يُفحص ذاتياً في المُنشئ، ومتاح للقراءة/التقارير.
  bool get isBalanced => debit.totalMinor == credit.totalMinor;

  /// **قيد الزيادات**: مدين المخزون (سطر لكل صنف)، دائن إيراد تسوية
  /// الجرد (طرف مُجمَّع واحد). التوازن بالبناء.
  factory StocktakeEntry.surplus({
    required String id,
    required List<StocktakeEntryLine> lines,
    DateTime? createdAtUtc,
  }) {
    var total = 0;
    for (final line in lines) {
      total = IntAudit.add(total, line.valueMinor, op: 'stocktakeSurplusTotal');
    }
    return StocktakeEntry(
      id: id,
      kind: StocktakeEntryKind.surplus,
      debit: StocktakeEntrySide(
        account: 'inventory',
        totalMinor: total,
        lines: List.of(lines),
      ),
      credit: StocktakeEntrySide(
        account: 'stocktake_surplus_income',
        totalMinor: total,
        lines: [
          StocktakeEntryLine(
            productId: 0, // طرف مُجمَّع — لا صنف بعينه.
            qtyDelta: 0,
            unitCostMinor: 0,
            valueMinor: total,
          ),
        ],
      ),
      createdAtUtc: createdAtUtc ?? DateTime.now().toUtc(),
    );
  }

  /// **قيد النقص**: مدين مصروف نقص الجرد (طرف مُجمَّع واحد)، دائن
  /// المخزون (سطر لكل صنف). التوازن بالبناء.
  factory StocktakeEntry.shortage({
    required String id,
    required List<StocktakeEntryLine> lines,
    DateTime? createdAtUtc,
  }) {
    var total = 0;
    for (final line in lines) {
      total =
          IntAudit.add(total, line.valueMinor, op: 'stocktakeShortageTotal');
    }
    return StocktakeEntry(
      id: id,
      kind: StocktakeEntryKind.shortage,
      debit: StocktakeEntrySide(
        account: 'stocktake_shortage_expense',
        totalMinor: total,
        lines: [
          StocktakeEntryLine(
            productId: 0, // طرف مُجمَّع — لا صنف بعينه.
            qtyDelta: 0,
            unitCostMinor: 0,
            valueMinor: total,
          ),
        ],
      ),
      credit: StocktakeEntrySide(
        account: 'inventory',
        totalMinor: total,
        lines: List.of(lines),
      ),
      createdAtUtc: createdAtUtc ?? DateTime.now().toUtc(),
    );
  }

  @override
  String toString() =>
      'StocktakeEntry($id ${kind.name} Dr/${debit.account}='
      '${debit.totalMinor} Cr/${credit.account}=${credit.totalMinor})';
}

/// نتيجة ترحيل جرد: المستند + القيدان + الحركات + الأصناف المعدّلة.
class StocktakeResult {
  const StocktakeResult({
    required this.docId,
    required this.surplusEntry,
    required this.shortageEntry,
    required this.movements,
    required this.updatedProducts,
  });

  /// معرّف مستند الجرد.
  final String docId;

  /// قيد الزيادات — null إن لم توجد زيادات (لا قيد بلا أطراف).
  final StocktakeEntry? surplusEntry;

  /// قيد النقص — null إن لم توجد نواقص.
  final StocktakeEntry? shortageEntry;

  /// حركات المخزون الإلحاقية الموثقة بهذا الجرد.
  final List<InventoryMovement> movements;

  /// الأصناف بعد تعديل الكميات.
  final List<Product> updatedProducts;
}
