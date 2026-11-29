import 'package:governance/governance.dart';

import '../db/app_transaction.dart';
import '../models/invoice.dart';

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

  /// الأرباح: الإيراد ناقص التكلفة لفواتير عملة محددة. الفواتير المحذوفة
  /// منطقياً لا تدخل الحساب.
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
        SoftDeleteGuard.requireActive<Invoice>(
          inv,
          operation: 'profitCalculation',
        );
        if (inv.currencyCode != currencyCode) continue;
        revenue = IntAudit.add(revenue, inv.totalMinor, op: 'revenue');
        for (final line in inv.lines) {
          final product = await txn.getProduct(line.productId);
          if (product == null) continue;
          cost = IntAudit.add(
            cost,
            IntAudit.multiply(line.qty, product.costMinor, op: 'costLine'),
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

  /// التكاليف فقط — صلاحية [Permission.viewCosts].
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
        SoftDeleteGuard.requireActive<Invoice>(
          inv,
          operation: 'costCalculation',
        );
        if (inv.currencyCode != currencyCode) continue;
        for (final line in inv.lines) {
          final product = await txn.getProduct(line.productId);
          if (product == null) continue;
          cost = IntAudit.add(
            cost,
            IntAudit.multiply(line.qty, product.costMinor, op: 'costLine'),
            op: 'cost',
          );
        }
      }
      return cost;
    });
  }
}
