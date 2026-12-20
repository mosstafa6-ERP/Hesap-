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

  showDialog<void>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: StatefulBuilder(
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

          return AlertDialog(
            title: const Text('إضافة فاتورة جديدة'),
            content: SizedBox(
              width: 340,
              child: SingleChildScrollView(
                child: Column(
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
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                key: const ValueKey('create-invoice'),
                onPressed: () {
                  if (lines.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('أضف سطراً واحداً على الأقل'),
                        backgroundColor: Colors.red,
                      ),
                    );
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
          );
        },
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
            Row(
              children: [
                Expanded(
                  child: Text('الفواتير',
                      style: Theme.of(context).textTheme.headlineSmall),
                ),
                FilledButton.icon(
                  key: const ValueKey('add-invoice-btn'),
                  onPressed: () => _showInvoiceComposer(context, state),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('إضافة فاتورة'),
                ),
              ],
            ),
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
                      const Text(
                        'كل بيع من نقطة البيع يولّد فاتورة مرقّمة هنا — '
                        'أو أنشئ فاتورة يدوياً من زر «إضافة فاتورة».',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      // زر الإنشاء أيضاً في الحالة الفارغة — الأمر متاح
                      // من أول لحظة ولا ينتظر وجود فاتورة سابقة.
                      FilledButton.icon(
                        key: const ValueKey('add-invoice-empty'),
                        onPressed: () => _showInvoiceComposer(context, state),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('إضافة فاتورة'),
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
