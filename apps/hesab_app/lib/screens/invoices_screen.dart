/// شاشة الفواتير — قائمة فواتير البيع بحالتها (مسددة/آجلة) مع الآجل
/// المتبقي وزر التحصيل، وزر «إضافة فاتورة» الجديد (6.2.6): أمر الإنشاء
/// اليدوي الكامل من الشاشة نفسها — نقدي (صندوق + عملة الصندوق) أو آجل
/// (عميل مسجّل + عملة التعاقد) بأسطر متعددة تمر حصراً عبر النواة
/// (sellCash/sellCredit) داخل معاملة ذرّية واحدة عبر runOp.
///
/// دورة الأمر المضافة: زر «إضافة فاتورة» ← نافذة الإنشاء (النوع،
/// الصندوق/العميل، أسطر الصنف/الكمية/السعر) ← إنشاء فاتورة مرقّمة
/// بقيد متوازن وتحصيل فوري للنقدي — بلا أي مسار مختصر خارج النواة.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_ui.dart';
import '../widgets/document_details_sheet.dart';
import '../widgets/skeleton.dart';

/// نافذة تحصيل فاتورة آجلة — اختيار صندوق التحصيل وتنفيذ السداد.
///
/// الترتيب الداخلي للخدمة (paySalesInvoice): فحص الحالة ← فحص صندوق نشط
/// ← فحص رصيد ← تحصيل ← قيود الإغلاق ← تحديث الفاتورة — والرفض عربي
/// من طبقة الخدمة داخل runOp (لا شاشة حمراء ولا تعديل ناقص).
void _showSettleDialog(BuildContext context, AppState state, SalesInvoiceState inv) {
  final registers = state.registers;
  AppSheet.show<void>(
    context,
    title: 'تحصيل الفاتورة الآجلة ${inv.id}',
    initialHeight: 0.5,
    builder: (ctx) => Column(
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
              onTap: () async {
                Navigator.of(ctx).pop();
                // السداد حرَج (7.3.0+77): حوار التأكيد الموحد قبل أي
                // كتابة — الإلغاء لا يحرك صندوقاً ولا قيداً (نفس مصدر
                // التأكيد الوحيد AppConfirmDialog بلا ازدواج).
                final ok = await AppConfirmDialog.show(
                  context,
                  title: 'تأكيد تحصيل الفاتورة ${inv.id}',
                  message: 'سيُحصَّل المتبقي ${MoneyInput.format(inv.remainingMinor)} '
                      '${inv.currencyCode} من الصندوق «${r.name}». بقيد متوازن.',
                  details: 'الأثر: دخول نقدي إلى ${r.name} + إغلاق ذمة '
                      'العميل بقيد متوازن + سطر في سجل التدقيق.',
                  confirmLabel: 'تأكيد التحصيل',
                  danger: true,
                );
                if (!ok || !context.mounted) return;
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
                showSnack(context, result.message, ok: result.ok);
              },
            ),
          ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('إلغاء'),
          ),
        ),
      ],
    ),
  );
}

