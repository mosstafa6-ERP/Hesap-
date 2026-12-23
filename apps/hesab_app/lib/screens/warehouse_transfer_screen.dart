/// شاشة التحويلات والباركود — تحويل كمية بين مستودعات بالمسح أو بالمعرّف،
/// مع تقرير الأرصدة المشتقة لكل مستودع.
library;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../widgets/skeleton.dart';

class WarehouseTransferScreen extends StatefulWidget {
  final AppState state;

  const WarehouseTransferScreen({super.key, required this.state});

  @override
  State<WarehouseTransferScreen> createState() => _WarehouseTransferScreenState();
}

class _WarehouseTransferScreenState extends State<WarehouseTransferScreen> {
  final _barcodeCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  int _fromWh = 1;
  int _toWh = 2;
  String _feedback = '';

  @override
  void dispose() {
    _barcodeCtrl.dispose();
    _itemCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  void _transfer({required bool byBarcode}) {
    setState(() => _feedback = '');
    final result = widget.state.runOp('warehouse-transfer', () {
      final qty = int.tryParse(_qtyCtrl.text.trim());
      if (qty == null || qty <= 0) throw ArgumentError('الكمية رقم صحيح موجب');
      if (byBarcode) {
        final barcode = _barcodeCtrl.text.trim();
        if (barcode.isEmpty) throw ArgumentError('امسح الباركود أو أدخله');
        final t = widget.state.transfers.transferByBarcode(
          session: widget.state.session,
          barcode: barcode,
          qty: qty,
          branchId: 1,
          fromWarehouseId: _fromWh,
          toWarehouseId: _toWh,
          at: DateTime.now().toUtc(),
        );
        return 'تم التحويل بالمسح: ${t.id} — ${t.qty}× ${t.itemId} إلى مستودع $_toWh';
      } else {
        final itemId = _itemCtrl.text.trim();
        if (itemId.isEmpty) throw ArgumentError('معرّف الصنف إلزامي');
        final t = widget.state.transfers.transferStock(
          session: widget.state.session,
          itemId: itemId,
          qty: qty,
          branchId: 1,
          fromWarehouseId: _fromWh,
          toWarehouseId: _toWh,
          at: DateTime.now().toUtc(),
        );
        return 'تم التحويل: ${t.id} — ${t.qty}× ${t.itemId} بسعر ${MoneyInput.format(t.unitCostMinor)}';
      }
    });
    setState(() => _feedback = result.message);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.ok ? Colors.green.shade700 : Colors.red.shade700,
      ),
    );
  }

  void _registerBarcode() {
    final result = widget.state.runOp('register-barcode', () {
      final itemId = _itemCtrl.text.trim();
      final barcode = _barcodeCtrl.text.trim();
      if (itemId.isEmpty || barcode.isEmpty) {
        throw ArgumentError('الباركود ومعرّف الصنف إلزاميان للتسجيل');
      }
      widget.state.transfers.registerBarcode(
        session: widget.state.session,
        barcode: barcode,
        itemId: itemId,
        at: DateTime.now().toUtc(),
      );
      return 'سُجل الباركود «$barcode» للصنف «$itemId»';
    });
    setState(() => _feedback = result.message);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.ok ? Colors.green.shade700 : Colors.red.shade700,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final transfers = widget.state.transfers;
    return Directionality(
      textDirection: TextDirection.rtl,
      // Pull-to-refresh الموحد + هياكل عظمية أثناء التحديث الحي.
      child: RefreshIndicator(
        onRefresh: () => widget.state.refresh(),
        child: SkeletonOverlay(
          refreshing: widget.state.refreshing,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('التحويلات والباركود', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    _TransferFields(
                      barcodeCtrl: _barcodeCtrl,
                      itemCtrl: _itemCtrl,
                      qtyCtrl: _qtyCtrl,
                    ),
                    const SizedBox(height: 12),
                    _WarehousePickers(
                      fromWh: _fromWh,
                      toWh: _toWh,
                      onFromChanged: (v) => setState(() => _fromWh = v ?? 1),
                      onToChanged: (v) => setState(() => _toWh = v ?? 2),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _transfer(byBarcode: true),
                          icon: const Icon(Icons.qr_code),
                          label: const Text('تحويل بالمسح'),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => _transfer(byBarcode: false),
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('تحويل بالمعرّف'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _registerBarcode,
                          icon: const Icon(Icons.bookmark_add),
                          label: const Text('تسجيل باركود للصنف'),
                        ),
                      ],
                    ),
                    if (_feedback.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(_feedback),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('الأرصدة المشتقة لكل مستودع (من الحركات)', style: Theme.of(context).textTheme.titleMedium),
            ...widget.state.items.map(
              (item) {
                final byWh = transfers.stockByWarehouse(item.id);
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.inventory_2),
                    title: Text('${item.id} — ${item.name}'),
                    subtitle: Text(
                      byWh.isEmpty
                          ? 'لا حركات'
                          : byWh.entries.map((e) => 'مستودع ${e.key}: ${e.value}').join(' • '),
                    ),
                    trailing: Text('الإجمالي: ${item.qty}'),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Text('سجل التحويلات', style: Theme.of(context).textTheme.titleMedium),
            ...widget.state.transferLog.take(10).map(
                  (t) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.local_shipping),
                    title: Text('${t.qty}× ${t.itemId}: مستودع ${t.fromWarehouseId} → مستودع ${t.toWarehouseId}'),
                    subtitle: Text('${t.id} • ${t.barcode ?? "بدون مسح"} • بواسطة ${t.transferredBy}'),
                  ),
                ),
          ],
        ),
        ),
        ),
      ),
    );
  }
}

