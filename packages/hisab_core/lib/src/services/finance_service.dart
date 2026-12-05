import 'package:governance/governance.dart';

import '../db/app_transaction.dart';

/// نتيجة الأرباح لعملة واحدة.
class ProfitReport {
  const ProfitReport({
    required this.currencyCode,
    required this.revenueMinor,
    required this.costMinor,
    required this.profitMinor,
    required this.invoiceCount,
  });

  final String currencyCode;
  final int revenueMinor;
  final int costMinor;
  final int profitMinor;
  final int invoiceCount;

  @override
  String toString() =>
      'ProfitReport($currencyCode: revenue=$revenueMinor cost=$costMinor '
      'profit=$profitMinor invoices=$invoiceCount)';
}

/// **خدمة المال الحساس** — الأرباح والتكاليف ممنوعة على الكاشير وأمين
/// المخزن ([Permission.viewProfits]/[Permission.viewCosts]).
class FinanceService {
  const FinanceService();

  /// **الأرباح — باللقطة التاريخية وبلا انهيار على المحذوف (قرار T5).**
  ///
  /// 1. الفواتير المحذوفة منطقياً **تُتخطى** — الحذف المنطقي يعني
  ///    إلغاء الأثر المحاسبي، فلا تُحسب ولا تُسقط التقرير (كانت
  ///    `SoftDeleteGuard.requireActive` ترمي استثناءً فتُسقط حساب
  ///    الأرباح كله عند وجود فاتورة محذوفة — عيب W3).
  /// 2. تكلفة كل سطر تُقرأ من `unitCostSnapshotMinor` المسجلة لحظة
  ///    البيع — تغيّر تكلفة الصنف بعد البيع لا يمس أرباح لحظته
  ///    (كانت تُقرأ من التكلفة «الحالية» للصنف — عيب الإصلاح الحرج 4).
  Future<ProfitReport> profits(
    UserSession session, {
    required String currencyCode,
    required AppTransactionProvider db,
  }) {
    return db.transaction<ProfitReport>((txn) async {
      RbacGuard.require(
        session,
        Permission.viewProfits,
        operation: 'FinanceService.profits',
      );
      var revenue = 0;
      var cost = 0;
      var count = 0;
      for (final inv in await txn.listInvoices()) {
        // المحذوف منطقياً يُتخطى — لا استثناء ولا إدخال في الحساب.
        if (inv.deleted) continue;
        if (inv.currencyCode != currencyCode) continue;
        revenue = IntAudit.add(revenue, inv.totalMinor, op: 'revenue');
        for (final line in inv.lines) {
          cost = IntAudit.add(
            cost,
            IntAudit.multiply(
              line.qty,
              line.unitCostSnapshotMinor,
              op: 'costLineSnapshot',
            ),
            op: 'cost',
          );
        }
        count += 1;
      }
      final profit = IntAudit.subtract(revenue, cost, op: 'profit');
      return ProfitReport(
        currencyCode: currencyCode,
        revenueMinor: revenue,
        costMinor: cost,
        profitMinor: profit,
        invoiceCount: count,
      );
    });
  }

  /// التكاليف فقط — صلاحية [Permission.viewCosts]. بنفس قرار T5:
  /// تخطي المحذوف منطقياً + اللقطة التاريخية حصراً.
  Future<int> costs(
    UserSession session, {
    required String currencyCode,
    required AppTransactionProvider db,
  }) {
    return db.transaction<int>((txn) async {
      RbacGuard.require(
        session,
        Permission.viewCosts,
        operation: 'FinanceService.costs',
      );
      var cost = 0;
      for (final inv in await txn.listInvoices()) {
        if (inv.deleted) continue;
        if (inv.currencyCode != currencyCode) continue;
        for (final line in inv.lines) {
          cost = IntAudit.add(
            cost,
            IntAudit.multiply(
              line.qty,
              line.unitCostSnapshotMinor,
              op: 'costLineSnapshot',
            ),
            op: 'cost',
          );
        }
      }
      return cost;
    });
  }
}
