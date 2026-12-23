/// شاشة التقارير — ملخصات حية من النواة + التقارير المتقدمة (T18):
/// ميزان مراجعة مفصل بأسطر الحسابات وتصدير CSV، تقرير ضريبي، مبيعات
/// الفروع، مخزون المستودعات، انتهاء صلاحية الدفعات، ومقارنة الفترات.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton.dart';

class ReportsScreen extends StatelessWidget {
  final AppState state;

  const ReportsScreen({super.key, required this.state});

  // ── نافذة عرض تقرير — Sheet واسعة بجدول نصي قابل للتمرير وتصدير CSV
  // ومشاركة نصية — تسميات تجارية واضحة بلا ملاحظات مطوّرين.

  void _showReport(BuildContext context, String title, String body,
      {String? csv}) {
    AppSheet.show<void>(
      context,
      title: title,
      initialHeight: 0.8,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              body,
              style:
                  const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 12),
          // Wrap لا Row: أزرار التصدير تلتصق يميناً وتلتف عند الحاجة —
          // بلا أي فيض أفقي مهما كان الخط العربي عريضاً.
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            runSpacing: 4,
            children: [
              if (csv != null)
                TextButton.icon(
                  key: const ValueKey('report-export-csv'),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: csv));
                    showSnack(ctx, 'نُسخ CSV إلى الحافظة — جاهز للتصدير');
                  },
                  icon: const Icon(Icons.file_download_outlined, size: 16),
                  label: const Text('تصدير CSV'),
                ),
              TextButton.icon(
                key: const ValueKey('report-share'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: body));
                  showSnack(ctx, 'نُسخ نص التقرير إلى الحافظة — جاهز للمشاركة');
                },
                icon: const Icon(Icons.share, size: 16),
                label: const Text('مشاركة'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ],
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

  // ── ربحية الأصناف والمصالحة (ERP 2026) ──

  void _showItemProfitability(BuildContext context) {
    final now = DateTime.now().toUtc();
    final perCurrency = state.profitability.byCurrency(asOf: now);
    if (perCurrency.isEmpty) {
      _showReport(context, 'ربحية الأصناف',
          'لا فواتير بيع بعد — أول عملية بيع تبني التقرير فوراً.');
      return;
    }
    final codes = perCurrency.keys.toList();
    final buf = StringBuffer();
    final csvParts = <String>[];
    var lossCount = 0;
    for (final code in codes) {
      final report = perCurrency[code]!;
      final symbol = code == 'SYP' ? 'ل.س' : code == 'USD' ? '\$' : code;
      buf.writeln('ربحية الأصناف ($symbol) — أفضل الأصناف ربحاً:');
      if (report.rows.isEmpty) {
        buf.writeln('• لا مبيعات بهذه العملة بعد');
      }
      final top = report.topProfitable(limit: 8);
      for (final r in top) {
        buf.writeln('• ${r.itemName} (${r.itemId}): مبيعة ${r.soldQty} '
            'ورجعت ${r.returnedQty} — صافي إيراد '
            '${MoneyInput.format(r.netRevenueMinor)} وربح '
            '${MoneyInput.format(r.grossProfitMinor)} '
            'بهامش ${(r.marginBps / 100).toStringAsFixed(1)}٪');
      }
      if (report.rows.length > top.length) {
        buf.writeln('... و${report.rows.length - top.length} أصناف أخرى');
      }
      buf.writeln('الإجمالي ($symbol): صافي إيراد '
          '${MoneyInput.format(report.totalNetRevenueMinor)} وربح '
          '${MoneyInput.format(report.totalGrossProfitMinor)} بهامش '
          '${(report.overallMarginBps / 100).toStringAsFixed(1)}٪');
      lossCount += report.lossMakers.length;
      csvParts.add('ربحية الأصناف ($symbol)\n${report.csv()}');
    }
    if (lossCount > 0) {
      buf.writeln('تنبيه الوكيل الذكي: $lossCount صنفاً سالب الربح — '
          'راجع الأسعار والتكاليف قبل استمرار بيعها.');
    }
    _showReport(context, 'ربحية الأصناف', buf.toString(),
        csv: csvParts.join('\n'));
  }

  void _showReconciliation(BuildContext context) {
    final report =
        state.reconciliation.run(asOf: DateTime.now().toUtc());
    final buf = StringBuffer();
    buf.writeln(report.isAllMatched
        ? 'المصالحة الكاملة: كل الفحوص متوافقة — الدفتر والحالة متطابقان.'
        : 'انفصام قائم في ${report.mismatchCount} فحصاً — الأقسام أدناه:');
    buf.writeln();
    for (final c in report.checks) {
      buf.writeln('[${c.status.ar}] ${c.titleAr}');
      buf.writeln('   ${c.detailAr}');
    }
    _showReport(context, 'المصالحة', buf.toString(), csv: report.csv());
  }

  void _showCashCount(BuildContext context) {
    final registers = state.registers;
    if (registers.isEmpty) {
      _showReport(context, 'الجرد الفعلي', 'لا صناديق نشطة بعد — أنشئ '
          'صندوقاً من قسم الصناديق أولاً.');
      return;
    }
    String? registerId = registers.first.id;
    final countCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('جرد فعلي للصندوق',
              style: TextStyle(fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: registerId,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'الصندوق',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final r in registers)
                      DropdownMenuItem(
                        value: r.id,
                        child: Text('${r.name} (${r.currencyCode})',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => registerId = v,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: countCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'العدّ الفعلي (وحدة كاملة)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 6),
                const Text('يُقارن العدّ برصيد النظام: عجز يعني صرفاً '
                    'غير موثق وزيادة تعني إيراداً غير مسجّل.',
                    style: TextStyle(fontSize: 11)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final counted = int.tryParse(countCtrl.text.trim());
                if (registerId == null || counted == null || counted < 0) {
                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                      content: Text('اختر الصندوق وأدخل عدّاً صحيحاً')));
                  return;
                }
                Navigator.pop(ctx);
                final report = state.reconciliation.run(
                  asOf: DateTime.now().toUtc(),
                  countedRegisterId: registerId,
                  countedMinor: counted,
                );
                final check = report.checks
                    .lastWhere((c) => c.id.startsWith('cash-count-'));
                _showReport(
                  context,
                  'نتيجة الجرد الفعلي',
                  '${check.titleAr}\n'
                      'رصيد النظام: ${MoneyInput.format(check.ledgerMinor)}\n'
                      'العدّ الفعلي: ${MoneyInput.format(check.sourceMinor)}\n'
                      'الفرق: ${MoneyInput.format(check.differenceMinor)}\n\n'
                      '${check.detailAr}\n\n'
                      'مصالحة الدفتر الكاملة: '
                      '${report.isAllMatched ? "كل الفحوص متوافقة" : "${report.mismatchCount} انفصام"}',
                );
              },
              child: const Text('مصالحة'),
            ),
          ],
        ),
      ),
    );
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
      // Pull-to-refresh الموحد — السحب يعيد تحميل الملخصات الحية.
      child: RefreshIndicator(
        onRefresh: () => state.refresh(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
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
            // أثناء التحديث الحي: هياكل عظمية مكان الملخصات فلا فراغ
            // صامت ولا قفزة عند عودة القيم (7.2.0+76).
            if (state.refreshing) ...[
              const SkeletonCard(lines: 2),
              const SkeletonCard(lines: 2),
              const SkeletonCard(lines: 2),
            ] else ...[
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
            ],
            const SizedBox(height: 12),
            // الأقسام قابلة للتوسيع — بطاقات مطوية افتراضياً فلا كل
            // الأزرار دفعة واحدة، والضغط يفتح قسمه حصراً. تسميات تجارية
            // واضحة بلا ملاحظات مطوّرين.
            _ReportSection(
              title: 'القوائم المالية',
              icon: Icons.account_balance_wallet,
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
            const SizedBox(height: 10),
            _ReportSection(
              title: 'الربحية والمصالحة',
              icon: Icons.trending_up,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showItemProfitability(context),
                  icon: const Icon(Icons.trending_up, size: 18),
                  label: const Text('ربحية الأصناف'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showReconciliation(context),
                  icon: const Icon(Icons.fact_check, size: 18),
                  label: const Text('المصالحة'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showCashCount(context),
                  icon: const Icon(Icons.inventory, size: 18),
                  label: const Text('جرد فعلي'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _ReportSection(
              title: 'الضريبة والمراجعة',
              icon: Icons.balance,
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

/// قسم تقارير قابل للتوسيع — بطاقة مطوية بعنوان تجاري وأيقونة، والضغط
/// يفتح أزرار تقاريره فلا كل الأزرار معروضة دفعة واحدة على الشاشة.
class _ReportSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _ReportSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
          leading: Icon(icon, color: const Color(0xFF059669)),
          title: Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: children,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
