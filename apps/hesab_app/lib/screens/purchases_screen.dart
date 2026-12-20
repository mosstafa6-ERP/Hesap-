/// شاشة المشتريات والمخزون — دورة P2P كاملة على شريحة مراحل:
/// أمر شراء ← اعتماد ← استلام (تحديث WAC) ← فاتورة مورد ← سداد بالصندوق.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_ui.dart';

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
    showSnack(context, result.message, ok: result.ok);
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

  // ── الواجهة ──

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTabController(
        length: 4,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          // زر «أمر شراء جديد» العائم — النموذج متعدد البنود في نافذة
          // منبثقة (مورد، أصناف، كميات، تكلفة، عملة، مستودع) بدل بطاقة
          // دائمة تشغل أعلى الصفحة.
          floatingActionButton: FloatingActionButton.extended(
            key: const ValueKey('po-new-fab'),
            onPressed: _openNewPoSheet,
            icon: const Icon(Icons.add_shopping_cart),
            label: const Text('أمر شراء جديد'),
          ),
          // ترويسة عادية + TabBar مباشرة في عمود الجسم — بلا
          // PreferredSize AppBar بلا تخمين ارتفاع (صفر Overflow).
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('المشتريات والمخزون — دورة P2P',
                            style: Theme.of(context).textTheme.titleMedium),
                      ),
                    ],
                  ),
                ),
                const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: 'أوامر الشراء', icon: Icon(Icons.shopping_cart, size: 18)),
                    Tab(text: 'سندات الاستلام GRN', icon: Icon(Icons.move_to_inbox, size: 18)),
                    Tab(text: 'فواتير الموردين', icon: Icon(Icons.request_quote, size: 18)),
                    Tab(text: 'السداد', icon: Icon(Icons.payments, size: 18)),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      _buildOrdersTab(),
                      _buildReceiptsTab(),
                      _buildSupplierInvoicesTab(),
                      _buildPaymentsTab(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// تبويب أوامر الشراء — بطاقة كل أمر بأزرار المرحلة الحالية فقط
  /// (اعتماد/استلام/فاتورة) حسب الحالة + شارة المطابقة عند الفوترة.
  Widget _buildOrdersTab() {
    final orders = widget.state.purchaseOrders;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        if (orders.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا أوامر شراء بعد — استخدم زر «أمر شراء جديد» العائم.'),
            ),
          ),
        for (final po in orders)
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
                  // أزرار الحالة الحالية فقط — كل مرحلة تفتح ما بعدها.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (po.status == PurchaseOrderStatus.draft)
                        ElevatedButton(
                          key: ValueKey('po-approve-${po.id}'),
                          onPressed: () => _approve(po.id),
                          child: const Text('اعتماد'),
                        ),
                      if (po.status == PurchaseOrderStatus.approved)
                        ElevatedButton(
                          key: ValueKey('po-receive-${po.id}'),
                          onPressed: () => _receive(po.id),
                          child: const Text('استلام البضاعة'),
                        ),
                      if (po.status == PurchaseOrderStatus.received)
                        ElevatedButton(
                          key: ValueKey('po-invoice-${po.id}'),
                          onPressed: () => _invoice(po.id),
                          child: const Text('فاتورة مورد'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// تبويب سندات الاستلام GRN — سجل الاستلامات الفعلية المرتبطة بالأوامر.
  Widget _buildReceiptsTab() {
    final receipts = widget.state.goodsReceipts;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        if (receipts.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا سندات استلام بعد — الاستلام يُنشأ بعد اعتماد أمر شراء.'),
            ),
          ),
        for (final g in receipts)
          Card(
            child: ListTile(
              leading: const Icon(Icons.move_to_inbox),
              title: Text('${g.id}'),
              subtitle: Text('أمر الشراء: ${g.poId}'),
            ),
          ),
      ],
    );
  }

  /// تبويب فواتير الموردين — الحالة والمطابقة الثلاثية وزر السداد.
  Widget _buildSupplierInvoicesTab() {
    final invoices = widget.state.supplierInvoices;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        if (invoices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا فواتير موردون بعد — الفوترة تُنشأ بعد الاستلام.'),
            ),
          ),
        for (final si in invoices)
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
                  ? const Icon(Icons.check_circle, color: Colors.green)
                  : ElevatedButton(
                      key: ValueKey('pay-${si.id}'),
                      onPressed: () => _showPaySheet(si),
                      child: const Text('سداد'),
                    ),
            ),
          ),
      ],
    );
  }

  /// تبويب السداد — كل فواتير الموردين غير المسددة في مكان واحد،
  /// والسداد من نافذة تختار الصندوق والعملة (والمبلغ كامل المتبقي
  /// عبر الخدمة كما هي — لا سداد جزئي خارج النواة).
  Widget _buildPaymentsTab() {
    final invoices = widget.state.supplierInvoices
        .where((si) => si.status != SupplierInvoiceStatus.paid)
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        Card(
          color: const Color(0xFFEFF6FF),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'السداد يُنفَّذ من صندوق نشط بعملة الفاتورة — والرفض من طبقة '
              'الخدمة عند نقص الرصيد أو عدم المطابقة.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (invoices.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('لا فواتير غير مسددة — كل الذمم الدائنة مسددة.'),
            ),
          ),
        for (final si in invoices)
          Card(
            child: ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(
                '${si.id} — متبقي ${MoneyInput.format(si.totalMinor)} ${si.currencyCode}',
              ),
              trailing: ElevatedButton(
                key: ValueKey('pay-tab-${si.id}'),
                onPressed: () => _showPaySheet(si),
                child: const Text('سداد'),
              ),
            ),
          ),
      ],
    );
  }

  /// نافذة سداد المورد — Bottom Sheet تختار الصندوق (وبعملته)، والمبلغ
  /// هو كامل المتبقي عبر paySupplierInvoice كما هي دون تغيير منطقها.
  void _showPaySheet(SupplierInvoiceState si) {
    final registers = widget.state.registers;
    if (registers.isEmpty) {
      _showPayFeedback('لا صناديق نشطة — أنشئ صندوقاً أولاً', false);
      return;
    }
    String? selectedRegisterId = registers.first.id;
    AppSheet.show<void>(
      context,
      title: 'سداد المورد — ${si.id}',
      initialHeight: 0.55,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'المبلغ المسدد: ${MoneyInput.format(si.totalMinor)} ${si.currencyCode}\n'
              'أمر الشراء: ${si.poId}',
              style: const TextStyle(fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: selectedRegisterId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'صندوق السداد (عملته)',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final r in registers)
                  DropdownMenuItem(
                    value: r.id,
                    child: Text(
                      '${r.name} (${r.currencyCode}) — ${MoneyInput.format(r.balanceMinor)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setSheetState(() => selectedRegisterId = v),
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('إلغاء'),
                ),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    final result = widget.state.runOp('pay-supplier', () {
                      final paid = widget.state.purchases.paySupplierInvoice(
                        session: widget.state.session,
                        invoiceId: si.id,
                        registerId: selectedRegisterId!,
                        at: DateTime.now().toUtc(),
                      );
                      final r = widget.state.db.cashRegisters[selectedRegisterId!]!;
                      return 'سُددت ${paid.id} من ${r.name} — الرصيد '
                          '${MoneyInput.format(r.balanceMinor)}';
                    });
                    _showPayFeedback(result.message, result.ok);
                  },
                  icon: const Icon(Icons.check_circle, size: 18),
                  label: const Text('تنفيذ السداد'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// تغذية راجعة موحدة للنافذة السفلية (السياق خارج setState).
  void _showPayFeedback(String message, bool ok) {
    if (!mounted) return;
    showSnack(context, message, ok: ok);
  }

  /// نافذة «أمر شراء جديد» — نموذج المورد/الصنف/الكمية/التكلفة/العملة
  /// داخل AppSheet واعية للوحة المفاتيح بدل بطاقة دائمة أعلى الصفحة.
  void _openNewPoSheet() {
    AppSheet.show<void>(
      context,
      title: 'أمر شراء جديد',
      initialHeight: 0.72,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PurchaseFields(
            supplierCtrl: _supplierCtrl,
            itemCtrl: _itemCtrl,
            qtyCtrl: _qtyCtrl,
            costCtrl: _costCtrl,
            currency: _currency,
            onCurrencyChanged: (v) => setState(() => _currency = v ?? 'SYP'),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _createOrder();
              },
              icon: const Icon(Icons.add_shopping_cart, size: 18),
              label: const Text('إنشاء أمر الشراء'),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'المستودع الافتراضي: المستودع 1 — الفرع الرئيسي. الاعتماد '
            'يتطلب مُقرّراً مختلفاً عن الصانع (حوكمة Maker-Checker).',
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
        ],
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
