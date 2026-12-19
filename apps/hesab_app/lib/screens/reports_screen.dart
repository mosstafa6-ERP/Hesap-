/// شاشة التقارير — ملخصات حية من النواة + التقارير المتقدمة (T18):
/// ميزان مراجعة مفصل بأسطر الحسابات وتصدير CSV، تقرير ضريبي، مبيعات
/// الفروع، مخزون المستودعات، انتهاء صلاحية الدفعات، ومقارنة الفترات.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

class ReportsScreen extends StatelessWidget {
  final AppState state;

  const ReportsScreen({super.key, required this.state});

  // ── نافذة عرض نص تقرير ──

  void _showReport(BuildContext context, String title, String body,
      {String? csv}) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title, style: const TextStyle(fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Text(body,
                  style:
                      const TextStyle(fontSize: 12, fontFamily: 'monospace')),
            ),
          ),
          actions: [
            if (csv != null)
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: csv));
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('نُسخ CSV إلى الحافظة')),
                  );
                },
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('نسخ CSV'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  // ── القوائم المالية ERP 2026 ──

  /// نطاق الشهر الحالي — نافذة القوائم الافتراضية.
  (DateTime, DateTime) _monthRange() {
    final now = DateTime.now().toUtc();
    final from = DateTime.utc(now.year, now.month, 1);
    return (from, now);
  }

  void _showIncomeStatement(BuildContext context) {
    final (from, to) = _monthRange();
    final report = IncomeStatement.of(
      state.journalEntries,
      from: from,
      to: to,
      branchId: 1,
    );
    _showReport(
      context,
      'قائمة الدخل (من بداية الشهر)',
      'الإيراد: ${MoneyInput.format(report.revenueMinor)}\n'
          'المردودات: ${MoneyInput.format(report.returnsMinor)}\n'
          'صافي الإيراد: ${MoneyInput.format(report.netRevenueMinor)}\n'
          'تكلفة البضاعة المبيعة: ${MoneyInput.format(report.cogsMinor)}\n'
          'مجمل الربح: ${MoneyInput.format(report.grossProfitMinor)}\n'
          'المصاريف التشغيلية: ${MoneyInput.format(report.operatingExpensesMinor)}\n'
          'إيرادات أخرى: ${MoneyInput.format(report.otherIncomeMinor)}\n'
          'صافي الربح: ${MoneyInput.format(report.netProfitMinor)}',
      csv: report.csv(),
    );
  }

  void _showBalanceSheet(BuildContext context) {
    final report = BalanceSheet.of(
      state.journalEntries,
      asOf: DateTime.now().toUtc(),
      branchId: 1,
    );
    _showReport(
      context,
      'الميزانية العمومية',
      'النقد: ${MoneyInput.format(report.cashMinor)}\n'
          'الذمم المدينة: ${MoneyInput.format(report.receivablesMinor)}\n'
          'المخزون: ${MoneyInput.format(report.inventoryMinor)}\n'
          'أصول أخرى: ${MoneyInput.format(report.otherAssetsMinor)}\n'
          'إجمالي الأصول: ${MoneyInput.format(report.totalAssetsMinor)}\n'
          '─ الالتزامات ─\n'
          'ذمم الموردين: ${MoneyInput.format(report.payablesMinor)}\n'
          'التزامات أخرى: ${MoneyInput.format(report.otherLiabilitiesMinor)}\n'
          'إجمالي الالتزامات: ${MoneyInput.format(report.totalLiabilitiesMinor)}\n'
          '─ حقوق الملكية ─\n'
          'رأس المال: ${MoneyInput.format(report.ownerCapitalMinor)}\n'
          'الأرباح المحتجزة: ${MoneyInput.format(report.retainedEarningsMinor)}\n'
          'إجمالي حقوق الملكية: ${MoneyInput.format(report.equityMinor)}',
      csv: report.csv(),
    );
  }

  void _showCashFlow(BuildContext context) {
    final (from, to) = _monthRange();
    final report = CashFlowStatement.of(
      state.journalEntries,
      from: from,
      to: to,
      branchId: 1,
    );
    _showReport(
      context,
      'التدفقات النقدية (من بداية الشهر)',
      'رصيد الافتتاح: ${MoneyInput.format(report.openingCashMinor)}\n'
          '─ تشغيل ─\n'
          'دخل: ${MoneyInput.format(report.operating.inflowMinor)} • '
          'خروج: ${MoneyInput.format(report.operating.outflowMinor)} • '
          'صافي: ${MoneyInput.format(report.operating.netMinor)}\n'
          '─ استثمار ─\n'
          'دخل: ${MoneyInput.format(report.investing.inflowMinor)} • '
          'خروج: ${MoneyInput.format(report.investing.outflowMinor)} • '
          'صافي: ${MoneyInput.format(report.investing.netMinor)}\n'
          '─ تمويل ─\n'
          'دخل: ${MoneyInput.format(report.financing.inflowMinor)} • '
          'خروج: ${MoneyInput.format(report.financing.outflowMinor)} • '
          'صافي: ${MoneyInput.format(report.financing.netMinor)}\n'
          'صافي التغير النقدي: ${MoneyInput.format(report.netCashDeltaMinor)}\n'
          'رصيد الختام: ${MoneyInput.format(report.closingCashMinor)}',
      csv: report.csv(),
    );
  }

  void _showAgedPayables(BuildContext context) {
    final now = DateTime.now().toUtc();
    final report = state.payables.agedPayablesReport(asOf: now);
    final buffer = StringBuffer();
    if (report.rows.isEmpty) buffer.writeln('لا ذمم دائنة للموردين حالياً.');
    for (final r in report.rows) {
      buffer.writeln('المورد ${r.supplierId}: الذمة '
          '${MoneyInput.format(r.totalOutstandingMinor)} • حتى 30 '
          '${MoneyInput.format(r.bucketsMinor[AgingBucket.current] ?? 0)} • '
          '31–60 ${MoneyInput.format(r.bucketsMinor[AgingBucket.d30] ?? 0)} • '
          '61–90 ${MoneyInput.format(r.bucketsMinor[AgingBucket.d60] ?? 0)} • '
          'فوق 90 ${MoneyInput.format(r.bucketsMinor[AgingBucket.d90plus] ?? 0)}');
    }
    buffer.writeln('الإجمالي: ${MoneyInput.format(report.totalOutstandingMinor)}');
    _showReport(context, 'أعمار مستحقات الموردين', buffer.toString(),
        csv: state.payables.agedPayablesCsv(asOf: now));
  }

  void _showTrialBalance(BuildContext context) {
    final report = state.reportsAdvanced.trialBalance();
    final buffer = StringBuffer();
    for (final r in report.rows) {
      buffer.writeln('${r.account}: مدين ${MoneyInput.format(r.debitMinor)} • '
          'دائن ${MoneyInput.format(r.creditMinor)} • '
          'صافي ${MoneyInput.format(r.netMinor)}');
    }
    buffer.writeln('الإجمالي: مدين ${MoneyInput.format(report.totalDebitMinor)} '
        '• دائن ${MoneyInput.format(report.totalCreditMinor)} — '
        '${report.isBalanced ? "متوازن" : "غير متوازن!"}');
    _showReport(context, 'ميزان المراجعة', buffer.toString(),
        csv: state.reportsAdvanced.trialBalanceCsv());
  }

  // ── التقرير الضريبي ──

  void _showTaxReport(BuildContext context) {
    final rateCtrl = TextEditingController(text: '0');
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('التقرير الضريبي', style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: rateCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'النسبة بالمئة (مثل 14)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              const Text('تحسب من قائمة الدخل الحية: صافي المبيعات × النسبة.',
                  style: TextStyle(fontSize: 11)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final percent = int.tryParse(rateCtrl.text.trim()) ?? 0;
                final report =
                    state.reportsAdvanced.taxReport(rateBps: percent * 100);
                Navigator.pop(ctx);
                _showReport(
                  context,
                  'التقرير الضريبي (${report.rateBps / 100}%)',
                  'إجمالي المبيعات: ${MoneyInput.format(report.totalSalesMinor)}\n'
                      'المرتجعات: ${MoneyInput.format(report.totalReturnsMinor)}\n'
                      'صافي المبيعات: ${MoneyInput.format(report.netSalesMinor)}\n'
                      'الضريبة المستحقة: ${MoneyInput.format(report.taxDueMinor)}',
                );
              },
              child: const Text('حساب'),
            ),
          ],
        ),
      ),
    );
  }

  // ── مبيعات الفروع ──

  void _showBranchSales(BuildContext context) {
    final rows = state.reportsAdvanced.branchSalesReport();
    final buffer = StringBuffer();
    if (rows.isEmpty) buffer.writeln('لا مبيعات مسجلة بعد.');
    for (final r in rows) {
      buffer.writeln('الفرع ${r.branchId}: مبيعات '
          '${MoneyInput.format(r.salesMinor)} • مرتجعات '
          '${MoneyInput.format(r.returnsMinor)} • صافي '
          '${MoneyInput.format(r.netSalesMinor)}');
    }
    _showReport(context, 'مبيعات الفروع', buffer.toString());
  }

  // ── مخزون المستودعات ──

  void _showWarehouseStock(BuildContext context) {
    final rows = state.reportsAdvanced.warehouseStockReport();
    final buffer = StringBuffer();
    if (rows.isEmpty) buffer.writeln('لا حركات مخزون بعد.');
    for (final r in rows) {
      buffer.writeln('مستودع ${r.warehouseId}: ${r.itemName} '
          '(${r.itemId}) — الكمية ${r.qty}');
    }
    _showReport(context, 'مخزون المستودعات', buffer.toString());
  }

  // ── انتهاء صلاحية الدفعات (FEFO) ──

  void _showBatchExpiry(BuildContext context) {
    final rows =
        state.reportsAdvanced.batchExpiryReport(asOf: DateTime.now().toUtc());
    final buffer = StringBuffer();
    if (rows.isEmpty) buffer.writeln('لا دفعات مسجلة بعد.');
    for (final r in rows) {
      final status = switch (r.status) {
        BatchExpiryStatus.expired => 'منتهية!',
        BatchExpiryStatus.valid => 'سارية',
        BatchExpiryStatus.noExpiry => 'بلا تاريخ',
      };
      buffer.writeln('الدفعة ${r.batchId} — ${r.itemId} • كمية ${r.qty} • '
          'الحالة: $status');
    }
    _showReport(context, 'انتهاء صلاحية الدفعات', buffer.toString());
  }

  // ── مقارنة الفترات (الشهر الحالي مقابل السابق) ──

  void _showPeriodComparison(BuildContext context) {
    final now = DateTime.now().toUtc();
    final currentFrom = DateTime.utc(now.year, now.month, 1);
    final currentTo = now;
    final prevMonth = now.month == 1 ? 12 : now.month - 1;
    final prevYear = now.month == 1 ? now.year - 1 : now.year;
    final previousFrom = DateTime.utc(prevYear, prevMonth, 1);
    final previousTo =
        DateTime.utc(prevYear, prevMonth + 1, 1).subtract(const Duration(days: 1));
    final cmp = state.reportsAdvanced.periodComparison(
      currentFrom: currentFrom,
      currentTo: currentTo,
      previousFrom: previousFrom,
      previousTo: previousTo,
    );
    final buffer = StringBuffer();
    buffer.writeln('الشهر الحالي: إيراد ${MoneyInput.format(cmp.current.netRevenueMinor)} '
        '• ربح صافي ${MoneyInput.format(cmp.current.netProfitMinor)}');
    buffer.writeln('الشهر السابق: إيراد ${MoneyInput.format(cmp.previous.netRevenueMinor)} '
        '• ربح صافي ${MoneyInput.format(cmp.previous.netProfitMinor)}');
    buffer.writeln('الفارق: إيراد ${MoneyInput.format(cmp.revenueDeltaMinor)} • '
        'ربح ${MoneyInput.format(cmp.netProfitDeltaMinor)}');
    _showReport(context, 'مقارنة الفترات', buffer.toString());
  }

  @override
  Widget build(BuildContext context) {
    final kpis = state.dashboardKpis;
    final invoices = state.invoices;
    var purchasesMinor = 0;
    for (final po in state.purchaseOrders) {
      purchasesMinor += po.totalMinor;
    }
    var stockValueMinor = 0;
    for (final item in state.items) {
      stockValueMinor += item.qty * item.costMinor;
    }
    var creditOutstanding = 0;
    for (final inv in invoices) {
      if (inv.status == SalesInvoiceStatus.credit) {
        creditOutstanding += inv.remainingMinor;
      }
    }
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('التقارير', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'ملخصات حية من قاعدة البيانات الفعلية + التقارير المتقدمة '
              'من قيود اليومية (ميزان مفصل وضريبي وأبعاد الفروع والمستودعات).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _reportCard(
              context,
              'مبيعات اليوم (ل.س)',
              MoneyInput.format(kpis.salesMinor),
              Icons.trending_up,
              const Color(0xFF2563EB),
            ),
            _reportCard(
              context,
              'أرباح اليوم (ل.س)',
              MoneyInput.format(kpis.profitMinor),
              Icons.savings,
              const Color(0xFF059669),
            ),
            _reportCard(
              context,
              'قيمة المخزون بالكلفة (ل.س)',
              MoneyInput.format(stockValueMinor),
              Icons.inventory_2,
              const Color(0xFFCA8A04),
            ),
            _reportCard(
              context,
              'إجمالي أوامر الشراء (ل.س)',
              MoneyInput.format(purchasesMinor),
              Icons.local_shipping,
              const Color(0xFF7C3AED),
            ),
            _reportCard(
              context,
              'آجل غير محصّل (ل.س)',
              MoneyInput.format(creditOutstanding),
              Icons.schedule,
              const Color(0xFFDC2626),
            ),
            _reportCard(
              context,
              'أصناف تحت حد الطلب',
              '${kpis.lowStockCount}',
              Icons.warning_amber,
              const Color(0xFFEA580C),
            ),
            const SizedBox(height: 12),
            Text('القوائم المالية (ERP 2026)',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showIncomeStatement(context),
                  icon: const Icon(Icons.receipt_long, size: 18),
                  label: const Text('قائمة الدخل'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showBalanceSheet(context),
                  icon: const Icon(Icons.account_balance, size: 18),
                  label: const Text('الميزانية العمومية'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showCashFlow(context),
                  icon: const Icon(Icons.water_drop_outlined, size: 18),
                  label: const Text('التدفقات النقدية'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showAgedPayables(context),
                  icon: const Icon(Icons.schedule_send, size: 18),
                  label: const Text('أعمار الموردين'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('التقارير المتقدمة (T18)',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showTrialBalance(context),
                  icon: const Icon(Icons.balance, size: 18),
                  label: const Text('ميزان المراجعة'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showTaxReport(context),
                  icon: const Icon(Icons.percent, size: 18),
                  label: const Text('التقرير الضريبي'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showBranchSales(context),
                  icon: const Icon(Icons.store, size: 18),
                  label: const Text('مبيعات الفروع'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showWarehouseStock(context),
                  icon: const Icon(Icons.warehouse, size: 18),
                  label: const Text('مخزون المستودعات'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showBatchExpiry(context),
                  icon: const Icon(Icons.event_busy, size: 18),
                  label: const Text('انتهاء الدفعات'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showPeriodComparison(context),
                  icon: const Icon(Icons.compare_arrows, size: 18),
                  label: const Text('مقارنة الفترات'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _reportCard(
    BuildContext context,
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(title, style: const TextStyle(fontSize: 13)),
        trailing: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}
