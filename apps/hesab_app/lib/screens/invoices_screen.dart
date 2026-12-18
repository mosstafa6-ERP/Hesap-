/// شاشة الفواتير — كل فواتير البيع بحالتها (مسددة/آجلة) مع الآجل المتبقي.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

class InvoicesScreen extends StatelessWidget {
  final AppState state;

  const InvoicesScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final invoices = state.invoices;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الفواتير', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text('عدد الفواتير: ${invoices.length}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            if (invoices.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.receipt_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text('لا فواتير بعد',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        'كل بيع من نقطة البيع يولّد فاتورة مرقّمة هنا.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              ...invoices.map(
                (i) => Card(
                  child: ListTile(
                    leading: Icon(
                      i.status == SalesInvoiceStatus.paid
                          ? Icons.check_circle
                          : Icons.schedule,
                      color: i.status == SalesInvoiceStatus.paid
                          ? Colors.green
                          : Colors.orange,
                    ),
                    title: Text('${i.id} — ${MoneyInput.format(i.totalMinor)} ${i.currencyCode}'),
                    subtitle: Text(
                      'العميل: ${i.customerId ?? "بيع نقدي"} • '
                      '${i.status == SalesInvoiceStatus.paid ? "مسددة كاملة" : "آجلة — متبقي ${MoneyInput.format(i.remainingMinor)}"}',
                    ),
                    trailing: Text('${i.lines.length} أسطر'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
