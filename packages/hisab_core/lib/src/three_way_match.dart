/// المطابقة الثلاثية P2P — بطاقة T9 (تنفيذ مباشر بقرار المالك).
///
/// قبل اعتماد فاتورة المورد أو سدادها يُقارن ثلاثياً:
/// أمر الشراء (PO) ↔ سند الاستلام (GRN) ↔ الإجمالي المعلن للفاتورة.
/// - الاستلام الزائد عن الأمر يحجب (كمية أكبر من المطلوب بلا سند).
/// - فارق سعر الاستلام عن سعر الأمر فوق السماح يحجب.
/// - فارق الإجمالي المعلن عن إجمالي المستلَم فوق السماح يحجب.
/// - الاستلام الناقص (تسليم جزئي) مسموح — يُفوتر المستلَم فعلاً.
/// كل الحسابات int بالوحدة الصغرى حصراً (القاعدة 1)، والسماح بنقاط الأساس
/// (bps: 10000 = 100%).
library;

import 'purchases.dart';

/// نتيجة المطابقة الثلاثية.
enum ThreeWayMatchStatus { matched, blocked }

/// بند فارق واحد — رمز ورسالة عربية وقيمة الفارق بالوحدة الصغرى.
class MatchIssue {
  /// رمز الفارق: over-receipt | price-variance | total-variance.
  final String code;

  /// الصنف المعني أو '-' للفوارق الكلية.
  final String itemId;

  /// رسالة عربية موصوفة.
  final String messageAr;

  /// قيمة الفارق المطلقة بالوحدة الصغرى.
  final int varianceMinor;

  const MatchIssue({
    required this.code,
    required this.itemId,
    required this.messageAr,
    required this.varianceMinor,
  });
}

/// حصيلة المطابقة الثلاثية لمستندات دورة شراء واحدة.
class ThreeWayMatchResult {
  final String poId;
  final String grnId;
  final int poTotalMinor;
  final int grnTotalMinor;
  final int declaredInvoiceTotalMinor;
  final int qtyTolerance;
  final int priceToleranceBps;
  final int totalToleranceBps;
  final List<MatchIssue> issues;

  const ThreeWayMatchResult({
    required this.poId,
    required this.grnId,
    required this.poTotalMinor,
    required this.grnTotalMinor,
    required this.declaredInvoiceTotalMinor,
    required this.qtyTolerance,
    required this.priceToleranceBps,
    required this.totalToleranceBps,
    required this.issues,
  });

  ThreeWayMatchStatus get status =>
      issues.isEmpty ? ThreeWayMatchStatus.matched : ThreeWayMatchStatus.blocked;

  bool get isBlocked => status == ThreeWayMatchStatus.blocked;
}

/// استثناء حاجز المطابقة — تُرفض العملية ولا تُكتب أي بيانات.
class InvoiceMismatchException implements Exception {
  final ThreeWayMatchResult result;
  const InvoiceMismatchException(this.result);

  @override
  String toString() =>
      'فشلت المطابقة الثلاثية: ${result.issues.map((i) => i.messageAr).join('؛ ')}';
}

/// محرك المطابقة الثلاثية — دوال ساكنة بلا حالة، int حصراً.
class ThreeWayMatcher {
  const ThreeWayMatcher._();

  /// يقارن أمر الشراء بسند الاستلام وبالإجمالي المعلن لفاتورة المورد.
  static ThreeWayMatchResult match({
    required PurchaseOrderState po,
    required GoodsReceiptState grn,
    required int declaredInvoiceTotalMinor,
    int qtyTolerance = 0,
    int priceToleranceBps = 0,
    int totalToleranceBps = 0,
  }) {
    final issues = <MatchIssue>[];

    // 1) الاستلام الزائد عن أمر الشراء يحجب — والناقص (جزئي) مسموح.
    final poQty = <String, int>{};
    for (final l in po.lines) {
      poQty[l.itemId] = (poQty[l.itemId] ?? 0) + l.qty;
    }
    final grnQty = <String, int>{};
    for (final l in grn.lines) {
      grnQty[l.itemId] = (grnQty[l.itemId] ?? 0) + l.qty;
    }
    for (final e in grnQty.entries) {
      final ordered = poQty[e.key] ?? 0;
      final over = e.value - ordered;
      if (over > qtyTolerance) {
        issues.add(MatchIssue(
          code: 'over-receipt',
          itemId: e.key,
          messageAr:
              'استلام زائد للصنف ${e.key}: ${e.value} مستلم مقابل $ordered مطلوب',
          varianceMinor: over,
        ));
      }
    }

    // 2) فارق سعر الاستلام عن سعر الأمر فوق السماح يحجب.
    final poCost = <String, int>{};
    for (final l in po.lines) {
      poCost[l.itemId] = l.unitCostMinor;
    }
    for (final l in grn.lines) {
      final cost = poCost[l.itemId];
      if (cost == null) {
        continue; // صنف بلا أمر — يُحجب بند الاستلام الزائد أعلاه.
      }
      final variance = (l.unitCostMinor - cost) * l.qty;
      final basis = cost * l.qty;
      final tolerance = basis * priceToleranceBps ~/ 10000;
      if (variance.abs() > tolerance) {
        issues.add(MatchIssue(
          code: 'price-variance',
          itemId: l.itemId,
          messageAr:
              'فارق سعر الصنف ${l.itemId}: مستلم ${l.unitCostMinor} مقابل أمر $cost',
          varianceMinor: variance.abs(),
        ));
      }
    }

    // 3) فارق الإجمالي المعلن عن إجمالي المستلَم فوق السماح يحجب.
    final totalVariance = (declaredInvoiceTotalMinor - grn.totalMinor).abs();
    final totalTolerance = grn.totalMinor * totalToleranceBps ~/ 10000;
    if (totalVariance > totalTolerance) {
      issues.add(MatchIssue(
        code: 'total-variance',
        itemId: '-',
        messageAr:
            'فارق الإجمالي المعلن $declaredInvoiceTotalMinor مقابل المستلَم ${grn.totalMinor}',
        varianceMinor: totalVariance,
      ));
    }

    return ThreeWayMatchResult(
      poId: po.id,
      grnId: grn.id,
      poTotalMinor: po.totalMinor,
      grnTotalMinor: grn.totalMinor,
      declaredInvoiceTotalMinor: declaredInvoiceTotalMinor,
      qtyTolerance: qtyTolerance,
      priceToleranceBps: priceToleranceBps,
      totalToleranceBps: totalToleranceBps,
      issues: issues,
    );
  }
}
