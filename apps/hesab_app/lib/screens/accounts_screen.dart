/// شاشة الحسابات — قيود اليومية المزدوجة بسلسلة الهاش + الإقفال المالي
/// (T21): ملخص الفترة وإقفالها وإعادة فتحها.
///
/// توحيد الميزات 6.2.0+59: الإقفال المالي ملموس من هذه الشاشة حصراً —
/// تصفية النتيجة بقيد متوازن واحد وقفل الفترة ومنع أي قيد لاحق عليها.
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

class AccountsScreen extends StatefulWidget {
  final AppState state;

  const AccountsScreen({super.key, required this.state});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  final _periodCtrl = TextEditingController();
  String _feedback = '';

  @override
  void dispose() {
    _periodCtrl.dispose();
    super.dispose();
  }

  void _run(String opName, String Function() body) {
    final result = widget.state.runOp(opName, body);
    setState(() => _feedback = result.message);
    if (!result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(result.message),
            backgroundColor: Colors.red.shade700),
      );
    }
  }

  String? _periodKey() {
    final t = _periodCtrl.text.trim();
    if (t.length == 7 && t[4] == '-') return t;
    return null;
  }

  // ── ملخص الفترة (قراءة) ──

  void _summarize() {
    final key = _periodKey();
    if (key == null) {
      setState(() => _feedback = 'أدخل مفتاح الفترة بصيغة YYYY-MM مثل 2026-12');
      return;
    }
    try {
      final s = widget.state.close.summarize(key);
      final revenue = s.revenueByAccount.entries
          .map((e) => '${e.key}: ${MoneyInput.format(e.value)}')
          .join(' • ');
      final expense = s.expenseByAccount.entries
          .map((e) => '${e.key}: ${MoneyInput.format(e.value)}')
          .join(' • ');
      showDialog<void>(
        context: context,
        builder: (ctx) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text('ملخص الفترة $key', style: const TextStyle(fontSize: 16)),
            content: Text(
              'الإيرادات: ${MoneyInput.format(s.revenueMinor)} ل.س\n'
              '${revenue.isEmpty ? '(لا إيرادات)' : revenue}\n\n'
              'المصروفات: ${MoneyInput.format(s.expenseMinor)} ل.س\n'
              '${expense.isEmpty ? '(لا مصروفات)' : expense}\n\n'
              'النتيجة الصافية: ${MoneyInput.format(s.netMinor)} ل.س',
              style: const TextStyle(fontSize: 12),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      setState(() => _feedback = e.toString());
    }
  }

  // ── إقفال الفترة بقيد متوازن ──

  void _closePeriod() {
    final key = _periodKey();
    if (key == null) {
      setState(() => _feedback = 'أدخل مفتاح الفترة بصيغة YYYY-MM مثل 2026-12');
      return;
    }
    _run('period-close', () {
      final run = widget.state.close.closePeriod(
        session: widget.state.session,
        periodKey: key,
        at: DateTime.now().toUtc(),
      );
      return 'أُقفلت الفترة $key بقيد متوازن ${run.entryId} — '
          'النتيجة ${MoneyInput.format(run.netMinor)} ل.س';
    });
  }

  // ── إعادة فتح الفترة المقفلة ──

  void _reopenPeriod() {
    final key = _periodKey();
    if (key == null) {
      setState(() => _feedback = 'أدخل مفتاح الفترة بصيغة YYYY-MM مثل 2026-12');
      return;
    }
    _run('period-reopen', () {
      widget.state.close.reopenPeriod(
        session: widget.state.session,
        periodKey: key,
        at: DateTime.now().toUtc(),
      );
      return 'أُعيد فتح الفترة $key — الحركة الجديدة تُصفّى من جديد عند الإقفال';
    });
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.state.journalEntries;
    final chainOk = widget.state.db.audit.verify();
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
            // بطاقة الإقفال المالي (T21) — تصفية النتيجة وقفل الفترة.
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('الإقفال المالي للفترة',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _periodCtrl,
                      decoration: const InputDecoration(
                        labelText: 'مفتاح الفترة (YYYY-MM مثل 2026-12)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _summarize,
                          child: const Text('ملخص الفترة'),
                        ),
                        FilledButton(
                          onPressed: _closePeriod,
                          child: const Text('إقفال الفترة'),
                        ),
                        OutlinedButton(
                          onPressed: _reopenPeriod,
                          child: const Text('إعادة الفتح'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text('الإقفال يصفي الإيرادات والمصروفات بقيد '
                        'متوازن واحد ويقفل الفترة — المدير والمحاسب حصراً.',
                        style: TextStyle(fontSize: 11)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (_feedback.isNotEmpty) Text(_feedback, style: const TextStyle(fontSize: 12)),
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
