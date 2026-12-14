/// شاشة نقطة البيع — بيع نقدي بحقول الصنف والكمية والسعر واختيار الصندوق.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

class PosScreen extends StatefulWidget {
  final AppState state;

  const PosScreen({super.key, required this.state});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _itemCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _priceCtrl = TextEditingController();
  String _registerId = 'R-SYP';
  String _feedback = '';

  @override
  void dispose() {
    _itemCtrl.dispose();
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  void _sell() {
    setState(() => _feedback = '');
    final result = widget.state.runOp('pos-sell', () {
      final qty = int.tryParse(_qtyCtrl.text.trim());
      if (qty == null || qty <= 0) throw ArgumentError('الكمية رقم صحيح موجب');
      final priceMinor = MoneyInput.parseToMinor(_priceCtrl.text);
      if (priceMinor == null) throw ArgumentError('السعر إلزامي');
      final invoice = widget.state.sales.sellCash(
        session: widget.state.session,
        items: [(itemId: _itemCtrl.text.trim(), qty: qty, unitPriceMinor: priceMinor)],
        registerId: _registerId,
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      return 'تم البيع: ${invoice.id} بمبلغ ${MoneyInput.format(invoice.totalMinor)}';
    });
    setState(() => _feedback = result.message);
    if (!result.ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message), backgroundColor: Colors.red.shade700),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final register = widget.state.db.cashRegisters[_registerId];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('نقطة البيع', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _registerId,
                    decoration: const InputDecoration(
                      labelText: 'صندوق التحصيل',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final r in widget.state.registers)
                        DropdownMenuItem(
                          value: r.id,
                          child: Text('${r.name} (${r.currencyCode}) — رصيد ${MoneyInput.format(r.balanceMinor)}'),
                        ),
                    ],
                    onChanged: (v) => setState(() => _registerId = v ?? _registerId),
                  ),
                ),
                const SizedBox(width: 12),
                Chip(
                  label: Text(
                    register == null ? '' : 'الرصيد: ${MoneyInput.format(register.balanceMinor)}',
                  ),
                  backgroundColor: Colors.blue.shade50,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _itemCtrl,
                    decoration: const InputDecoration(
                      labelText: 'معرّف الصنف (مثال IT-1)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'الكمية',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'سعر الوحدة (مثال 150.25)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _sell,
                icon: const Icon(Icons.shopping_cart_checkout),
                label: const Text('تنفيذ البيع وتحصيل الصندوق', style: TextStyle(fontSize: 16)),
              ),
            ),
            if (_feedback.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                _feedback,
                style: TextStyle(
                  color: _feedback.startsWith('تم') ? Colors.green.shade700 : Colors.red.shade700,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Text('فواتير اليوم', style: Theme.of(context).textTheme.titleMedium),
            ...widget.state.invoices.map(
              (i) => Card(
                child: ListTile(
                  leading: const Icon(Icons.receipt),
                  title: Text('${i.id} — ${MoneyInput.format(i.totalMinor)} ${i.currencyCode}'),
                  subtitle: Text('صندوق: ${i.registerId ?? "آجل"} • ${i.status == SalesInvoiceStatus.paid ? "مسددة" : "آجلة"}'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