/// حقول الباركود والصنف والكمية — صف واحد على العريض، ثلاثة حقول متراصة
/// عمودياً على الهاتف فلا تصغر أعرض حقل عن حد يكسر النص حرفاً حرفاً.
class _TransferFields extends StatelessWidget {
  final TextEditingController barcodeCtrl;
  final TextEditingController itemCtrl;
  final TextEditingController qtyCtrl;

  const _TransferFields({
    required this.barcodeCtrl,
    required this.itemCtrl,
    required this.qtyCtrl,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 700;
        if (!narrow) {
          return Row(
            children: [
              Expanded(child: _barcodeField()),
              const SizedBox(width: 8),
              Expanded(child: _itemField()),
              const SizedBox(width: 8),
              Expanded(child: _qtyField()),
            ],
          );
        }
        return Column(
          children: [
            _barcodeField(),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _itemField()),
                const SizedBox(width: 8),
                Expanded(child: _qtyField()),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _barcodeField() => TextField(
        controller: barcodeCtrl,
        decoration: const InputDecoration(
          labelText: 'الباركود (مثال BC-100)',
          border: OutlineInputBorder(),
          icon: Icon(Icons.qr_code_scanner),
        ),
      );

  Widget _itemField() => TextField(
        controller: itemCtrl,
        decoration: const InputDecoration(
          labelText: 'أو معرّف الصنف (IT-1)',
          border: OutlineInputBorder(),
        ),
      );

  Widget _qtyField() => TextField(
        controller: qtyCtrl,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(
          labelText: 'الكمية',
          border: OutlineInputBorder(),
        ),
      );
}

/// منتقيا المستودعين — بجانب بعضهما مع سهم على العريض، ومتراكبان عمودياً
/// مع سهم نازل على الهاتف.
class _WarehousePickers extends StatelessWidget {
  final int fromWh;
  final int toWh;
  final ValueChanged<int?> onFromChanged;
  final ValueChanged<int?> onToChanged;

  const _WarehousePickers({
    required this.fromWh,
    required this.toWh,
    required this.onFromChanged,
    required this.onToChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 700;
        final from = DropdownButtonFormField<int>(
          value: fromWh,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'من مستودع',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 1, child: Text('المستودع 1')),
            DropdownMenuItem(value: 2, child: Text('المستودع 2')),
            DropdownMenuItem(value: 3, child: Text('المستودع 3')),
          ],
          onChanged: onFromChanged,
        );
        final to = DropdownButtonFormField<int>(
          value: toWh,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'إلى مستودع',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 1, child: Text('المستودع 1')),
            DropdownMenuItem(value: 2, child: Text('المستودع 2')),
            DropdownMenuItem(value: 3, child: Text('المستودع 3')),
          ],
          onChanged: onToChanged,
        );
        if (!narrow) {
          return Row(
            children: [
              Expanded(child: from),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.arrow_back),
              ),
              Expanded(child: to),
            ],
          );
        }
        return Column(
          children: [
            from,
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Icon(Icons.arrow_downward),
            ),
            to,
          ],
        );
      },
    );
  }
}
