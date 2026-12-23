/// شاشة المشتريات والمخزون — دورة P2P كاملة على شريحة مراحل:
/// أمر شراء ← اعتماد ← استلام (تحديث WAC) ← فاتورة مورد ← سداد بالصندوق.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_ui.dart';
import '../widgets/document_details_sheet.dart';
import '../widgets/skeleton.dart';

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

  /// نمط سداد فاتورة الشراء المباشر الأخيرة — يُفتح النموذج به افتراضياً.
  DirectPurchasePaymentMode _dpMode = DirectPurchasePaymentMode.cash;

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

  /// تسجيل فاتورة شراء مباشر — استلام فوري وتحديث WAC وسداد نقدي أو آجل
  /// عبر الخدمة كما هي (الكاشير محجوب من المصفوفة برسالة عربية من النواة).
  void _createDirectPurchase(String? registerId) {
    _notify(widget.state.runOp('direct-purchase', () {
      final qty = int.tryParse(_qtyCtrl.text.trim());
      if (qty == null || qty <= 0) throw ArgumentError('الكمية رقم صحيح موجب');
      final costMinor = MoneyInput.parseToMinor(_costCtrl.text);
      if (costMinor == null) throw ArgumentError('تكلفة الوحدة إلزامية');
      final invoice = widget.state.directPurchase.createDirectPurchase(
        session: widget.state.session,
        supplierId: _supplierCtrl.text.trim(),
        items: [
          (itemId: _itemCtrl.text.trim(), qty: qty, unitCostMinor: costMinor)
        ],
        currencyCode: _currency,
        paymentMode: _dpMode,
        registerId: registerId,
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      final paid = invoice.paidInRegisterMinor > 0
          ? ' — سُدد فوراً ${MoneyInput.format(invoice.paidInRegisterMinor)} من الصندوق'
          : ' — آجل على المورد حتى السداد';
      return 'سُجلت فاتورة الشراء المباشر ${invoice.id} بقيمة '
          '${MoneyInput.format(invoice.totalMinor)} ${invoice.currencyCode}'
          '$paid — والبضاعة استُلمت وتحدثت التكلفة فوراً';
    }));
  }

  /// سداد فاتورة آجلة عبر صندوق — نفس نافذة سداد فاتورة المورد بنمطها.
  void _settleDirectPurchase(DirectPurchaseInvoiceState invoice) {
    final registers = widget.state.registers;
    if (registers.isEmpty) {
      _showPayFeedback('لا صناديق نشطة — أنشئ صندوقاً أولاً', false);
      return;
    }
    String? selectedRegisterId = registers.first.id;
    AppSheet.show<void>(
      context,
      title: 'سداد شراء مباشر — ${invoice.id}',
      initialHeight: 0.55,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'المبلغ المسدد: ${MoneyInput.format(invoice.totalMinor)} ${invoice.currencyCode}\n'
              'المورد: ${invoice.supplierId} • ${invoice.paymentModeLabel}',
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
                    final result = widget.state.runOp('settle-direct', () {
                      final settled = widget.state.directPurchase
                          .payDirectPurchase(
                        session: widget.state.session,
                        invoiceId: invoice.id,
                        registerId: selectedRegisterId!,
                        at: DateTime.now().toUtc(),
                      );
                      final r =
                          widget.state.db.cashRegisters[selectedRegisterId!]!;
                      return 'سُددت ${settled.id} من ${r.name} — الرصيد '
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
        length: 5,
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
                    Tab(text: 'الشراء المباشر', icon: Icon(Icons.bolt, size: 18)),
                    Tab(text: 'سندات الاستلام GRN', icon: Icon(Icons.move_to_inbox, size: 18)),
                    Tab(text: 'فواتير الموردين', icon: Icon(Icons.request_quote, size: 18)),
                    Tab(text: 'السداد', icon: Icon(Icons.payments, size: 18)),
                  ],
                ),
                Expanded(
                  // Pull-to-refresh الموحد (يلتقط تجاوز تمرير كل تبويب)
                  // + هياكل عظمية أثناء التحديث الحي (7.2.0+76).
                  child: SkeletonOverlay(
                    refreshing: widget.state.refreshing,
                    child: RefreshIndicator(
                      onRefresh: () => widget.state.refresh(),
                      child: TabBarView(
                        children: [
                          _buildOrdersTab(),
                          _buildDirectPurchaseTab(),
                          _buildReceiptsTab(),
                          _buildSupplierInvoicesTab(),
                          _buildPaymentsTab(),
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

  /// تبويب أوامر الشراء — بطاقة كل أمر بأزرار المرحلة الحالية فقط
  /// (اعتماد/استلام/فاتورة) حسب الحالة + شارة المطابقة عند الفوترة.
  Widget _buildOrdersTab() {
    final orders = widget.state.purchaseOrders;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        if (orders.isEmpty)
          AppEmptyState(
            icon: Icons.local_shipping,
            title: 'لا أوامر شراء بعد',
            subtitle: 'استخدم زر «أمر شراء جديد» العائم.',
          ),
        for (final po in orders)
          Card(
            child: InkWell(
              // النقر يفتح تفاصيل المستند الموحدة (7.1.0): الرأس، المستندات
              // المرتبطة، القيود، دورة P2P المرئية، والتايملاين.
              onTap: () => openDocDetails(context, widget.state, po.id),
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
          ),
      ],
    );
  }
  /// تبويب الشراء المباشر (6.6.0) — الكاشير محجوب ببطاقة حارسة عربية،
  /// والمصرّح لهم يسجلون الفاتورة من نافذة منبثقة ويشاهدون سجلها هنا
  /// مع زر سداد للفواتير الآجلة غير المسددة.
  Widget _buildDirectPurchaseTab() {
    final canCreate =
        Rbac.has(widget.state.session, Permission.createDirectPurchase);
    final canSettle = Rbac.has(widget.state.session, Permission.settlePayment);
    if (!canCreate) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Center(
          child: Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 40),
                  const SizedBox(height: 12),
                  const Text(
                    'الشراء المباشر متاح للمدير والمحاسب وأمين المخزن فقط',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'نقطة البيع مسؤولة عن البيع حصراً — أما الشراء فيتم '
                    'بصلاحية المشتريات. جرّب الدخول بحساب ذي صلاحية.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final invoices = widget.state.directPurchaseInvoices;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        Card(
          color: const Color(0xFFEFF6FF),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'فاتورة واحدة تُنجز كل شيء: استلام فوري بتحديث المتوسط '
                  'المرجح وقيد متوازن وسداد نقدي أو آجل — بلا دورة P2P.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const ValueKey('dp-new-fab'),
                  onPressed: _openDirectPurchaseSheet,
                  icon: const Icon(Icons.bolt, size: 18),
                  label: const Text('فاتورة شراء مباشر جديدة'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (invoices.isEmpty)
          AppEmptyState(
            icon: Icons.bolt,
            title: 'لا فواتير شراء مباشر بعد',
            subtitle: 'استخدم الزر أعلاه لتسجيل أول فاتورة.',
          ),
        for (final dp in invoices)
          Card(
            child: ListTile(
              leading: const Icon(Icons.bolt),
              title: Text(
                '${dp.id} — ${MoneyInput.format(dp.totalMinor)} ${dp.currencyCode}',
              ),
              subtitle: Text(
                'مورد: ${dp.supplierId} • ${dp.paymentModeLabel} • '
                '${dp.isSettled ? "مسددة" : "غير مسددة"} • '
                '${dp.lines.length} أسطر',
              ),
              trailing: dp.isSettled
                  ? const Icon(Icons.check_circle, color: Colors.green)
                  : (canSettle
                      ? ElevatedButton(
                          key: ValueKey('dp-pay-${dp.id}'),
                          onPressed: () => _settleDirectPurchase(dp),
                          child: const Text('سداد'),
                        )
                      : const Icon(Icons.schedule, color: Colors.orange)),
            ),
          ),
      ],
    );
  }

  /// نافذة «فاتورة شراء مباشر جديدة» — نفس حقول أمر الشراء مع نمط السداد
  /// (نقد فوري باختيار الصندوق، أو آجل على المورد) والعملة.
  void _openDirectPurchaseSheet() {
    final registers = widget.state.registers;
    String? selectedRegisterId = registers.isNotEmpty ? registers.first.id : null;
    AppSheet.show<void>(
      context,
      title: 'فاتورة شراء مباشر جديدة',
      initialHeight: 0.82,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SingleChildScrollView(
          child: Column(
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
              const SizedBox(height: 10),
              DropdownButtonFormField<DirectPurchasePaymentMode>(
                value: _dpMode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'نمط السداد',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: DirectPurchasePaymentMode.cash,
                    child: Text('نقد فوري من الصندوق'),
                  ),
                  DropdownMenuItem(
                    value: DirectPurchasePaymentMode.credit,
                    child: Text('آجل على المورد'),
                  ),
                ],
                onChanged: (v) => setSheetState(
                    () => _dpMode = v ?? DirectPurchasePaymentMode.cash),
              ),
              if (_dpMode == DirectPurchasePaymentMode.cash) ...[
                const SizedBox(height: 10),
                if (registers.isEmpty)
                  const Text(
                    'لا صناديق نشطة — أنشئ صندوقاً من قسم «الصناديق والعملات» '
                    'أو اختر «آجل على المورد».',
                    style: TextStyle(color: Colors.red),
                  )
                else
                  DropdownButtonFormField<String>(
                    value: selectedRegisterId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'صندوق السداد الفوري (عملته)',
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
                    onChanged: (v) =>
                        setSheetState(() => selectedRegisterId = v),
                  ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('dp-submit'),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _createDirectPurchase(
                        _dpMode == DirectPurchasePaymentMode.cash
                            ? selectedRegisterId
                            : null);
                  },
                  icon: const Icon(Icons.bolt, size: 18),
                  label: const Text('تسجيل الفاتورة والاستلام الفوري'),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'عملة الفاتورة مخالفة لعملة الصندوق؟ السداد يمر بسعر الصرف '
                'المعتمد — وغيابه يُرفض برسالة عربية قبل أي كتابة.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// تبويب سندات الاستلام GRN — سجل الاستلامات الفعلية المرتبطة بالأوامر.
  Widget _buildReceiptsTab() {
    final receipts = widget.state.goodsReceipts;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        if (receipts.isEmpty)
          AppEmptyState(
            icon: Icons.move_to_inbox,
            title: 'لا سندات استلام بعد',
            subtitle: 'الاستلام يُنشأ بعد اعتماد أمر شراء.',
          ),
        for (final g in receipts)
          Card(
            child: ListTile(
              leading: const Icon(Icons.move_to_inbox),
              title: Text('${g.id}'),
              subtitle: Text('أمر الشراء: ${g.poId}'),
              // النقر يفتح تفاصيل المستند الموحدة (7.1.0) بأبها أمر الشراء.
              onTap: () => openDocDetails(context, widget.state, g.id),
            ),
          ),
      ],
    );
  }

  /// تبويب فواتير الموردين — الحالة والمطابقة الثلاثية وزر السداد.
  Widget _buildSupplierInvoicesTab() {
    final invoices = widget.state.supplierInvoices;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 84),
      children: [
        if (invoices.isEmpty)
          AppEmptyState(
            icon: Icons.request_quote,
            title: 'لا فواتير موردون بعد',
            subtitle: 'الفوترة تُنشأ بعد الاستلام.',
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
              // النقر يفتح تفاصيل المستند الموحدة (7.1.0) بأبوَيها.
              onTap: () => openDocDetails(context, widget.state, si.id),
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
      physics: const AlwaysScrollableScrollPhysics(),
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
          AppEmptyState(
            icon: Icons.payments,
            title: 'لا فواتير غير مسددة',
            subtitle: 'كل الذمم الدائنة مسددة.',
          ),
        for (final si in invoices)
          Card(
            child: ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(
                '${si.id} — متبقي ${MoneyInput.format(si.totalMinor)} ${si.currencyCode}',
              ),
              // النقر يفتح تفاصيل المستند الموحدة (7.1.0).
              onTap: () => openDocDetails(context, widget.state, si.id),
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
