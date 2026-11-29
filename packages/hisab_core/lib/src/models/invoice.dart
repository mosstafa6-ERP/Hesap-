import 'package:governance/governance.dart';

/// سطر فاتورة — كميات وأسعار بوحدات صغرى صحيحة.
///
/// [lineTotalMinor] يُحسب في الخدمة عبر `IntAudit.multiply` (رفض فيض)
/// ويُخزَّن جاهزاً — لا يُعاد حسابه عند القراءة.
class InvoiceLine {
  const InvoiceLine({
    required this.productId,
    required this.productName,
    required this.qty,
    required this.unitPriceMinor,
    required this.lineTotalMinor,
  });

  final int productId;
  final String productName;

  /// الكمية المبيعة — صحيحة غير سالبة.
  final int qty;

  /// سعر الوحدة عند لحظة البيع (تاريخي، لا يتأثر بتغيير سعر الصنف).
  final int unitPriceMinor;

  /// إجمالي السطر = qty × unitPriceMinor (محسوب عبر IntAudit).
  final int lineTotalMinor;

  @override
  String toString() =>
      'Line(product#$productId ×$qty @$unitPriceMinor = $lineTotalMinor)';
}

/// فاتورة بيع — الحذف المنطقي فقط ([SoftDeletable]).
class Invoice implements SoftDeletable {
  const Invoice({
    required this.id,
    required this.dateUtc,
    required this.sellerId,
    required this.currencyCode,
    required this.lines,
    required this.totalMinor,
    this.deleted = false,
    this.deleteReason,
  });

  final int id;

  /// تاريخ الفاتورة — تُفحص عليه قيود الفترات المالية.
  final DateTime dateUtc;

  /// من أنشأ الفاتورة (UserSession.userId).
  final int sellerId;

  /// عملة الفاتورة (SAR, USD…) — السداد يجب أن يطابقها.
  final String currencyCode;

  /// سطور الفاتورة.
  final List<InvoiceLine> lines;

  /// إجمالي الفاتورة بوحدات صغرى — محسوب عبر IntAudit.
  final int totalMinor;

  @override
  final bool deleted;

  @override
  final String? deleteReason;

  @override
  Invoice markDeleted(String reason) => Invoice(
        id: id,
        dateUtc: dateUtc,
        sellerId: sellerId,
        currencyCode: currencyCode,
        lines: lines,
        totalMinor: totalMinor,
        deleted: true,
        deleteReason: reason,
      );

  @override
  String toString() =>
      'Invoice#$id $dateUtc currency=$currencyCode total=$totalMinor '
      'lines=${lines.length}${deleted ? ' [محذوفة]' : ''}';
}
