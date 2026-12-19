/// شاشة الفواتير — كل فواتير البيع بحالتها (مسددة/آجلة) مع الآجل المتبقي،
/// وزر تحصيل الفاتورة الآجلة من الصندوق — إكمال دورة الآجل:
/// بيع آجل (نقطة البيع) ← تحصيل لاحق (هنا) ← ذمة العميل تُغلق بالكامل.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

/// نافذة تحصيل فاتورة آجلة — اختيار صندوق التحصيل وتنفيذ السداد.
///
/// الترتيب الداخلي للخدمة (paySalesInvoice): فحص الحالة ← فحص صندوق نشط
/// ← فحص رصيد ← تحصيل ← قيود الإغلاق ← تحديث الفاتورة — والرفض عربي
/// من طبقة الخدمة داخل runOp (لا شاشة حمراء ولا تعديل ناقص).
void _showSettleDialog(BuildContext context, AppState state, SalesInvoiceState inv) {
  final registers = state.registers;
  showDialog<void>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text('تحصيل الفاتورة الآجلة ${inv.id}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('المتبقي: ${MoneyInput.format(inv.remainingMinor)} ${inv.currencyCode}'),
            Text('العميل: ${inv.customerId ?? "—"}'),
            const SizedBox(height: 8),
            if (registers.isEmpty)
              const Text('لا صناديق نشطة — أنشئ صندوقاً أولاً.',
                  style: TextStyle(color: Colors.red))
            else
              ...registers.map(
                (r) => ListTile(
                  dense: true,
                  leading: Icon(
                    r.currencyCode == 'USD' ? Icons.attach_money : Icons.payments,
                    color: Colors.blue.shade700,
                  ),
                  title: Text('${r.name} (${r.currencyCode})'),
                  subtitle: Text('الرصيد: ${MoneyInput.format(r.balanceMinor)}'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    final result = state.runOp('settle-credit-invoice', () {
                      final paid = state.sales.paySalesInvoice(
                        session: state.session,
                        invoiceId: inv.id,
                        registerId: r.id,
                        at: DateTime.now().toUtc(),
                      );
                      return 'حُصّلت ${paid.id} كاملة — رصيد '
                          '${r.name}: ${MoneyInput.format(state.db.cashRegisters[r.id]!.balanceMinor)}';
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(result.message),
                        backgroundColor:
                            result.ok ? Colors.green.shade700 : Colors.red.shade700,
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
        ],
      ),
    ),
  );
}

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
                    trailing: i.status == SalesInvoiceStatus.credit
                        ? FilledButton.icon(
                            key: ValueKey('settle-${i.id}'),
                            onPressed: () =>
                                _showSettleDialog(context, state, i),
                            icon: const Icon(Icons.payments, size: 18),
                            label: const Text('تحصيل'),
                          )
                        : Text('${i.lines.length} أسطر'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
