/// شاشة الموردون — أوامر الشراء وفواتير الموردين وسندات الاستلام وتقييمهم.
///
/// توحيد الميزات 6.2.0+59: تقييم الموردين ملموس من هذه الشاشة —
/// الإجمالي المفوتر والمسدد والمتأخر وعدد الفواتير لكل مورد حي.
/// واجهة 2026: بطاقة كل مورد برصيده، والنقر يفتح ملف المورد
/// (كشف حساب، أوامر، فواتير) في نافذة قابلة للتمرير.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_ui.dart';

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
    AppSheet.show<void>(
      context,
      title: 'تقييم الموردين',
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
              buffer.toString(),
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// ملف المورد — كشف حسابه وأوامره وفواتيره في نافذة واحدة، والتقييم
  /// يظهر حصراً عند وجود فواتير فعلية (لا صفوف فارغة مزيفة).
  void _openSupplierProfile(BuildContext context, String supplierId) {
    final orders = state.purchaseOrders
        .where((o) => o.supplierId == supplierId)
        .toList();
    final invoices = state.supplierInvoices
        .where((i) => i.supplierId == supplierId)
        .toList();
    final evaluations = state.customerSupplierService.supplierEvaluations(
      session: state.session,
    );
    final evaluation = evaluations
        .where((r) => r.supplierId == supplierId)
        .firstOrNull;
    AppSheet.show<void>(
      context,
      title: 'ملف المورد — $supplierId',
      initialHeight: 0.75,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (evaluation != null) ...[
            Text(
              'مفوتر: ${MoneyInput.format(evaluation.invoicedTotalMinor)} • '
              'مسدد: ${MoneyInput.format(evaluation.paidTotalMinor)} • '
              'متأخر: ${MoneyInput.format(evaluation.outstandingMinor)} • '
              'فواتير: ${evaluation.invoiceCount}',
              style: const TextStyle(fontSize: 12, height: 1.6),
            ),
            const Divider(height: 16),
          ],
          Text('أوامر الشراء (${orders.length}):',
              style: const TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 13)),
          if (orders.isEmpty)
            const Text('لا أوامر شراء لهذا المورد بعد.',
                style: TextStyle(fontSize: 12)),
          for (final o in orders)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.local_shipping, size: 18),
              title: Text('${o.id} — ${MoneyInput.format(o.totalMinor)} '
                  '${o.currencyCode}'),
            ),
          const SizedBox(height: 8),
          Text('فواتير المورد (${invoices.length}):',
              style: const TextStyle(
                  fontWeight: FontWeight.bold, fontSize: 13)),
          if (invoices.isEmpty)
            const Text('لا فواتير لهذا المورد بعد.',
                style: TextStyle(fontSize: 12)),
          for (final i in invoices)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long, size: 18),
              title: Text('${i.id} — ${MoneyInput.format(i.totalMinor)} '
                  '${i.currencyCode}'),
              subtitle: Text(
                'الحالة: ${i.status == SupplierInvoiceStatus.paid ? "مسددة" : "غير مسددة"}',
                style: const TextStyle(fontSize: 11),
              ),
            ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final evaluations = state.customerSupplierService.supplierEvaluations(
      session: state.session,
    );
    // بطاقات الموردون من التقييم الحي، ومن غيره إن لم توجد فواتير بعد.
    final supplierIds = <String>{
      for (final r in evaluations) r.supplierId,
      for (final o in state.purchaseOrders) o.supplierId,
      for (final i in state.supplierInvoices) i.supplierId,
    }.toList()
      ..sort();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          children: [
            Text('الموردون', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'دورة الشراء الكاملة: أمر شراء ← استلام ← فاتورة مورد ← سداد '
              'بالمطابقة الثلاثية — تُدار من شاشة «المشتريات والمخزون»، '
              'واضغط على أي مورد لفتح ملفه.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                key: const ValueKey('suppliers-evaluations'),
                onPressed: () => _showEvaluations(context),
                icon: const Icon(Icons.rate_review, size: 18),
                label: const Text('تقييم الموردين'),
              ),
            ),
            const SizedBox(height: 8),
            if (supplierIds.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.business_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text('لا موردون بعد',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        'أنشئ أمر شراء من شاشة المشتريات وسيظهر المورد هنا '
                        'بملفه وأرصدته وفواتيره.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            for (final id in supplierIds)
              Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: InkWell(
                  key: ValueKey('supplier-card-$id'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _openSupplierProfile(context, id),
                  child: ListTile(
                    leading: const Icon(Icons.business_outlined),
                    title: Text('المورد $id',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text(
                      'أوامر: ${state.purchaseOrders.where((o) => o.supplierId == id).length}'
                      ' • فواتير: ${state.supplierInvoices.where((i) => i.supplierId == id).length}',
                    ),
                    trailing: const Icon(Icons.chevron_left),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
