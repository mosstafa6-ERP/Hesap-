/// شاشة المشتريات والمخزون — دورة P2P كاملة على شريحة مراحل:
/// أمر شراء ← اعتماد ← استلام (تحديث WAC) ← فاتورة مورد ← سداد بالصندوق.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

class PurchasesScreen extends StatefulWidget {
  final AppState state;

  const PurchasesScreen({super.key, required this.state});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final _supplierCtrl = TextEditingController(text: 'SUP-1');
  final _itemCtrl = TextEditingController(text: 'IT-3');
  final _qtyCtrl = TextEditingController(text: '10');
  final _costCtrl = TextEditingController();
  String _currency = 'SYP';
  String _feedback = '';

  /// دور الصانع لكل أمر شراء أُنشئ من هذه الشاشة — لبوابة
  /// Maker-Checker «المُقرِّر لا يساوي الصانع»: من أنشأ بالدور X لا
  /// يعتمد بنفس الهوية، ويفتح الاعتماد بالتبديل إلى دور آخر.
  final Map<String, String> _makerRoleByPo = {};

  @override
  void dispose() {
    _supplierCtrl.dispose();
    _itemCtrl.dispose();
    _qtyCtrl.dispose();
    _costCtrl.dispose();
    super.dispose();
  }

  void _notify(({bool ok, String message}) result) {
    setState(() => _feedback = result.message);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.ok ? Colors.green.shade700 : Colors.red.shade700,
      ),
    );
  }

  void _createOrder() {
    final result = widget.state.runOp('create-po', () {
      final qty = int.tryParse(_qtyCtrl.text.trim());
      if (qty == null || qty <= 0) throw ArgumentError('الكمية رقم صحيح موجب');
      final costMinor = MoneyInput.parseToMinor(_costCtrl.text);
      if (costMinor == null) throw ArgumentError('تكلفة الوحدة إلزامية');
      final po = widget.state.purchases.createPurchaseOrder(
        session: widget.state.session,
        supplierId: _supplierCtrl.text.trim(),
        items: [(itemId: _itemCtrl.text.trim(), qty: qty, unitCostMinor: costMinor)],
        currencyCode: _currency,
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      // تسجيل دور الصانع — بوابة Maker-Checker عند الاعتماد.
      _makerRoleByPo[po.id] = widget.state.session.role.name;
      return 'أنشئ أمر الشراء ${po.id} بقيمة ${MoneyInput.format(po.totalMinor)} ${po.currencyCode}';
    });
    _notify(result);
  }

  void _approve(String poId) {
    _notify(widget.state.runOp('approve-po', () {
      // بوابة Maker-Checker — «المُقرِّر لا يساوي الصانع»: من أنشأ أمر
      // الشراء بهويته ودوره لا يعتمده بنفس الهوية، والتبديل إلى دور آخر
      // يفتح الاعتماد — والرفض برسالة عربية قبل لمس الخدمة.
      final po = widget.state.purchaseOrders.firstWhere((p) => p.id == poId);
      final makerKey =
          '${po.createdBy}@${_makerRoleByPo[po.id] ?? 'غير معروف'}';
      final approverKey =
          '${widget.state.session.userId}@${widget.state.session.role.name}';
      MakerChecker.requireApproverDifferentFromMaker(
        makerId: makerKey,
        approverId: approverKey,
        context: 'اعتماد أمر الشراء $poId',
      );
      widget.state.purchases.approvePurchaseOrder(
        session: widget.state.session,
        poId: poId,
        at: DateTime.now().toUtc(),
      );
      return 'اعتمد أمر الشراء $poId بواسطة $approverKey';
    }));
  }

  void _receive(String poId) {
    _notify(widget.state.runOp('receive-goods', () {
      final r = widget.state.purchases.receiveGoods(
        session: widget.state.session,
        poId: poId,
        at: DateTime.now().toUtc(),
      );
      return 'استلم ${r.grn.id} — المورد قيد الفوترة حتى إصدار الفاتورة';
    }));
  }

  void _invoice(String poId) {
    _notify(widget.state.runOp('supplier-invoice', () {
      final si = widget.state.purchases.createSupplierInvoice(
        session: widget.state.session,
        poId: poId,
        at: DateTime.now().toUtc(),
      );
      return 'أصدرت فاتورة المورد ${si.id} بمبلغ ${MoneyInput.format(si.totalMinor)} ${si.currencyCode} — ${_matchLabel(si)}';
    }));
  }

  void _pay(String invoiceId) {
    final registers = widget.state.registers;
    if (registers.isEmpty) return;
    _notify(widget.state.runOp('pay-supplier', () {
      final si = widget.state.purchases.paySupplierInvoice(
        session: widget.state.session,
        invoiceId: invoiceId,
        registerId: registers.first.id,
        at: DateTime.now().toUtc(),
      );
      return 'سُددت ${si.id} من ${registers.first.name}';
    }));
  }

  /// تسمية المطابقة الثلاثية للفاتورة — محسوبة من بيانات الأمر والاستلام
  /// الفعلية (بطاقة T9)، لا نص جامد.
  String _matchLabel(SupplierInvoiceState si) {
    final po = widget.state.purchaseOrders
        .where((p) => p.id == si.poId)
        .firstOrNull;
    final grn = widget.state.goodsReceipts
        .where((g) => g.id == si.grnId)
        .firstOrNull;
    if (po == null || grn == null) return 'المطابقة الثلاثية: متطابقة';
    final m = ThreeWayMatcher.match(
      po: po,
      grn: grn,
      declaredInvoiceTotalMinor: si.totalMinor,
    );
    return m.isBlocked
        ? 'المطابقة الثلاثية: محجوبة (${m.issues.length} فارق)'
        : 'المطابقة الثلاثية: متطابقة';
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('المشتريات والمخزون — دورة P2P', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Text('أمر شراء جديد', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 10),
                    _PurchaseFields(
                      supplierCtrl: _supplierCtrl,
                      itemCtrl: _itemCtrl,
                      qtyCtrl: _qtyCtrl,
                      costCtrl: _costCtrl,
                      currency: _currency,
                      onCurrencyChanged: (v) => setState(() => _currency = v ?? 'SYP'),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ElevatedButton.icon(
                        onPressed: _createOrder,
                        icon: const Icon(Icons.add_shopping_cart),
                        label: const Text('إنشاء أمر الشراء'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('الأوامر وحالتها', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            if (widget.state.purchaseOrders.isEmpty)
              Text('لا أوامر شراء بعد.', style: Theme.of(context).textTheme.bodySmall),
            for (final po in widget.state.purchaseOrders)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${po.id} — مورد ${po.supplierId}',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  '${MoneyInput.format(po.totalMinor)} ${po.currencyCode} • ${po.lines.length} أسطر',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          _StatusChip(status: po.status.name),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (po.status == PurchaseOrderStatus.draft)
                            ElevatedButton(
                              onPressed: () => _approve(po.id),
                              child: const Text('اعتماد'),
                            ),
                          if (po.status == PurchaseOrderStatus.approved)
                            ElevatedButton(
                              onPressed: () => _receive(po.id),
                              child: const Text('استلام البضاعة'),
                            ),
                          if (po.status == PurchaseOrderStatus.received)
                            ElevatedButton(
                              onPressed: () => _invoice(po.id),
                              child: const Text('فاتورة مورد'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text('فواتير الموردين', style: Theme.of(context).textTheme.titleMedium),
            for (final si in widget.state.supplierInvoices)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.request_quote),
                  title: Text(
                    '${si.id} — ${MoneyInput.format(si.totalMinor)} ${si.currencyCode}',
                  ),
                  subtitle: Text(
                    'أمر: ${si.poId} • الحالة: ${si.status == SupplierInvoiceStatus.paid ? "مسددة" : "غير مسددة"} • ${_matchLabel(si)}',
                  ),
                  trailing: si.status == SupplierInvoiceStatus.paid
                      ? null
                      : ElevatedButton(
                          onPressed: () => _pay(si.id),
                          child: const Text('سداد'),
                        ),
                ),
              ),
            if (_feedback.isNotEmpty) Text(_feedback),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final labels = {
      'draft': ('مسودة', Colors.grey),
      'approved': ('معتمد', Colors.blue),
      'received': ('مستلم', Colors.orange),
      'invoiced': ('مفوتر', Colors.purple),
      'cancelled': ('ملغى', Colors.red),
    };
    final entry = labels[status] ?? (status, Colors.grey);
    return Chip(
      label: Text(entry.$1, style: const TextStyle(color: Colors.white, fontSize: 12)),
      backgroundColor: entry.$2,
    );
  }
}

/// حقول أمر الشراء الخمسة — صف واحد على العريض، وصفّان متراصان على الهاتف
/// (المورد والصنف، ثم الكمية والتكلفة والعملة) فلا حقل يُضغط إلى فيض.
class _PurchaseFields extends StatelessWidget {
  final TextEditingController supplierCtrl;
  final TextEditingController itemCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController costCtrl;
  final String currency;
  final ValueChanged<String?> onCurrencyChanged;

  const _PurchaseFields({
    required this.supplierCtrl,
    required this.itemCtrl,
    required this.qtyCtrl,
    required this.costCtrl,
    required this.currency,
    required this.onCurrencyChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 700;
        if (!narrow) {
          return Row(
            children: [
              Expanded(child: _supplierField()),
              const SizedBox(width: 8),
              Expanded(child: _itemField()),
              const SizedBox(width: 8),
              Expanded(child: _qtyField()),
              const SizedBox(width: 8),
              Expanded(child: _costField()),
              const SizedBox(width: 8),
              Expanded(child: _currencyField()),
            ],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: _supplierField()),
                const SizedBox(width: 8),
                Expanded(child: _itemField()),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _qtyField()),
                const SizedBox(width: 8),
                Expanded(flex: 2, child: _costField()),
              ],
            ),
            const SizedBox(height: 10),
            // العملة بعرض كامل على الهاتف — لا تتزاحم داخل صف مكتظ.
            _currencyField(),
          ],
        );
      },
    );
  }

  Widget _supplierField() => TextField(
        controller: supplierCtrl,
        decoration: const InputDecoration(
          labelText: 'المورد (SUP-1)',
          border: OutlineInputBorder(),
        ),
      );

  Widget _itemField() => TextField(
        controller: itemCtrl,
        decoration: const InputDecoration(
          labelText: 'الصنف',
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

  Widget _costField() => TextField(
        controller: costCtrl,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: const InputDecoration(
          labelText: 'تكلفة الوحدة',
          border: OutlineInputBorder(),
        ),
      );

  Widget _currencyField() => DropdownButtonFormField<String>(
        value: currency,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'العملة',
          border: OutlineInputBorder(),
        ),
        items: const [
          DropdownMenuItem(value: 'SYP', child: Text('ل.س')),
          DropdownMenuItem(value: 'USD', child: Text('\$')),
        ],
        onChanged: onCurrencyChanged,
      );
}
