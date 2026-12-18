/// شاشة العملاء — كشف حساب وأعمار وحدود ائتمان.
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

class CustomersScreen extends StatefulWidget {
  final AppState state;

  const CustomersScreen({super.key, required this.state});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  String _feedback = '';

  void _showFeedback(String message, {bool ok = true}) {
    setState(() => _feedback = message);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
      );
    }
  }

  void _openAddDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final limitCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة عميل'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم العميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'الهاتف (اختياري)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: limitCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'حد الائتمان (ل.س — صفر = بلا آجل)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                final result = widget.state.runOp('customer-add', () {
                  final limit = MoneyInput.parseToMinor(limitCtrl.text) ?? 0;
                  final c = widget.state.customersService.createCustomer(
                    session: widget.state.session,
                    actor: widget.state.session.userId,
                    name: nameCtrl.text.trim(),
                    currency: 'SYP',
                    creditLimitMinor: limit,
                    phone: phoneCtrl.text.trim().isEmpty
                        ? null
                        : phoneCtrl.text.trim(),
                  );
                  return 'أُضيف العميل «${c.name}» (${c.id})';
                });
                Navigator.of(ctx).pop();
                _showFeedback(result.message, ok: result.ok);
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final customers = widget.state.customers;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('العملاء', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _openAddDialog,
              icon: const Icon(Icons.person_add, size: 18),
              label: const Text('إضافة عميل'),
            ),
            const SizedBox(height: 8),
            if (_feedback.isNotEmpty) Text(_feedback, style: const TextStyle(fontSize: 12)),
            if (customers.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.groups_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text('لا عملاء مسجلين بعد',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        'أضف عملاءك لتشتري آجلاً وتُطابق كشوفهم وأعمار ديونهم.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              ...customers.map(
                (c) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: Text('${c.name} (${c.id})'),
                    subtitle: Text(
                      'هاتف: ${c.phone ?? "—"} • حد الائتمان: '
                      '${MoneyInput.format(c.creditLimitMinor)} ${c.currency}',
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
