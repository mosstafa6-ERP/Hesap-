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
import '../widgets/app_ui.dart';
import '../widgets/barcode_label.dart';

class ItemsScreen extends StatefulWidget {
  final AppState state;

  const ItemsScreen({super.key, required this.state});

  @override
  State<ItemsScreen> createState() => _ItemsScreenState();
}

class _ItemsScreenState extends State<ItemsScreen> {
  String? _selectedId;

  /// شريط البحث والفلترة — طبقة عرض حصراً فوق قائمة الأصناف الحية.
  final _searchCtrl = TextEditingController();
  String _filter = 'all'; // all | low | weight

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// التغذية الراجعة الموحدة — SnackBar بدل نص دائم يشغل مساحة الشاشة.
  void _showFeedback(String message, {bool ok = true}) {
    if (mounted) {
      showSnack(context, message, ok: ok);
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
    final fixedPriceCtrl = TextEditingController(
        text: existing != null && existing.fixedSellingPriceMinor > 0
            ? MoneyInput.format(existing.fixedSellingPriceMinor)
            : '');
    bool fixedOn = existing?.isFixedPrice ?? false;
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
                const SizedBox(height: 4),
                // محرك التسعير الثابت (6.6.0): السعر الثابت لا يتحرك مع سعر
                // الصرف ويتجاوز سعر المفرد في نقطة البيع، والهامش يُحسب عليه
                // مع إنذار الهامش السالب — التفعيل يتطلب سعراً أكبر من صفر.
                StatefulBuilder(
                  builder: (ctx, setFixed) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text(
                            'سعر بيع ثابت (لا يتحرك مع سعر الصرف)'),
                        subtitle: const Text(
                            'عند تفعيله يتجاوز سعر المفرد في نقطة البيع'),
                        value: fixedOn,
                        onChanged: (v) => setFixed(() => fixedOn = v),
                      ),
                      if (fixedOn)
                        TextField(
                          key: const ValueKey('item-fixed-price'),
                          controller: fixedPriceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'سعر البيع الثابت (ل.س)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                    ],
                  ),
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
                  final fixedPrice =
                      MoneyInput.parseToMinor(fixedPriceCtrl.text) ?? 0;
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
                    isFixedPrice: fixedOn,
                    fixedSellingPriceMinor: fixedPrice,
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
                  // الهامش على السعر الفعلي المعروض (الثابت عند التفعيل) —
                  // والهامش السالب إنذار للعرض لا قرار منع.
                  final effective = item.effectiveSellingPriceMinor;
                  final margin = effective - item.costMinor;
                  final warning = effective > 0 && margin < 0
                      ? ' — تحذير: هامش سالب!'
                      : '';
                  final fixedNote = item.hasFixedPrice
                      ? ' بسعر ثابت ${MoneyInput.format(item.fixedSellingPriceMinor)}'
                      : '';
                  return 'حُفظ الصنف «${item.name}» بأسعاره الثلاثة'
                      '$fixedNote$warning';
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

  /// تنفيذ الحذف المنطقي عبر الخدمة نفسها — المسار والقيدان كما هما.
  void _performDeactivate(ItemState item) {
    final result = widget.state.runOp('items-deactivate', () {
      final updated = widget.state.inventory.deactivateItem(
        itemId: item.id,
        by: widget.state.session.userId,
        reason: 'حذف من شاشة الأصناف',
      );
      return 'حُذف الصنف «${updated.name}» حذفاً منطقياً (يبقى بسجلاته)';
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
    final lowCount = items
        .where((i) => !i.isDeleted && i.minQty > 0 && i.qty < i.minQty)
        .length;
    final isWide = MediaQuery.of(context).size.width >= 700;
    // الفلترة والبحث — عرضية حصراً فوق القائمة الحية بلا أي تعديل بيانات.
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = [
      for (final item in items)
        if (!item.isDeleted)
          if (query.isEmpty ||
              item.name.toLowerCase().contains(query) ||
              item.id.toLowerCase().contains(query) ||
              _barcodesOf(item.id)
                  .any((b) => b.toLowerCase().contains(query)))
            if (_filter == 'all' ||
                (_filter == 'low' &&
                    item.minQty > 0 &&
                    item.qty < item.minQty) ||
                (_filter == 'weight' && _isWeightUnit(item.unit)))
              item,
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // زر «إضافة صنف» العائم — نموذج الإضافة/التعديل في نافذة منبثقة.
        floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('items-add-fab'),
          onPressed: () => _openItemDialog(),
          icon: const Icon(Icons.add),
          label: const Text('إضافة صنف'),
        ),
        body: Column(
          children: [
            // شريط الأدوات العلوي: البحث + رقائق الفلترة + عدّاد تحت الحد
            // بدل صف الكبسولات السبعة الذي كان يشغل نص الشاشة.
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('الأصناف والمخزون',
                            style:
                                Theme.of(context).textTheme.headlineSmall),
                      ),
                      if (lowCount > 0)
                        Chip(
                          avatar: const Icon(Icons.warning_amber,
                              size: 16, color: Colors.red),
                          label: Text('$lowCount تحت الحد',
                              style:
                                  const TextStyle(color: Colors.red)),
                          backgroundColor: Colors.red.shade50,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey('items-search'),
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'بحث بالاسم أو الرقم أو الباركود',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Wrap لا Row: الرقائق تلتف للسطر الثاني على 360 بدل
                  // أي فيض أفقي إطلاقاً.
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _filterChip('الكل', 'all'),
                      _filterChip('تحت حد الطلب', 'low'),
                      _filterChip('وحدات الوزن', 'weight'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: filtered.isEmpty
                  ? SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        children: [
                          const Icon(Icons.inventory_2_outlined, size: 40),
                          const SizedBox(height: 8),
                          const Text(
                            'لا أصناف مطابقة',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'استخدم زر «إضافة صنف» العائم لتعريف أول صنف '
                            'بأسعاره الثلاثة وحد الأدنى، أو عدّل البحث والفلترة.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    )
                  : isWide
                      // العريض: جدول كثيف قابل للتمرير الأفقي — عشرة أعمدة.
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(12),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              headingRowHeight: 36,
                              dataRowMinHeight: 34,
                              dataRowMaxHeight: 36,
                              columnSpacing: 14,
                              columns: const [
                                DataColumn(
                                    label: Text('الرقم', style: _colStyle)),
                                DataColumn(
                                    label: Text('الباركود', style: _colStyle)),
                                DataColumn(
                                    label: Text('الاسم', style: _colStyle)),
                                DataColumn(
                                    label: Text('الوحدة', style: _colStyle)),
                                DataColumn(
                                    label:
                                        Text('سعر المفرد', style: _colStyle)),
                                DataColumn(
                                    label:
                                        Text('سعر الجملة', style: _colStyle)),
                                DataColumn(
                                    label:
                                        Text('نصف الجملة', style: _colStyle)),
                                DataColumn(
                                    label: Text('الكلفة', style: _colStyle)),
                                DataColumn(
                                    label: Text('الكمية', style: _colStyle)),
                                DataColumn(
                                    label:
                                        Text('الحد الأدنى', style: _colStyle)),
                              ],
                              rows: [
                                for (final item in filtered)
                                  DataRow(
                                    selected: _selectedId == item.id,
                                    onSelectChanged: (_) {
                                      setState(() => _selectedId = item.id);
                                      _openItemDetailsSheet(item);
                                    },
                                    cells: [
                                      DataCell(
                                          Text(item.id, style: _cellStyle)),
                                      DataCell(Text(
                                        _barcodesOf(item.id).join(' , '),
                                        style: _cellStyle,
                                      )),
                                      DataCell(Text(item.name,
                                          style: _cellStyle)),
                                      DataCell(Text(item.unit,
                                          style: _cellStyle)),
                                      DataCell(Text(
                                        item.retailPriceMinor > 0
                                            ? MoneyInput.format(
                                                item.retailPriceMinor)
                                            : '—',
                                        style: _cellStyle,
                                      )),
                                      DataCell(Text(
                                        item.wholesalePriceMinor > 0
                                            ? MoneyInput.format(
                                                item.wholesalePriceMinor)
                                            : '—',
                                        style: _cellStyle,
                                      )),
                                      DataCell(Text(
                                        item.halfWholesalePriceMinor > 0
                                            ? MoneyInput.format(
                                                item.halfWholesalePriceMinor)
                                            : '—',
                                        style: _cellStyle,
                                      )),
                                      DataCell(Text(
                                        MoneyInput.format(item.costMinor),
                                        style: _cellStyle,
                                      )),
                                      DataCell(Text(
                                        item.minQty > 0 &&
                                                item.qty < item.minQty
                                            ? '${item.qty} !'
                                            : '${item.qty}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: item.minQty > 0 &&
                                                  item.qty < item.minQty
                                              ? Colors.red
                                              : null,
                                        ),
                                      )),
                                      DataCell(Text(
                                        item.minQty > 0
                                            ? '${item.minQty}'
                                            : '—',
                                        style: _cellStyle,
                                      )),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        )
                      // الهاتف: بطاقات أصناف مضغوطة — لا تمرير أفقي إطلاقاً.
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 84),
                          itemCount: filtered.length,
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final low =
                                item.minQty > 0 && item.qty < item.minQty;
                            final barcodes = _barcodesOf(item.id);
                            return Card(
                              margin:
                                  const EdgeInsets.symmetric(vertical: 4),
                              child: InkWell(
                                key: ValueKey('item-card-${item.id}'),
                                borderRadius: BorderRadius.circular(12),
                                onTap: () {
                                  setState(() => _selectedId = item.id);
                                  _openItemDetailsSheet(item);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${item.name} (${item.id})',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ),
                                          Chip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            label: Text(
                                              '${item.qty} ${item.unit}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color:
                                                    low ? Colors.red : null,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            backgroundColor: low
                                                ? Colors.red.shade50
                                                : Colors.green.shade50,
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'مفرد: ${item.retailPriceMinor > 0 ? MoneyInput.format(item.retailPriceMinor) : "—"}'
                                        ' • جملة: ${item.wholesalePriceMinor > 0 ? MoneyInput.format(item.wholesalePriceMinor) : "—"}'
                                        ' • كلفة: ${MoneyInput.format(item.costMinor)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            const TextStyle(fontSize: 11),
                                      ),
                                      Text(
                                        barcodes.isEmpty
                                            ? 'لا باركود مسجل'
                                            : 'باركود: ${barcodes.join(" • ")}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.color,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }

  static bool _isWeightUnit(String unit) =>
      unit == 'كيلوغرام' || unit == 'غرام' || unit == 'كيلو';

  /// رقاقة الفلترة — الكل / تحت حد الطلب / وحدات الوزن.
  Widget _filterChip(String label, String value) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: _filter == value,
      onSelected: (_) => setState(() => _filter = value),
    );
  }

  /// نافذة تفاصيل الصنف — ملخص البيانات والأزرار الفرعية السبعة
  /// (تعديل، حذف منطقي بتأكيد، حركة المادة، بطاقة الكلفة، جرد، طباعة
  /// باركود، تصنيف بهامش) كلها من نافذة واحدة بدل صف كبسولات طويل.
  void _openItemDetailsSheet(ItemState item) {
    final barcodes = _barcodesOf(item.id);
    AppSheet.show<void>(
      context,
      title: '${item.name} (${item.id})',
      initialHeight: 0.62,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'الوحدة: ${item.unit} • الكمية: ${item.qty} • '
            'الحد الأدنى: ${item.minQty > 0 ? item.minQty : "—"}\n'
            'مفرد: ${item.retailPriceMinor > 0 ? MoneyInput.format(item.retailPriceMinor) : "—"} • '
            'جملة: ${item.wholesalePriceMinor > 0 ? MoneyInput.format(item.wholesalePriceMinor) : "—"} • '
            'نصف الجملة: ${item.halfWholesalePriceMinor > 0 ? MoneyInput.format(item.halfWholesalePriceMinor) : "—"} • '
            'الكلفة: ${MoneyInput.format(item.costMinor)}',
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
          Text(
            barcodes.isEmpty
                ? 'الباركودات: لا باركود مسجل'
                : 'الباركودات: ${barcodes.join(" • ")}',
            style: const TextStyle(fontSize: 12),
          ),
          const Divider(height: 20),
          ListTile(
            key: const ValueKey('item-action-edit'),
            leading: const Icon(Icons.edit),
            title: const Text('تعديل الصنف'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openItemDialog(existing: item);
            },
          ),
          ListTile(
            key: const ValueKey('item-action-delete'),
            leading: Icon(Icons.delete_outline, color: Colors.red.shade700),
            title: Text('حذف منطقي (إيقاف بيع)',
                style: TextStyle(color: Colors.red.shade700)),
            onTap: () {
              Navigator.of(ctx).pop();
              _confirmDeactivate(item);
            },
          ),
          ListTile(
            key: const ValueKey('item-action-movements'),
            leading: const Icon(Icons.swap_vert),
            title: const Text('حركة المادة'),
            onTap: () {
              Navigator.of(ctx).pop();
              _showMovements(item);
            },
          ),
          ListTile(
            key: const ValueKey('item-action-cost'),
            leading: const Icon(Icons.account_balance),
            title: const Text('بطاقة الكلفة'),
            onTap: () {
              Navigator.of(ctx).pop();
              _showCostCard(item);
            },
          ),
          ListTile(
            key: const ValueKey('item-action-count'),
            leading: const Icon(Icons.scale),
            title: const Text('جرد / موازين'),
            onTap: () {
              Navigator.of(ctx).pop();
              _showStockTakeDialog(item);
            },
          ),
          ListTile(
            key: const ValueKey('item-action-barcode'),
            leading: const Icon(Icons.qr_code),
            title: const Text('طباعة باركود'),
            onTap: () {
              Navigator.of(ctx).pop();
              _showBarcodeDialog(item);
            },
          ),
          ListTile(
            key: const ValueKey('item-action-category'),
            leading: const Icon(Icons.category),
            title: const Text('تصنيف بهامش ربح'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openCategoryDialog();
            },
          ),
        ],
      ),
    );
  }

  /// تأكيد الحذف المنطقي ثم تنفيذه — نفس الخدمة والمسار السابق حرفياً.
  Future<void> _confirmDeactivate(ItemState item) async {
    final ok = await AppConfirmDialog.show(
      context,
      title: 'حذف منطقي للصنف',
      message:
          'سيُوقَف بيع «${item.name} (${item.id})» من كل الشاشات مع الإبقاء '
          'على كل قيوده وحركاته السابقة — هل تريد المتابعة؟',
      confirmLabel: 'حذف منطقي',
      danger: true,
    );
    if (!ok) return;
    if (!mounted) return;
    _performDeactivate(item);
  }

  static const _colStyle = TextStyle(fontSize: 11, fontWeight: FontWeight.bold);
  static const _cellStyle = TextStyle(fontSize: 12);
}
