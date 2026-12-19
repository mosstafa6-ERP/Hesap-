/// شاشة الموردون — أوامر الشراء وفواتير الموردين وسندات الاستلام وتقييمهم.
///
/// توحيد الميزات 6.2.0+59: تقييم الموردين (T14) ملموس من هذه الشاشة —
/// الإجمالي المفوتر والمسدد والمتأخر وعدد الفواتير لكل مورد حي.
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

class SuppliersScreen extends StatelessWidget {
  final AppState state;

  const SuppliersScreen({super.key, required this.state});

  void _showEvaluations(BuildContext context) {
    final rows =
        state.customerSupplierService.supplierEvaluations(
      session: state.session,
    );
    final buffer = StringBuffer();
    if (rows.isEmpty) {
      buffer.writeln('لا فواتير موردون بعد — التقييم يحتاج فواتير حقيقية.');
    }
    for (final r in rows) {
      buffer.writeln('المورد ${r.supplierId} — فواتير: ${r.invoiceCount}\n'
          '   مفوتر ${MoneyInput.format(r.invoicedTotalMinor)} • '
          'مسدد ${MoneyInput.format(r.paidTotalMinor)} • '
          'متأخر ${MoneyInput.format(r.outstandingMinor)}');
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تقييم الموردين', style: TextStyle(fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Text(buffer.toString(),
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final orders = state.purchaseOrders;
    final invoices = state.supplierInvoices;
    final receipts = state.goodsReceipts;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الموردون', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'دورة الشراء الكاملة: أمر شراء → استلام → فاتورة مورد → سداد '
              'بالمطابقة الثلاثية — تُدار من شاشة «المشتريات والمخزون».',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _showEvaluations(context),
              icon: const Icon(Icons.rate_review, size: 18),
              label: const Text('تقييم الموردين'),
            ),
            const SizedBox(height: 12),
            Text('أوامر الشراء (${orders.length})',
                style: Theme.of(context).textTheme.titleMedium),
            if (orders.isEmpty)
              const Text('لا أوامر شراء بعد.', style: TextStyle(fontSize: 12)),
            ...orders.take(10).map(
                  (o) => Card(
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.local_shipping, size: 20),
                      title: Text('${o.id}', style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ),
            const SizedBox(height: 12),
            Text('سندات الاستلام GRN (${receipts.length})',
                style: Theme.of(context).textTheme.titleMedium),
            if (receipts.isEmpty)
              const Text('لا سندات استلام بعد.', style: TextStyle(fontSize: 12)),
            ...receipts.take(10).map(
                  (g) => Card(
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.move_to_inbox, size: 20),
                      title: Text('${g.id}', style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ),
            const SizedBox(height: 12),
            Text('فواتير الموردين (${invoices.length})',
                style: Theme.of(context).textTheme.titleMedium),
            if (invoices.isEmpty)
              const Text('لا فواتير موردين بعد.', style: TextStyle(fontSize: 12)),
            ...invoices.take(10).map(
                  (i) => Card(
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.receipt_long, size: 20),
                      title: Text('${i.id}', style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
