/// شاشة الحسابات — قيود اليومية المزدوجة بسلسلة الهاش + الإقفال المالي:
/// ملخص الفترة وإقفالها وإعادة فتحها — بواجهة 2026 بتبويبات واضحة
/// (القيود اليومية | إقفال الفترة | ميزان المراجعة) ونوافذ منبثقة.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';

import '../app_state.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_ui.dart';
import '../widgets/document_details_sheet.dart';
import '../widgets/skeleton.dart';

class AccountsScreen extends StatefulWidget {
  final AppState state;

  const AccountsScreen({super.key, required this.state});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  final _periodCtrl = TextEditingController();

  @override
  void dispose() {
    _periodCtrl.dispose();
    super.dispose();
  }

  /// التغذية الراجعة الموحدة — SnackBar أخضر للنجاح وأحمر للرفض.
  void _run(String opName, String Function() body) {
    final result = widget.state.runOp(opName, body);
    if (mounted) {
      showSnack(context, result.message, ok: result.ok);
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
      showSnack(context, 'أدخل مفتاح الفترة بصيغة YYYY-MM مثل 2026-12',
          ok: false);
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
      AppSheet.show<void>(
        context,
        title: 'ملخص الفترة $key',
        initialHeight: 0.6,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'الإيرادات: ${MoneyInput.format(s.revenueMinor)} ل.س\n'
              '${revenue.isEmpty ? '(لا إيرادات)' : revenue}\n\n'
              'المصروفات: ${MoneyInput.format(s.expenseMinor)} ل.س\n'
              '${expense.isEmpty ? '(لا مصروفات)' : expense}\n\n'
              'النتيجة الصافية: ${MoneyInput.format(s.netMinor)} ل.س',
              style: const TextStyle(fontSize: 12, height: 1.6),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      showSnack(context, '$e', ok: false);
    }
  }

  // ── إقفال الفترة بقيد متوازن — تأكيد صريح قبل الكتابة (7.3.0+77) ──

  Future<void> _closePeriod() async {
    final key = _periodKey();
    if (key == null) {
      showSnack(context, 'أدخل مفتاح الفترة بصيغة YYYY-MM مثل 2026-12',
          ok: false);
      return;
    }
    // العملية حرَجة: حوار التأكيد الموحد أولاً — الإلغاء لا يكتب شيئاً.
    final ok = await AppConfirmDialog.show(
      context,
      title: 'إقفال الفترة $key',
      message: 'سيُرحَّل قيد إقفال متوازن يصفّي إيرادات ومصروفات الفترة '
          '$key، وتُمنع أي كتابة مستقبلية عليها.',
      details: 'الأثر: قيد إقفال واحد متوازن + قفل الفترة. إعادة الفتح '
          'تبقى متاحة للمدير من التبويب نفسه.',
      confirmLabel: 'إقفال الفترة',
      danger: true,
    );
    if (!ok) return;
    if (!mounted) return;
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
      showSnack(context, 'أدخل مفتاح الفترة بصيغة YYYY-MM مثل 2026-12',
          ok: false);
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

  /// نافذة تفاصيل القيد — بنوده مدين/دائن في نافذة قابلة للتمرير.
  void _openEntryDetails(JournalEntry e) {
    AppSheet.show<void>(
      context,
      title: 'القيد ${e.docType} — ${e.docId}',
      initialHeight: 0.6,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'التاريخ: ${e.at.toLocal().toString().substring(0, 19)}',
            style: const TextStyle(fontSize: 12),
          ),
          const Divider(height: 14),
          for (final line in e.lines)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_tree, size: 18),
              title: Text(line.account,
                  style: const TextStyle(fontSize: 13)),
              subtitle: Text(
                'مدين ${MoneyInput.format(line.debitMinor)} • '
                'دائن ${MoneyInput.format(line.creditMinor)}',
                style: const TextStyle(fontSize: 11),
              ),
            ),
          const SizedBox(height: 8),
          // زر «المستند الأصلي» — القفز من القيد إلى مستند صاحبه (7.1.0):
          // يفتح تفاصيل المستند الموحدة بصاحب القيد (فاتورة/سند/صندوق).
          OutlinedButton.icon(
            key: const ValueKey('original-doc-btn'),
            onPressed: () => openDocDetails(context, widget.state, e.docId),
            icon: const Icon(Icons.description_outlined, size: 16),
            label: const Text('المستند الأصلي'),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }

  // ── الواجهة ──

  @override
  Widget build(BuildContext context) {
    final entries = widget.state.journalEntries;
    final chainOk = widget.state.db.audit.verify();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 3,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          // ترويسة عادية بالشارة + TabBar مباشرة في عمود الجسم — بلا
          // PreferredSize بلا تخمين ارتفاع (صفر Overflow على كل المقاسات).
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('الحسابات وقيود اليومية',
                            style: Theme.of(context).textTheme.titleMedium),
                      ),
                      // شارة سلامة سلسلة التدقيق — مؤشر صغير والنقر يفتح
                      // تفاصيل سجل التدقيق.
                      InkWell(
                        key: const ValueKey('audit-chain-badge'),
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _openAuditLog(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: chainOk
                                ? Colors.green.shade50
                                : Colors.red.shade50,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                chainOk ? Icons.verified : Icons.gpp_bad,
                                size: 16,
                                color:
                                    chainOk ? Colors.green : Colors.red,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                chainOk ? 'سليمة' : 'مخترقة',
                                style: TextStyle(
                                  fontSize: 11,
                                  color:
                                      chainOk ? Colors.green : Colors.red,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: 'القيود اليومية', icon: Icon(Icons.receipt_long, size: 18)),
                    Tab(text: 'إقفال الفترة', icon: Icon(Icons.lock_clock, size: 18)),
                    Tab(text: 'ميزان المراجعة', icon: Icon(Icons.balance, size: 18)),
                  ],
                ),
                Expanded(
                  // Pull-to-refresh الموحد + هياكل عظمية أثناء التحديث.
                  child: SkeletonOverlay(
                    refreshing: widget.state.refreshing,
                    child: RefreshIndicator(
                      onRefresh: () => widget.state.refresh(),
                      child: TabBarView(
                        children: [
                          _buildEntriesTab(entries),
                          _buildPeriodTab(),
                          _buildTrialBalanceTab(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// تبويب القيود اليومية — عرض مبسط (المستند، التاريخ، مدين/دائن،
  /// الحالة) والنقر يفتح نافذة بنود القيد.
  Widget _buildEntriesTab(List<JournalEntry> entries) {
    return entries.isEmpty
        ? AppEmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'لا قيود بعد',
            subtitle: 'كل عملية بيع أو شراء أو سند تُنشئ قيدها المزدوج تلقائياً هنا.',
          )
        : ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final e = entries[index];
              final debit = e.lines.fold<int>(0, (a, l) => a + l.debitMinor);
              final credit =
                  e.lines.fold<int>(0, (a, l) => a + l.creditMinor);
              final balanced = debit == credit;
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 3),
                child: InkWell(
                  key: ValueKey('entry-${e.docId}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _openEntryDetails(e),
                  child: ListTile(
                    leading: Icon(
                      balanced ? Icons.check_circle_outline : Icons.error_outline,
                      color: balanced ? Colors.green : Colors.red,
                      size: 22,
                    ),
                    title: Text('${e.docType} — ${e.docId}',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                    subtitle: Text(
                      '${e.at.toLocal().toString().substring(0, 16)} • '
                      '${e.lines.length} بنود • مدين ${MoneyInput.format(debit)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: const Icon(Icons.chevron_left),
                  ),
                ),
              );
            },
          );
  }

  /// تبويب إقفال الفترة — حقل YYYY-MM + ملخص + إقفال/إعادة فتح
  /// (المدير/المحاسب حصراً — الرفض من طبقة الخدمة).
  Widget _buildPeriodTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                  const Text(
                    'الإقفال يصفي الإيرادات والمصروفات بقيد متوازن واحد '
                    'ويقفل الفترة — المدير والمحاسب حصراً.',
                    style: TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// تبويب ميزان المراجعة — قراءة حصراً من القيود الحية مع التوازن
  /// الإجمالي والنقر على أي حساب يفتح قيوده.
  Widget _buildTrialBalanceTab() {
    final tb = TrialBalance.of(widget.state.journalEntries);
    final accounts = tb.byAccount.keys.toList()..sort();
    final totalDebit = tb.totalDebitMinor;
    final totalCredit = tb.totalCreditMinor;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
      children: [
        Card(
          color: totalDebit == totalCredit
              ? Colors.green.shade50
              : Colors.red.shade50,
          child: ListTile(
            leading: Icon(
              totalDebit == totalCredit
                  ? Icons.verified
                  : Icons.gpp_bad,
              color: totalDebit == totalCredit ? Colors.green : Colors.red,
            ),
            title: const Text('توازن الميزان'),
            subtitle: Text(
              'مدين ${MoneyInput.format(totalDebit)} • دائن ${MoneyInput.format(totalCredit)}',
            ),
          ),
        ),
        if (accounts.isEmpty)
          AppEmptyState(
            icon: Icons.account_balance_outlined,
            title: 'لا حسابات بعد',
            subtitle: 'أول عملية مالية تبني الميزان.',
          ),
        for (final account in accounts)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 2),
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.account_balance_wallet, size: 18),
              title: Text(account,
                  style: const TextStyle(fontSize: 12)),
              trailing: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  MoneyInput.format(tb.byAccount[account]!.signedMinor),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// سجل التدقيق — نافذة قابلة للتمرير بكل صفوف السلسلة.
  void _openAuditLog() {
    final rows = widget.state.db.audit.rows;
    final buf = StringBuffer();
    for (final row in rows) {
      buf.writeln('#${row.seq} ${row.actor} — ${row.action} (${row.docRef})');
    }
    if (rows.isEmpty) buf.writeln('لا صفوف بعد.');
    AppSheet.show<void>(
      context,
      title: 'سجل التدقيق — سلسلة الهاش',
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
              buf.toString(),
              style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }
}
