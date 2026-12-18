/// شاشة التقارير — ملخصات حية من النواة: مبيعات/مشتريات/أرصدة/مخزون.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

class ReportsScreen extends StatelessWidget {
  final AppState state;

  const ReportsScreen({super.key, required this.state});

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
              'ملخصات حية من قاعدة البيانات الفعلية — ميزان مراجعة وقائمة '
              'دخل وأعمار ديون في بطاقات governance والنواة (feature9/16).',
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