/// نافذة إنشاء فاتورة جديدة — الأمر المضاف 6.2.6.
///
/// النوع: نقدي (صندوق + عملة الصندوق حصراً — التحصيل فوري) أو آجل
/// (عميل مسجّل + عملة تعاقده حصراً — ذمة تُغلق لاحقاً من التحصيل).
/// الأسطر: صنف من القائمة الحية، كمية، سعر وحدة بالوحدة الظاهرة
/// (MoneyInput.parseToMinor) — والإجمالي قبل الإنشاء صريح نصاً.
/// الإنشاء عبر runOp فرفض الخدمة (مخزون ناقص/عملة مخالفة/قيد ناقص)
/// رسالة عربية من دون شاشة حمراء ومن دون أثر جزئي.
void _showInvoiceComposer(BuildContext context, AppState state) {
  final items = state.items.where((i) => !i.isDeleted).toList();
  final registers = state.registers;
  final customers = state.customers.where((c) => !c.isDeleted).toList();

  var isCredit = false;
  String? registerId = registers.isNotEmpty ? registers.first.id : null;
  String? customerId;
  var lines = <({String itemId, String name, int qty, int unitPriceMinor})>[];

  final itemCtrl = TextEditingController();
  final qtyCtrl = TextEditingController(text: '1');
  final priceCtrl = TextEditingController();

  AppSheet.show<void>(
    context,
    title: 'إضافة فاتورة جديدة',
    initialHeight: 0.8,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
          // العملة تعاقد النقدية/العميل حصراً — لا خلط عملات أبداً.
          // (بحث يدوي بلا إضافات خارجية — firstOrNull ليس في النواة)
          final selectedRegister = registerId == null
              ? null
              : registers.where((r) => r.id == registerId).firstOrNull ??
                  null;
          final selectedCustomer = customerId == null
              ? null
              : customers.where((c) => c.id == customerId).firstOrNull ??
                  null;
          final currency = isCredit
              ? (selectedCustomer?.currency ?? 'SYP')
              : (selectedRegister?.currencyCode ?? 'SYP');
          final total =
              lines.fold(0, (acc, l) => acc + l.qty * l.unitPriceMinor);

          String? addItemLine() {
            final itemId = itemCtrl.text.trim();
            if (itemId.isEmpty) return 'اختر الصنف أولاً';
            final qty = int.tryParse(qtyCtrl.text.trim());
            if (qty == null || qty <= 0) return 'الكمية رقم صحيح موجب';
            final priceMinor = MoneyInput.parseToMinor(priceCtrl.text);
            if (priceMinor == null) return 'السعر إلزامي (مثال 150.25)';
            final item = state.db.items[itemId];
            setDialogState(() {
              lines = [
                ...lines,
                (
                  itemId: itemId,
                  name: item?.name ?? itemId,
                  qty: qty,
                  unitPriceMinor: priceMinor,
                ),
              ];
              itemCtrl.clear();
              qtyCtrl.text = '1';
              priceCtrl.clear();
            });
            return null;
          }

          void create() {
            final result = state.runOp('add-invoice', () {
              final coreLines = [
                for (final l in lines)
                  (itemId: l.itemId, qty: l.qty, unitPriceMinor: l.unitPriceMinor),
              ];
              if (isCredit) {
                final inv = state.sales.sellCredit(
                  session: state.session,
                  items: coreLines,
                  customerId: customerId!,
                  currencyCode: currency,
                  branchId: 1,
                  warehouseId: 1,
                  at: DateTime.now().toUtc(),
                );
                return 'أُنشئت فاتورة آجلة ${inv.id} بمبلغ '
                    '${MoneyInput.format(inv.totalMinor)} $currency — ذمة العميل';
              }
              final inv = state.sales.sellCash(
                session: state.session,
                items: coreLines,
                registerId: registerId!,
                currencyCode: currency,
                branchId: 1,
                warehouseId: 1,
                at: DateTime.now().toUtc(),
              );
              return 'أُنشئت فاتورة نقدية ${inv.id} بمبلغ '
                  '${MoneyInput.format(inv.totalMinor)} $currency — '
                  'حُصّلت في الصندوق فوراً';
            });
            Navigator.of(ctx).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(result.message),
                backgroundColor:
                    result.ok ? Colors.green.shade700 : Colors.red.shade700,
              ),
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
                    // نوع الفاتورة — ChoiceChips بدل SegmentedButton
                    // لتوافق كل إصدارات Flutter على الجهاز.
                    Row(
                      children: [
                        ChoiceChip(
                          key: const ValueKey('kind-cash'),
                          label: const Text('نقدي'),
                          selected: !isCredit,
                          onSelected: (_) => setDialogState(() {
                            isCredit = false;
                          }),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          key: const ValueKey('kind-credit'),
                          label: const Text('آجل'),
                          selected: isCredit,
                          onSelected: (_) => setDialogState(() {
                            isCredit = true;
                          }),
                        ),
                        const Spacer(),
                        Text(currency,
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (!isCredit)
                      DropdownButtonFormField<String>(
                        key: const ValueKey('pick-register'),
                        value: registerId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'صندوق التحصيل',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final r in registers)
                            DropdownMenuItem(
                              value: r.id,
                              child: Text(
                                  '${r.name} (${r.currencyCode}) — ${MoneyInput.format(r.balanceMinor)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setDialogState(() => registerId = v),
                      )
                    else
                      DropdownButtonFormField<String>(
                        key: const ValueKey('pick-customer'),
                        value: customerId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'العميل (إلزامي للآجل)',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final c in customers)
                            DropdownMenuItem(
                              value: c.id,
                              child: Text('${c.name} (${c.currency})',
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setDialogState(() => customerId = v),
                      ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: const ValueKey('pick-item'),
                      value: null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'الصنف',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final i in items)
                          DropdownMenuItem(
                            value: i.id,
                            child: Text('${i.id} — ${i.name}',
                                maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => setDialogState(
                          () => itemCtrl.text = v ?? itemCtrl.text),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('line-qty'),
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'الكمية',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('line-price'),
                            controller: priceCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'سعر الوحدة',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const ValueKey('add-line'),
                      onPressed: () => addItemLine(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('إضافة سطر'),
                    ),
                    if (lines.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      for (var i = 0; i < lines.length; i++)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.receipt, size: 18),
                          title: Text(
                            '${lines[i].name} × ${lines[i].qty} — '
                            '${MoneyInput.format(lines[i].qty * lines[i].unitPriceMinor)}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () => setDialogState(
                                () => lines = [...lines]..removeAt(i)),
                          ),
                        ),
                      const Divider(),
                      Text(
                        'الإجمالي: ${MoneyInput.format(total)} $currency',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ],
                    const SizedBox(height: 8),
                    if (isCredit && customerId == null)
                      const Text(
                        'الفاتورة الآجلة تتطلب اختيار العميل أولاً',
                        style: TextStyle(color: Colors.red, fontSize: 12),
                      ),
                    const SizedBox(height: 10),
                    // Wrap بدل Row: عند الضيق التام على 360 يلتف زر
                    // الإنشاء لسطر ثانٍ بدل أي RenderFlex overflow —
                    // والمحاذاة للنهاية تبقى كما هي عند اتساع المساحة.
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('إلغاء'),
                        ),
                        FilledButton.icon(
                          key: const ValueKey('create-invoice'),
                          onPressed: () {
                            if (lines.isEmpty) {
                              showSnack(context, 'أضف سطراً واحداً على الأقل', ok: false);
                              return;
                            }
                            if (isCredit && customerId == null) return;
                            if (!isCredit && registerId == null) return;
                            create();
                          },
                          icon: const Icon(Icons.receipt_long, size: 18),
                          label: const Text('إنشاء الفاتورة'),
                        ),
                      ],
                    ),
            ],
          );
        },
      ),
  );
}

