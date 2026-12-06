/// نموذج مرتجع البيع — المخرج 5 من بطاقة T8.
///
/// مرتبط بالفاتورة الأصلية، وأسطره تحمل الأجزاء المعكوسة محسوبة (الإيراد
/// الصافي، الضريبة، التكلفة بلقطة T5) — الحساب في الخدمة والدفع بالقيم هنا.
library;

import 'package:governance/governance.dart';

/// سطر مرتجع — الفهرس يشير إلى سطر الفاتورة الأصلية.
class SaleReturnLine {
  final int lineIndex;
  final int qty;
  final int revenueMinor;
  final int vatMinor;
  final int costMinor;

  SaleReturnLine({
    required this.lineIndex,
    required this.qty,
    required this.revenueMinor,
    required this.vatMinor,
    required this.costMinor,
  }) {
    if (lineIndex < 0) throw ArgumentError('فهرس سطر الفاتورة غير سالب');
    IntAudit.requirePositive(qty, name: 'qty');
    IntAudit.requireIntMoney(revenueMinor, name: 'revenueMinor');
    IntAudit.requireIntMoney(vatMinor, name: 'vatMinor');
    IntAudit.requireIntMoney(costMinor, name: 'costMinor');
  }
}

/// مستند مرتجع بيع — الهوية `RET-000001`... بسلسلة مستقلة.
class SaleReturn {
  final String id;
  final String invoiceId;
  final DateTime at;
  final int branchId;
  final int warehouseId;
  final String currency;
  final String reason;
  final String actor;
  final List<SaleReturnLine> lines;

  SaleReturn({
    required this.id,
    required this.invoiceId,
    required this.at,
    required this.branchId,
    required this.warehouseId,
    required this.currency,
    required this.reason,
    required this.actor,
    required List<SaleReturnLine> lines,
  })  : assert(reason.trim().isNotEmpty, 'سبب المرتجع إلزامي — المرتجع بلا سبب مرفوض'),
        assert(actor.trim().isNotEmpty, 'منفّذ المرتجع إلزامي'),
        lines = List.unmodifiable(lines) {
    if (id.trim().isEmpty) throw ArgumentError('معرّف المرتجع إلزامي');
    if (invoiceId.trim().isEmpty) throw ArgumentError('مرجع الفاتورة الأصلية إلزامي');
    if (currency.trim().isEmpty) throw ArgumentError('عملة المرتجع إلزامية');
    if (lines.isEmpty) throw StateError('مرتجع بلا أسطر مرفوض');
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية على المرتجع (القاعدة 3)');
    }
  }

  int get totalRevenueMinor =>
      lines.fold(0, (a, l) => a + l.revenueMinor);
  int get totalVatMinor => lines.fold(0, (a, l) => a + l.vatMinor);
  int get totalCostMinor => lines.fold(0, (a, l) => a + l.costMinor);
  int get totalReceivableMinor => totalRevenueMinor + totalVatMinor;
}
