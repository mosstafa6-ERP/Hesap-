/// شاشة الحسابات — قيود اليومية المزدوجة بسلسلة الهاش (المصدر الواحد).
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

class AccountsScreen extends StatelessWidget {
  final AppState state;

  const AccountsScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final entries = state.journalEntries;
    final chainOk = state.db.audit.verify();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الحسابات وقيود اليومية',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 6),
            Card(
              color: chainOk ? Colors.green.shade50 : Colors.red.shade50,
              child: ListTile(
                leading: Icon(
                  chainOk ? Icons.verified : Icons.gpp_bad,
                  color: chainOk ? Colors.green : Colors.red,
                ),
                title: const Text('سلامة سلسلة هاش التدقيق'),
                trailing: Text(chainOk ? 'سليمة' : 'مخترقة'),
              ),
            ),
            const SizedBox(height: 8),
            Text('آخر القيود (${entries.length})',
                style: Theme.of(context).textTheme.titleMedium),
            if (entries.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.receipt_long_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text('لا قيود بعد',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        'كل عملية بيع أو شراء أو سند تُنشئ قيدها المزدوج تلقائياً هنا.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              ...entries.take(20).map(
                    (e) => Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e.docType} — ${e.docId}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            for (final line in e.lines)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 1),
                                child: Text(
                                  '${line.account}: مدين '
                                  '${MoneyInput.format(line.debitMinor)} • '
                                  'دائن ${MoneyInput.format(line.creditMinor)}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}