class InvoicesScreen extends StatefulWidget {
  final AppState state;

  const InvoicesScreen({super.key, required this.state});

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  /// فلترة القائمة — الكل / مسددة / آجلة (طبقة عرض حصراً).
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final invoices = widget.state.invoices;
    final filtered = [
      for (final i in invoices)
        if (_filter == 'all' ||
            (_filter == 'paid' && i.status == SalesInvoiceStatus.paid) ||
            (_filter == 'credit' && i.status == SalesInvoiceStatus.credit))
          i,
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            // شريط أعلى الشاشة: العنوان + زر «إضافة فاتورة» الدائم +
            // رقائق الفلترة (الكل/مسددة/آجلة).
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('الفواتير',
                            style: Theme.of(context).textTheme.headlineSmall),
                      ),
                      FilledButton.icon(
                        key: const ValueKey('add-invoice-btn'),
                        onPressed: () =>
                            _showInvoiceComposer(context, widget.state),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('إضافة فاتورة'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('عدد الفواتير: ${invoices.length}',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _chip('الكل', 'all'),
                      const SizedBox(width: 6),
                      _chip('مسددة', 'paid'),
                      const SizedBox(width: 6),
                      _chip('آجلة', 'credit'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Pull-to-refresh الموحد + هياكل عظمية أثناء التحديث الحي —
            // والقائمة نفسها كما هي حرفياً بلا أي تغيير سلوكي.
            Expanded(
              child: SkeletonOverlay(
                refreshing: widget.state.refreshing,
                child: RefreshIndicator(
                  onRefresh: () => widget.state.refresh(),
                  child: filtered.isEmpty
                      ? AppEmptyState(
                          icon: Icons.receipt_outlined,
                          title: 'لا فواتير بعد',
                          subtitle: 'كل بيع من نقطة البيع يولّد فاتورة '
                              'مرقّمة هنا — أو أنشئ فاتورة يدوياً من الزر.',
                          actionLabel: 'إضافة فاتورة',
                          onAction: () =>
                              _showInvoiceComposer(context, widget.state),
                          actionKey: const ValueKey('add-invoice-empty'),
                        )
                      // قائمة الفواتير — النقر يفتح تفاصيل الفاتورة في نافذة.
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final i = filtered[index];
                        return Card(
                          child: ListTile(
                            leading: Icon(
                              i.status == SalesInvoiceStatus.paid
                                  ? Icons.check_circle
                                  : Icons.schedule,
                              color: i.status == SalesInvoiceStatus.paid
                                  ? Colors.green
                                  : Colors.orange,
                            ),
                            title: Text(
                                '${i.id} — ${MoneyInput.format(i.totalMinor)} ${i.currencyCode}'),
                            subtitle: Text(
                              'العميل: ${i.customerId ?? "بيع نقدي"} • '
                              '${i.status == SalesInvoiceStatus.paid ? "مسددة كاملة" : "آجلة — متبقي ${MoneyInput.format(i.remainingMinor)}"}',
                            ),
                            onTap: () =>
                                // النقر يفتح تفاصيل المستند الموحدة (7.1.0):
                                // الرأس بالحالة، المرتبط، القيود، التايملاين،
                                // وأزرار الإجراءات — وتفاصيل البنود القديمة
                                // تبقى متاحة من زرها داخل التفاصيل نفسها.
                                openDocDetails(
                              context,
                              widget.state,
                              i.id,
                              extraActions: [
                                AppAction(
                                  'تفاصيل البنود',
                                  icon: Icons.receipt_long,
                                  onTap: () => _openInvoiceDetails(i),
                                ),
                              ],
                            ),
                            trailing: i.status == SalesInvoiceStatus.credit
                                ? FilledButton.icon(
                                    key: ValueKey('settle-${i.id}'),
                                    onPressed: () => _showSettleDialog(
                                        context, widget.state, i),
                                    icon: const Icon(Icons.payments, size: 18),
                                    label: const Text('تحصيل'),
                                  )
                                : Text('${i.lines.length} أسطر'),
                          ),
                        );
                      },
                    ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// رقاقة الفلترة — الكل / مسددة / آجلة.
  Widget _chip(String label, String value) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: _filter == value,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  /// نافذة تفاصيل الفاتورة — البنود والإجماليات والضريبة والدفعات،
  /// ومنها أزرار التحصيل والنسخ مباشرة.
  void _openInvoiceDetails(SalesInvoiceState inv) {
    AppSheet.show<void>(
      context,
      title: 'تفاصيل الفاتورة ${inv.id}',
      initialHeight: 0.72,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'الحالة: ${inv.status == SalesInvoiceStatus.paid ? "مسددة كاملة" : "آجلة"} • '
            'العميل: ${inv.customerId ?? "بيع نقدي"} • '
            'الصندوق: ${inv.registerId ?? "—"}\n'
            'الإجمالي: ${MoneyInput.format(inv.totalMinor)} ${inv.currencyCode} • '
            'المتبقي: ${MoneyInput.format(inv.remainingMinor)}\n'
            'سعر الصرف المسجل: ${(inv.exchangeRateMicro / 1000000).toStringAsFixed(2)}',
            style: const TextStyle(fontSize: 12, height: 1.6),
          ),
          const Divider(height: 16),
          Text('البنود (${inv.lines.length}):',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          for (var i = 0; i < inv.lines.length; i++)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Text('${i + 1}'),
              title: Text('${inv.lines[i].itemId} — كمية ${inv.lines[i].qty}'),
              trailing: Text(
                MoneyInput.format(inv.lines[i].lineTotalMinor),
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: [
              if (inv.status == SalesInvoiceStatus.credit)
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _showSettleDialog(context, widget.state, inv);
                  },
                  icon: const Icon(Icons.payments, size: 18),
                  label: const Text('تحصيل/تسجيل دفعة'),
                ),
              OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
