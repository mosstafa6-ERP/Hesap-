/// شاشة الأصناف والمخزون — «جرد دقيق ومتابعة لحظية».
///
/// جدول كثيف ومقروء يعرض: الرقم، الباركود، الاسم، الوحدة، سعر المفرد،
/// سعر الجملة، سعر نصف الجملة، الكلفة، الكمية، الحد الأدنى — مع أزرار
/// جانبية: إضافة/تعديل/حذف، بطاقة الكلفة، حركة المادة، جرد، طباعة
/// باركود (متعدد + توليد داخلي)، وتنبيه النفاد والهامش السالب.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/barcode_label.dart';

class ItemsScreen extends StatefulWidget {
  final AppState state;

  const ItemsScreen({super.key, required this.state});

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  String? _selectedId;

  String _feedback = '';

  void _showFeedback(String message, {bool ok = true}) {
    setState(() => _feedback = message);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
      );
    }
  }

  /// باركودات الصنف — عكس فهرس الباركود (باركود متعدد مدعوم حصراً).
  List<String> _barcodesOf(String itemId) => [
        for (final e in widget.state.db.itemBarcodes.entries)
          if (e.value == itemId) e.key,
      ];

  // ── العمليات ──

  void _openItemDialog({ItemState? existing}) {
    final idCtrl = TextEditingController(text: existing?.id ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'قطعة');
    final retailCtrl = TextEditingController(
        text: existing != null && existing.retailPriceMinor > 0
            ? MoneyInput.format(existing.retailPriceMinor)
            : '');
    final wholesaleCtrl = TextEditingController(
        text: existing != null && existing.wholesalePriceMinor > 0
            ? MoneyInput.format(existing.wholesalePriceMinor)
            : '');
    final halfCtrl = TextEditingController(
        text: existing != null && existing.halfWholesalePriceMinor > 0
            ? MoneyInput.format(existing.halfWholesalePriceMinor)
            : '');
    final minCtrl = TextEditingController(
        text: existing != null && existing.minQty > 0 ? '${existing.minQty}' : '');
    final openQtyCtrl = TextEditingController();
    final openCostCtrl = TextEditingController();
    final barcodeCtrl = TextEditingController();
    final isNew = existing == null;

    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(isNew ? 'إضافة صنف جديد' : 'تعديل الصنف ${existing.id}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: idCtrl,
                  enabled: isNew,
                  decoration: const InputDecoration(
                    labelText: 'رقم الصنف (مثال IT-5)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'اسم الصنف',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: unitCtrl,
                        decoration: const InputDecoration(
                          labelText: 'الوحدة (قطعة/كيلوغرام)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: minCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'الحد الأدنى',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: retailCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'سعر المفرد (ل.س)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: wholesaleCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'سعر الجملة',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: halfCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'نصف الجملة',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                if (isNew) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: openQtyCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'مخزون افتتاحي',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: openCostCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'كلفة الوحدة',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: barcodeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'باركود أول (اختياري)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                final result = widget.state.runOp('items-define', () {
                  final retail = MoneyInput.parseToMinor(retailCtrl.text) ?? 0;
                  final wholesale =
                      MoneyInput.parseToMinor(wholesaleCtrl.text) ?? 0;
                  final half = MoneyInput.parseToMinor(halfCtrl.text) ?? 0;
                  final minQty = int.tryParse(minCtrl.text.trim()) ?? 0;
                  final openQty = int.tryParse(openQtyCtrl.text.trim()) ?? 0;
                  final openCost =
                      MoneyInput.parseToMinor(openCostCtrl.text) ?? 0;
                  final at = DateTime.now().toUtc();
                  final item = widget.state.inventory.defineItem(
                    session: widget.state.session,
                    itemId: idCtrl.text.trim(),
                    name: nameCtrl.text.trim(),
                    currency: existing?.currency ?? 'SYP',
                    branchId: 1,
                    warehouseId: 1,
                    at: at,
                    unit: unitCtrl.text.trim(),
                    minQty: minQty,
                    retailPriceMinor: retail,
                    wholesalePriceMinor: wholesale,
                    halfWholesalePriceMinor: half,
                    openingQty: openQty,
                    openingUnitCostMinor: openCost,
                  );
                  final barcode = barcodeCtrl.text.trim();
                  if (isNew && barcode.isNotEmpty) {
                    // بوابة الباركود الموحدة — الخدمة المختبرة حصراً بترقيم
                    // وحماية تكرار موثقة (لا تسجيل مرتج عبر مسارات متعددة).
                    widget.state.productsAdvanced.registerItemBarcode(
                      session: widget.state.session,
                      barcode: barcode,
                      itemId: item.id,
                      at: at,
                    );
                  }
                  final margin = item.retailPriceMinor - item.costMinor;
                  final warning =
                      retail > 0 && margin < 0 ? ' — تحذير: هامش سالب!' : '';
                  return 'حُفظ الصنف «${item.name}» بأسعاره الثلاثة$warning';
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

  void _deactivate() {
    final id = _selectedId;
    if (id == null) {
      _showFeedback('حدد صنفاً من الجدول أولاً', ok: false);
      return;
    }
    final result = widget.state.runOp('items-deactivate', () {
      final item = widget.state.inventory.deactivateItem(
        itemId: id,
        by: widget.state.session.userId,
        reason: 'حذف من شاشة الأصناف',
      );
      return 'حُذف الصنف «${item.name}» حذفاً منطقياً (يبقى بسجلاته)';
    });
    _showFeedback(result.message, ok: result.ok);
    if (result.ok) setState(() => _selectedId = null);
  }

  void _showCostCard(ItemState item) {
    final margin = item.retailPriceMinor - item.costMinor;
    final marginPct = item.costMinor > 0
        ? (margin * 100 ~/ item.costMinor)
        : (item.retailPriceMinor > 0 ? 100 : 0);
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('بطاقة الكلفة — ${item.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('التكلفة (متوسط مرجح): ${MoneyInput.format(item.costMinor)} '
                  '(${item.currency})'),
              Text('سعر المفرد: ${MoneyInput.format(item.retailPriceMinor)}'),
              Text('سعر الجملة: ${MoneyInput.format(item.wholesalePriceMinor)}'),
              Text('نصف الجملة: ${MoneyInput.format(item.halfWholesalePriceMinor)}'),
              const Divider(),
              // الباركودات المسجلة لهذا الصنف عبر البوابة الموحدة.
              Text(
                'الباركودات: ${widget.state.productsAdvanced.barcodesOfItem(item.id).isEmpty ? "لا باركود مسجل" : widget.state.productsAdvanced.barcodesOfItem(item.id).join(" • ")}',
                style: const TextStyle(fontSize: 12),
              ),
              const Divider(),
              Text(
                'هامش المفرد: ${MoneyInput.format(margin)} '
                '(${margin >= 0 ? "+" : ""}$marginPct%)',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: margin < 0 ? Colors.red : Colors.green.shade700,
                ),
              ),
              if (margin < 0)
                const Text(
                  'تنبيه: البيع بسعر المفرد أدنى من الكلفة — هامش سالب!',
                  style: TextStyle(color: Colors.red, fontSize: 12),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  void _showMovements(ItemState item) {
    final movements = widget.state.db.movements
        .where((m) => m.itemId == item.id)
        .toList()
        .reversed
        .take(30)
        .toList();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('حركة المادة — ${item.name}'),
          content: SizedBox(
            width: 320,
            child: movements.isEmpty
                ? const Text('لا حركات مسجلة لهذا الصنف بعد.')
                : SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final m in movements)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.swap_vert, size: 18),
                            title: Text('${m.docType} — ${m.docRef}',
                                style: const TextStyle(fontSize: 12)),
                            subtitle: Text(
                              '${m.qty} × ${MoneyInput.format(m.unitCostMinor)} '
                              '(${m.currency})',
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  // ── تصنيف بهامش قسم (T13) — إنشاء التصنيف وربط صنف به ──

  void _openCategoryDialog() {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final marginCtrl = TextEditingController(text: '25');
    final itemCtrl = TextEditingController(
        text: _selectedId == null ? '' : _selectedId!);
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تصنيف بهامش قسم',
              style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: idCtrl,
                decoration: const InputDecoration(
                  labelText: 'معرّف التصنيف (مثل CAT-DAIRY)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم القسم (مثل: الألبان)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: marginCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'هامش القسم % (0-100)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: itemCtrl,
                decoration: const InputDecoration(
                  labelText: 'ربط صنف (اختياري — مثل IT-MILK)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              const Text('السعر المقترح = الكلفة × (1 + الهامش) — يُحسب '
                  'من بطاقة الكلفة للصنف المرتبط.',
                  style: TextStyle(fontSize: 11)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                final result = widget.state.runOp('items-category', () {
                  final percent = int.tryParse(marginCtrl.text.trim());
                  if (percent == null || percent < 0 || percent > 100) {
                    throw ArgumentError('الهامش نسبة بين 0 و 100');
                  }
                  final category = widget.state.productsAdvanced.createCategory(
                    session: widget.state.session,
                    id: idCtrl.text.trim(),
                    name: nameCtrl.text.trim(),
                    marginBps: percent * 100,
                    at: DateTime.now().toUtc(),
                  );
                  var message = 'أُنشئ التصنيف ${category.id} «${category.name}» '
                      'بهامش ${category.marginBps ~/ 100}%';
                  final itemId = itemCtrl.text.trim();
                  if (itemId.isNotEmpty) {
                    widget.state.productsAdvanced.assignCategory(
                      session: widget.state.session,
                      productId: itemId,
                      categoryId: category.id,
                      at: DateTime.now().toUtc(),
                    );
                    final suggested = widget.state.productsAdvanced
                        .suggestedPriceFor(itemId);
                    message += ' — رُبط الصنف $itemId والسعر المقترح '
                        '${MoneyInput.format(suggested)}';
                  }
                  return message;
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

  void _showBarcodeDialog(ItemState item) {
    final codes = _barcodesOf(item.id);
    final newCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('باركودات الصنف — ${item.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (codes.isEmpty)
                  const Text('لا باركود مسجل — أضف واحداً أدناه، '
                    'وسيُطبع ملصقه بعد التسجيل فوراً.')
                else
                  // طباعة حقيقية 6.2.6: لكل باركود ملصق Code 39 قابل
                  // للمسح فعلاً (أشرطة ISO 16388 + النص المقروء + اسم
                  // الصنف) وزر نسخ — الملصق يُطبق مباشرة للطباعة.
                  for (final c in codes) ...[
                    BarcodeLabel(code: c, caption: '${item.id} — ${item.name}'),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton.icon(
                          key: ValueKey('copy-barcode-$c'),
                          onPressed: () async {
                            await Clipboard.setData(ClipboardData(text: c));
                            _showFeedback('نُسخ الباركود «$c» للحافظة', ok: true);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('نسخ'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                TextField(
                  controller: newCtrl,
                  decoration: const InputDecoration(
                    labelText: 'باركود جديد (أو اتركه فارغاً للتوليد الداخلي)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
            FilledButton.icon(
              onPressed: () {
                final result = widget.state.runOp('items-barcode', () {
                  final typed = newCtrl.text.trim();
                  if (typed.isEmpty) {
                    // توحيد التوليد الداخلي 6.2.0+59: عبر الخدمة المختبرة
                    // (ProductAdvancedService) حصراً — تولّد وتُسجّل وتُدقّق
                    // في سطر واحد، أُلغي التوليد المرتجل HB-<صنف>-<عدد>.
                    final generated = widget.state.productsAdvanced
                        .generateInternalBarcode(
                      session: widget.state.session,
                      itemId: item.id,
                      at: DateTime.now().toUtc(),
                    );
                    return 'وُلّد وسُجّل الباركود الداخلي «$generated» '
                        'للصنف ${item.id}';
                  }
                  widget.state.transfers.registerBarcode(
                    session: widget.state.session,
                    barcode: typed,
                    itemId: item.id,
                    at: DateTime.now().toUtc(),
                  );
                  return 'سُجّل الباركود «$typed» للصنف ${item.id}';
                });
                Navigator.of(ctx).pop();
                _showFeedback(result.message, ok: result.ok);
              },
              icon: const Icon(Icons.qr_code),
              label: const Text('تسجيل/توليد'),
            ),
          ],
        ),
      ),
    );
  }

  void _showStockTakeDialog(ItemState item) {
    final countCtrl = TextEditingController(text: '${item.qty}');
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('جرد العد الفعلي — ${item.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('رصيد الدفاتر: ${item.qty} ${item.unit}'),
              TextField(
                controller: countCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'الرصيد الفعلي المعدود',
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
                final result = widget.state.runOp('items-count', () {
                  final counted = int.tryParse(countCtrl.text.trim());
                  if (counted == null || counted < 0) {
                    throw ArgumentError('الرصيد المعدود رقم صحيح غير سالب');
                  }
                  final diff = counted - item.qty;
                  if (diff == 0) return 'الجرد مطابق — لا فرق يُقيَّد';
                  if (diff > 0) {
                    widget.state.inventory.receive(
                      itemId: item.id,
                      qty: diff,
                      unitCostMinor: item.costMinor,
                      currency: item.currency,
                      branchId: 1,
                      warehouseId: 1,
                      actor: widget.state.session.userId,
                      at: DateTime.now().toUtc(),
                      docRef: 'stock-take',
                    );
                    return 'زيادة جرد +$diff قُيّدت كاستلام جرد';
                  }
                  widget.state.inventory.issueForSale(
                    itemId: item.id,
                    qty: -diff,
                    branchId: 1,
                    warehouseId: 1,
                    at: DateTime.now().toUtc(),
                    docRef: 'stock-take',
                    actor: widget.state.session.userId,
                  );
                  return 'نقص جرد ${-diff} قُيّد كصرف جرد';
                });
                Navigator.of(ctx).pop();
                _showFeedback(result.message, ok: result.ok);
              },
              icon: const Icon(Icons.fact_check),
              label: const Text('ترحيل الجرد'),
            ),
          ],
        ),
      ),
    );
  }

  // ── الواجهة ──

  @override
  Widget build(BuildContext context) {
    final items = widget.state.items;
    final lowCount =
        items.where((i) => i.minQty > 0 && i.qty < i.minQty).length;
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
                  child: Text('الأصناف والمخزون',
                      style: Theme.of(context).textTheme.headlineSmall),
                ),
                if (lowCount > 0)
                  Chip(
                    avatar: const Icon(Icons.warning_amber,
                        size: 16, color: Colors.red),
                    label: Text('$lowCount تحت الحد',
                        style: const TextStyle(color: Colors.red)),
                    backgroundColor: Colors.red.shade50,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                FilledButton.icon(
                  onPressed: () => _openItemDialog(),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('إضافة'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    final item = _selectedItem(items);
                    if (item == null) {
                      _showFeedback('حدد صنفاً من الجدول أولاً', ok: false);
                      return;
                    }
                    _openItemDialog(existing: item);
                  },
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text('تعديل'),
                ),
                OutlinedButton.icon(
                  onPressed: _deactivate,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('حذف'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    final item = _selectedItem(items);
                    if (item == null) {
                      _showFeedback('حدد صنفاً من الجدول أولاً', ok: false);
                      return;
                    }
                    _showCostCard(item);
                  },
                  icon: const Icon(Icons.account_balance, size: 18),
                  label: const Text('بطاقة الكلفة'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    final item = _selectedItem(items);
                    if (item == null) {
                      _showFeedback('حدد صنفاً من الجدول أولاً', ok: false);
                      return;
                    }
                    _showMovements(item);
                  },
                  icon: const Icon(Icons.swap_vert, size: 18),
                  label: const Text('حركة المادة'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    final item = _selectedItem(items);
                    if (item == null) {
                      _showFeedback('حدد صنفاً من الجدول أولاً', ok: false);
                      return;
                    }
                    _showStockTakeDialog(item);
                  },
                  icon: const Icon(Icons.scale, size: 18),
                  label: const Text('موازين/جرد'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    // تفعيل الطباعة السلسة 6.2.6: بلا تحديد سابق يُطبع
                    // ملصق أول صنف حي بدل الردّ المسدّد — الزر يعمل دائماً.
                    final item = _selectedItem(items) ??
                        (items.isNotEmpty ? items.first : null);
                    if (item == null) {
                      _showFeedback('لا أصناف — أضف صنفاً أولاً', ok: false);
                      return;
                    }
                    _showBarcodeDialog(item);
                  },
                  icon: const Icon(Icons.qr_code, size: 18),
                  label: const Text('طباعة باركود'),
                ),
                // توحيد الميزات 6.2.0+59: التصنيفات بهامش القسم (T13)
                // ملموسة من الشاشة نفسها — والباركود الداخلي من حقل الباركود
                // الفارغ أعلاه عبر الخدمة المختبرة (بلا تكرار).
                OutlinedButton.icon(
                  onPressed: _openCategoryDialog,
                  icon: const Icon(Icons.category, size: 18),
                  label: const Text('تصنيف بهامش'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_feedback.isNotEmpty)
              Text(
                _feedback,
                style: TextStyle(
                  fontSize: 12,
                  color: _feedback.startsWith('حُفظ') ||
                          _feedback.startsWith('سُجّل') ||
                          _feedback.startsWith('حُذف') ||
                          _feedback.startsWith('زيادة') ||
                          _feedback.startsWith('نقص') ||
                          _feedback.startsWith('الجرد')
                      ? Colors.green.shade700
                      : Colors.red.shade700,
                ),
              ),
            const SizedBox(height: 4),
            if (items.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.inventory_2_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text(
                        'لا أصناف بعد',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'اضغط «إضافة» لتعريف أول صنف بأسعاره الثلاثة وحد الأدنى.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              // جدول كثيف قابل للتمرير الأفقي — عشرة أعمدة كاملة.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 36,
                  dataRowMinHeight: 34,
                  dataRowMaxHeight: 36,
                  columnSpacing: 14,
                  columns: const [
                    DataColumn(label: Text('الرقم', style: _colStyle)),
                    DataColumn(label: Text('الباركود', style: _colStyle)),
                    DataColumn(label: Text('الاسم', style: _colStyle)),
                    DataColumn(label: Text('الوحدة', style: _colStyle)),
                    DataColumn(label: Text('سعر المفرد', style: _colStyle)),
                    DataColumn(label: Text('سعر الجملة', style: _colStyle)),
                    DataColumn(label: Text('نصف الجملة', style: _colStyle)),
                    DataColumn(label: Text('الكلفة', style: _colStyle)),
                    DataColumn(label: Text('الكمية', style: _colStyle)),
                    DataColumn(label: Text('الحد الأدنى', style: _colStyle)),
                  ],
                  rows: [
                    for (final item in items)
                      DataRow(
                        selected: _selectedId == item.id,
                        onSelectChanged: (_) =>
                            setState(() => _selectedId = item.id),
                        cells: [
                          DataCell(Text(item.id, style: _cellStyle)),
                          DataCell(Text(
                            _barcodesOf(item.id).join(' , '),
                            style: _cellStyle,
                          )),
                          DataCell(Text(item.name, style: _cellStyle)),
                          DataCell(Text(item.unit, style: _cellStyle)),
                          DataCell(Text(
                            item.retailPriceMinor > 0
                                ? MoneyInput.format(item.retailPriceMinor)
                                : '—',
                            style: _cellStyle,
                          )),
                          DataCell(Text(
                            item.wholesalePriceMinor > 0
                                ? MoneyInput.format(item.wholesalePriceMinor)
                                : '—',
                            style: _cellStyle,
                          )),
                          DataCell(Text(
                            item.halfWholesalePriceMinor > 0
                                ? MoneyInput.format(item.halfWholesalePriceMinor)
                                : '—',
                            style: _cellStyle,
                          )),
                          DataCell(Text(
                            MoneyInput.format(item.costMinor),
                            style: _cellStyle,
                          )),
                          DataCell(Text(
                            item.minQty > 0 && item.qty < item.minQty
                                ? '${item.qty} !'
                                : '${item.qty}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: item.minQty > 0 && item.qty < item.minQty
                                  ? Colors.red
                                  : null,
                            ),
                          )),
                          DataCell(Text(
                            item.minQty > 0 ? '${item.minQty}' : '—',
                            style: _cellStyle,
                          )),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  ItemState? _selectedItem(List<ItemState> items) {
    final id = _selectedId;
    if (id == null) return null;
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  static const _colStyle = TextStyle(fontSize: 11, fontWeight: FontWeight.bold);
  static const _cellStyle = TextStyle(fontSize: 12);
}
