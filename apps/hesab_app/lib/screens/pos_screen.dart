/// شاشة نقطة البيع الاحترافية — «بيع أسرع بالباركود وتعدد طرق الدفع».
///
/// البنية من أعلى إلى أسفل:
/// 1. حقل الباركود في الأعلى (Enter/تم → إضافة للسلة فوراً — دعم قارئات
///    USB/بلوتوث Keyboard Wedge التي تُدخل الرقم وتضغط Enter).
/// 2. سلة الفاتورة: الصنف، الوحدة، الكمية، السعر، الخصم، الإجمالي —
///    والنقر على سطر يحدده للتعديل بلوحة الأرقام.
/// 3. لوحة أرقام (Keypad): كمية/سعر/خصم بوضعين سريعين للأصابع.
/// 4. أزرار سريعة: بيع/دفع، تعليق الفاتورة، استعادة المعلقة، مرتجع،
///    سند قبض، سند صرف، فتح درج النقدية، آجل، بطاقة/بنك.
/// 5. حقول البيع اليدوي (معرّف الصنف/الكمية/السعر) وزر التنفيذ الكبير —
///    محفوظان بنصوصهما الحرفية لتوافق مسار البيع السريع القائم.
/// 6. نافذة الدفع متعددة الطرق: نقدي / شبكة / آجل / نقدي+آجل مع حساب
///    الباقي واختيار العميل والصندوق.
///
/// البيع بالوزن: صنف وحدته «كيلوغرام» أو «غرام» يُدخل بالغرام وسعره
/// بالكيلو — يُحوَّل داخلياً إلى سعر الغرام الواحد بالوحدة المصغرة فيمر
/// عبر النواة الصحيحة بلا أي كسر عشري.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

/// سطر في سلة نقطة البيع.
class _CartLine {
  final String itemId;
  final String name;
  final String unit;
  final int qty;

  /// سعر الوحدة المُقيَّد بالوحدة المصغرة (للوزن: سعر الغرام الواحد).
  final int unitPriceMinor;
  final int discountMinor;
  final bool byWeight;

  const _CartLine({
    required this.itemId,
    required this.name,
    required this.unit,
    required this.qty,
    required this.unitPriceMinor,
    this.discountMinor = 0,
    this.byWeight = false,
  });

  int get lineTotalMinor => qty * unitPriceMinor - discountMinor;

  _CartLine copyWith({int? qty, int? unitPriceMinor, int? discountMinor}) =>
      _CartLine(
        itemId: itemId,
        name: name,
        unit: unit,
        qty: qty ?? this.qty,
        unitPriceMinor: unitPriceMinor ?? this.unitPriceMinor,
        discountMinor: discountMinor ?? this.discountMinor,
        byWeight: byWeight,
      );
}

/// طريقة الدفع في نافذة الدفع.
enum _PayMode { cash, card, credit, mixed }

class PosScreen extends StatefulWidget {
  final AppState state;

  const PosScreen({super.key, required this.state});

  @override
  State<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends State<PosScreen> {
  final _barcodeCtrl = TextEditingController();
  final _itemCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _priceCtrl = TextEditingController();
  final _focusBarcode = FocusNode();
  String _registerId = 'R-SYP';
  String _feedback = '';
  final List<_CartLine> _cart = [];
  final List<List<_CartLine>> _heldInvoices = [];
  int? _selectedLine;
  _KeypadMode _keypadMode = _KeypadMode.qty;

  @override
  void dispose() {
    _barcodeCtrl.dispose();
    _itemCtrl.dispose();
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    _focusBarcode.dispose();
    super.dispose();
  }

  // ── الباركود والسلة ──

  /// إضافة صنف بالباركود — مسار قارئ الباركود الفعلي (Enter يضيف فوراً).
  /// الباركود المجهول لم يبق طريقاً مسدوداً (6.2.6): يفتح فوراً نافذة
  /// الربط الفوري لتسجيله على صنف من التطبيق نفسه ثم يضاف للسلة.
  void _addByBarcode(String barcode) {
    final code = barcode.trim();
    if (code.isEmpty) return;
    final itemId = widget.state.transfers.findByBarcode(code);
    setState(() => _feedback = '');
    if (itemId == null) {
      _showBindBarcodeDialog(code);
      return;
    }
    final item = widget.state.db.items[itemId];
    if (item == null || item.isDeleted) {
      setState(() => _feedback = 'الصنف «$itemId» غير متاح');
      return;
    }
    final byWeight = _isWeightUnit(item.unit);
    // سعر المفرد المعيّن افتراضياً؛ للوزن: سعر الغرام = سعر الكيلو ÷ 1000.
    var unitPrice = item.retailPriceMinor;
    if (byWeight) unitPrice = item.retailPriceMinor > 0
        ? item.retailPriceMinor ~/ 1000
        : 0;
    setState(() {
      _cart.add(_CartLine(
        itemId: item.id,
        name: item.name,
        unit: byWeight ? 'غرام' : item.unit,
        qty: byWeight ? 500 : 1,
        unitPriceMinor: unitPrice,
        byWeight: byWeight,
      ));
      _selectedLine = _cart.length - 1;
      _feedback = 'أُضيف «${item.name}» إلى السلة';
      _barcodeCtrl.clear();
    });
    _focusBarcode.requestFocus();
  }

  static bool _isWeightUnit(String unit) =>
      unit == 'كيلوغرام' || unit == 'غرام' || unit == 'كيلو';

  // ── ربط الباركود المجهول فوراً من نقطة البيع ──

  /// نافذة ربط باركود مجهول بصنف من الشاشة نفسها (6.2.6).
  /// المسار عبر الخدمة المختبرة حصراً (registerItemBarcode داخل runOp)
  /// — بعد الربط الناجح يُضاف الصنف للسلة مباشرة فلا يفقد الكاشير
  /// إيقاع البيع، وباركود المستقبل للصنف نفسه يعمل فوراً.
  void _showBindBarcodeDialog(String code) {
    final items = widget.state.items.where((i) => !i.isDeleted).toList();
    String? selectedItemId = items.isNotEmpty ? items.first.id : null;
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: Text('باركود غير مسجّل — $code'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'الباركود «$code» غير مرتبط بأي صنف — اختر الصنف '
                  'لربطه فوراً وسيُضاف للسلة بعد الربط.',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: const ValueKey('bind-item-pick'),
                  value: selectedItemId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'الصنف المراد ربط الباركود به',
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
                  onChanged: (v) =>
                      setDialogState(() => selectedItemId = v),
                ),
              ],
            ),
            actions: [
              TextButton(
                key: const ValueKey('bind-cancel'),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton.icon(
                key: const ValueKey('bind-confirm'),
                onPressed: selectedItemId == null
                    ? null
                    : () {
                      final target = selectedItemId!;
                      final result = widget.state.runOp('pos-bind-barcode', () {
                        widget.state.productsAdvanced.registerItemBarcode(
                          session: widget.state.session,
                          barcode: code,
                          itemId: target,
                          at: DateTime.now().toUtc(),
                        );
                        return 'رُبط الباركود «$code» بالصنف $target';
                      });
                      Navigator.of(ctx).pop();
                      if (result.ok) {
                        // إعادة الإضافة بعد الربط الناجح — الصنف يدخل السلة.
                        _addByBarcode(code);
                      }
                      // الرسالة المجمعة — الربط والإضافة معاً صريحتان.
                      setState(() => _feedback = result.ok
                          ? '${result.message} — أُضيف للسلة'
                          : result.message);
                    },
                icon: const Icon(Icons.link, size: 18),
                label: const Text('ربط وإضافة'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int get _cartTotalMinor =>
      _cart.fold(0, (acc, l) => acc + l.lineTotalMinor);

  void _removeLine(int index) {
    setState(() {
      _cart.removeAt(index);
      _selectedLine = null;
    });
  }

  /// لوحة الأرقام: إلحاق رقم بالقيمة المحددة (كمية/سعر/خصم) للسطر المحدد.
  void _keypadDigit(String digit, _KeypadMode mode) {
    if (_selectedLine == null || _selectedLine! >= _cart.length) return;
    final line = _cart[_selectedLine!];
    setState(() {
      switch (mode) {
        case _KeypadMode.qty:
          final current = line.qty == 0 ? '' : '${line.qty}';
          final next = int.tryParse('$current$digit') ?? line.qty;
          _cart[_selectedLine!] = line.copyWith(qty: next);
        case _KeypadMode.price:
          // الإدخال بالوحدة الظاهرة (سعر الغرام للوزن) — قيمة مصغرة ×100.
          final currentMinor = line.unitPriceMinor ~/ 100;
          final next = int.tryParse('${currentMinor == 0 ? '' : currentMinor}$digit') ?? 0;
          _cart[_selectedLine!] =
              line.copyWith(unitPriceMinor: next * 100);
        case _KeypadMode.discount:
          final currentMinor = line.discountMinor ~/ 100;
          final next = int.tryParse('${currentMinor == 0 ? '' : currentMinor}$digit') ?? 0;
          _cart[_selectedLine!] = line.copyWith(discountMinor: next * 100);
      }
    });
  }

  void _keypadBackspace(_KeypadMode mode) {
    if (_selectedLine == null || _selectedLine! >= _cart.length) return;
    final line = _cart[_selectedLine!];
    setState(() {
      switch (mode) {
        case _KeypadMode.qty:
          final s = '${line.qty}';
          final next = s.length > 1 ? int.tryParse(s.substring(0, s.length - 1)) ?? 0 : 0;
          _cart[_selectedLine!] = line.copyWith(qty: next);
        case _KeypadMode.price:
          final currentMinor = line.unitPriceMinor ~/ 100;
          final s = currentMinor == 0 ? '' : '$currentMinor';
          final next = s.length > 1 ? int.tryParse(s.substring(0, s.length - 1)) ?? 0 : 0;
          _cart[_selectedLine!] = line.copyWith(unitPriceMinor: next * 100);
        case _KeypadMode.discount:
          final currentMinor = line.discountMinor ~/ 100;
          final s = currentMinor == 0 ? '' : '$currentMinor';
          final next = s.length > 1 ? int.tryParse(s.substring(0, s.length - 1)) ?? 0 : 0;
          _cart[_selectedLine!] = line.copyWith(discountMinor: next * 100);
      }
    });
  }

  // ── تنفيذ البيع ──

  /// أسطر النواة من السلة — itemId وqty وunitPriceMinor جاهزة للخدمة.
  List<({String itemId, int qty, int unitPriceMinor})> _coreLines() => [
        for (final l in _cart)
          (itemId: l.itemId, qty: l.qty, unitPriceMinor: l.unitPriceMinor),
      ];

  void _sellManual() {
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

  /// بيع السلة عبر نافذة الدفع متعددة الطرق.
  void _payWithMode(_PayMode mode, {String? customerId, int? cashPortionMinor}) {
    final result = widget.state.runOp('pos-cart-pay', () {
      if (_cart.isEmpty) throw StateError('السلة فارغة — أضف صنفاً أولاً');
      final lines = _coreLines();
      final at = DateTime.now().toUtc();
      switch (mode) {
        case _PayMode.cash || _PayMode.card:
          final invoice = widget.state.sales.sellCash(
            session: widget.state.session,
            items: lines,
            registerId: _registerId,
            branchId: 1,
            warehouseId: 1,
            at: at,
          );
          return mode == _PayMode.card
              ? 'تم البيع بالبطاقة: ${invoice.id} بمبلغ '
                  '${MoneyInput.format(invoice.totalMinor)}'
              : 'تم البيع: ${invoice.id} بمبلغ ${MoneyInput.format(invoice.totalMinor)}';
        case _PayMode.credit:
          if (customerId == null || customerId.isEmpty) {
            throw ArgumentError('البيع الآجل يتطلب اختيار العميل');
          }
          final invoice = widget.state.sales.sellCredit(
            session: widget.state.session,
            items: lines,
            customerId: customerId,
            branchId: 1,
            warehouseId: 1,
            at: at,
          );
          return 'فاتورة آجلة: ${invoice.id} بمبلغ '
              '${MoneyInput.format(invoice.totalMinor)} على العميل $customerId';
        case _PayMode.mixed:
          if (customerId == null || customerId.isEmpty) {
            throw ArgumentError('الدفع المختلط يتطلب اختيار العميل');
          }
          if (cashPortionMinor == null || cashPortionMinor <= 0) {
            throw ArgumentError('حدد المبلغ النقدي المحصّل الآن');
          }
          if (cashPortionMinor > _cartTotalMinor) {
            throw ArgumentError('المبلغ النقدي يتجاوز إجمالي الفاتورة');
          }
          // الدفعة النقدية الآن سند قبض على الصندوق **على ذمة العميل**
          // (credit حساب الذمة لا capital-deposit) — ثم فاتورة ائتمانية
          // بالإجمالي كاملاً: فيصافي مديونية العميل = الإجمالي − المحصّل
          // الآن حصراً، ولا مضاعفة للجزء النقدي بين الصندوق والذمة.
          widget.state.cash.deposit(
            session: widget.state.session,
            registerId: _registerId,
            amountMinor: cashPortionMinor,
            memo: 'دفعة نقدية عند بيع آجل — العميل $customerId',
            at: at,
            account: 'accounts-receivable-$customerId',
          );
          final invoice = widget.state.sales.sellCredit(
            session: widget.state.session,
            items: lines,
            customerId: customerId,
            branchId: 1,
            warehouseId: 1,
            at: at,
          );
          return 'فاتورة آجلة ${invoice.id} — حُصّل الآن '
              '${MoneyInput.format(cashPortionMinor)} والباقي '
              '${MoneyInput.format(_cartTotalMinor - cashPortionMinor)}';
      }
    });
    if (result.ok) {
      setState(() {
        _feedback = result.message;
        _cart.clear();
        _selectedLine = null;
      });
    } else {
      setState(() => _feedback = result.message);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message), backgroundColor: Colors.red.shade700),
      );
    }
  }

  // ── الأزرار السريعة ──

  void _holdInvoice() {
    if (_cart.isEmpty) {
      setState(() => _feedback = 'لا فاتورة لتعليقها — السلة فارغة');
      return;
    }
    setState(() {
      _heldInvoices.add(List<_CartLine>.from(_cart));
      _cart.clear();
      _selectedLine = null;
      _feedback = 'عُلّقت الفاتورة (${_heldInvoices.length} معلقة)';
    });
  }

  void _resumeHeld() {
    if (_heldInvoices.isEmpty) {
      setState(() => _feedback = 'لا فواتير معلقة');
      return;
    }
    setState(() {
      _cart
        ..clear()
        ..addAll(_heldInvoices.removeLast());
      _selectedLine = null;
      _feedback = 'استُعيدت الفاتورة المعلقة';
    });
  }

  void _showRefundDialog() {
    final invoices = widget.state.invoices;
    final invCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('مرتجع بيع'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (invoices.isEmpty)
                  const Text('لا فواتير بعد — المرتجع يحتاج فاتورة بيع قائمة.')
                else ...[
                  Text('آخر فاتورة: ${invoices.first.id} '
                      '(${invoices.first.lines.length} أسطر)'),
                  const SizedBox(height: 10),
                  TextField(
                    controller: invCtrl,
                    decoration: const InputDecoration(
                      labelText: 'رقم الفاتورة',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'الكمية المرتجعة من السطر الأول',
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
            if (invoices.isNotEmpty)
              FilledButton.icon(
                onPressed: () {
                  final result = widget.state.runOp('pos-refund', () {
                    final qty = int.tryParse(qtyCtrl.text.trim());
                    if (qty == null || qty <= 0) {
                      throw ArgumentError('الكمية رقم صحيح موجب');
                    }
                    final ret = widget.state.returnsService.createSaleReturn(
                      session: widget.state.session,
                      actor: widget.state.session.userId,
                      invoiceId: invCtrl.text.trim(),
                      lines: [SaleReturnLineInput(lineIndex: 0, qty: qty)],
                      reason: 'مرتجع من نقطة البيع',
                      at: DateTime.now().toUtc(),
                      branchId: 1,
                      warehouseId: 1,
                    );
                    // إكمال دورة المرتجع النقدي: على فاتورة نقدية مسددة
                    // (زبون عابر) يُرد المبلغ فعلياً من الصندوق الذي حصّلها —
                    // قيد الرد يدين «مردود الزبون العابر» فيصفّي الالتزام
                    // بدل بقائه دائناً معلقاً بلا تسوية أبداً. الفاتورة
                    // الآجلة لا تُرد نقداً — الذمة خُفّضت في قيد المرتجع.
                    var refundedNote = '';
                    final original =
                        widget.state.db.salesInvoices[invCtrl.text.trim()];
                    if (original != null &&
                        original.status == SalesInvoiceStatus.paid &&
                        original.registerId != null) {
                      final r = widget.state.cash.withdraw(
                        session: widget.state.session,
                        registerId: original.registerId!,
                        amountMinor: ret.totalReceivableMinor,
                        memo: 'رد نقدي لمرتجع ${ret.id} على فاتورة ${original.id}',
                        at: DateTime.now().toUtc(),
                        account: 'walkin_returns_payable',
                      );
                      refundedNote = ' وردّ ${MoneyInput.format(ret.totalReceivableMinor)} '
                          'نقداً (${MoneyInput.format(r.balanceMinor)})';
                    }
                    return 'تم المرتجع: ${ret.id}$refundedNote';
                  });
                  Navigator.of(ctx).pop();
                  setState(() => _feedback = result.message);
                  if (!result.ok) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                          content: Text(result.message),
                          backgroundColor: Colors.red.shade700),
                    );
                  }
                },
                icon: const Icon(Icons.undo),
                label: const Text('تنفيذ المرتجع'),
              ),
          ],
        ),
      ),
    );
  }

  void _showVoucherDialog({required bool receipt}) {
    final amountCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(receipt ? 'سند قبض' : 'سند صرف'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: receipt ? 'المبلغ المقبوض' : 'المبلغ المصروف',
                  border: const OutlineInputBorder(),
                  suffixText: 'ل.س',
                ),
              ),
              const SizedBox(height: 8),
              Text('الصندوق: ${widget.state.db.cashRegisters[_registerId]?.name ?? _registerId}'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () {
                final result = widget.state.runOp('pos-voucher', () {
                  final amount = MoneyInput.parseToMinor(amountCtrl.text);
                  if (amount == null || amount <= 0) {
                    throw ArgumentError('المبلغ إلزامي وموجب');
                  }
                  final at = DateTime.now().toUtc();
                  final memo = receipt ? 'سند قبض من نقطة البيع' : 'سند صرف من نقطة البيع';
                  final r = receipt
                      ? widget.state.cash.deposit(
                          session: widget.state.session,
                          registerId: _registerId,
                          amountMinor: amount,
                          memo: memo,
                          at: at,
                        )
                      : widget.state.cash.withdraw(
                          session: widget.state.session,
                          registerId: _registerId,
                          amountMinor: amount,
                          memo: memo,
                          at: at,
                        );
                  return '${receipt ? "سند القبض" : "سند الصرف"} نُفّذ — رصيد '
                      'الصندوق ${MoneyInput.format(r.balanceMinor)}';
                });
                Navigator.of(ctx).pop();
                setState(() => _feedback = result.message);
                if (!result.ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(result.message),
                        backgroundColor: Colors.red.shade700),
                  );
                }
              },
              icon: Icon(receipt ? Icons.download : Icons.upload),
              label: const Text('تنفيذ'),
            ),
          ],
        ),
      ),
    );
  }

  void _showDrawerDialog() {
    final registers = widget.state.registers;
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('فتح درج النقدية — أرصدة الصناديق'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final r in registers)
                ListTile(
                  leading: Icon(
                    r.currencyCode == 'USD' ? Icons.attach_money : Icons.payments,
                    color: Colors.blue.shade700,
                  ),
                  title: Text(r.name),
                  trailing: Text(MoneyInput.format(r.balanceMinor)),
                ),
              if (registers.isEmpty) const Text('لا صناديق نشطة.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق الدرج'),
            ),
          ],
        ),
      ),
    );
  }

  void _showPaymentDialog({_PayMode initialMode = _PayMode.cash}) {
    if (_cart.isEmpty) {
      setState(() => _feedback = 'السلة فارغة — امسح باركوداً أو أضف صنفاً');
      return;
    }
    var mode = initialMode;
    String? customerId;
    final cashCtrl = TextEditingController(
        text: MoneyInput.format(_cartTotalMinor));
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final total = _cartTotalMinor;
          int? cashPortion;
          try {
            final parsed = MoneyInput.parseToMinor(cashCtrl.text);
            if (parsed != null) cashPortion = parsed;
          } on ArgumentError {
            cashPortion = null;
          }
          final remaining =
              mode == _PayMode.mixed && cashPortion != null ? total - cashPortion : null;
          return Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('الدفع — نقدي + شبكة + آجل'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'الإجمالي: ${MoneyInput.format(total)} ل.س',
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final m in _PayMode.values)
                          ChoiceChip(
                            label: Text(switch (m) {
                              _PayMode.cash => 'نقدي',
                              _PayMode.card => 'شبكة/بطاقة',
                              _PayMode.credit => 'آجل',
                              _PayMode.mixed => 'نقدي+آجل',
                            }),
                            selected: mode == m,
                            onSelected: (_) =>
                                setDialogState(() => mode = m),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (mode == _PayMode.credit || mode == _PayMode.mixed)
                      DropdownButtonFormField<String>(
                        value: customerId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'العميل (إلزامي للآجل)',
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          for (final c in widget.state.customers)
                            DropdownMenuItem(
                              value: c.id,
                              child: Text('${c.name} (${c.id})'),
                            ),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => customerId = v),
                      ),
                    if (widget.state.customers.isEmpty &&
                        (mode == _PayMode.credit || mode == _PayMode.mixed))
                      const Text(
                        'لا عملاء مسجلين — أضف عميلاً من شاشة العملاء أولاً.',
                        style: TextStyle(color: Colors.red),
                      ),
                    if (mode == _PayMode.mixed) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: cashCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'المبلغ النقدي المحصّل الآن',
                          border: OutlineInputBorder(),
                          suffixText: 'ل.س',
                        ),
                      ),
                      if (remaining != null)
                        Text(
                          remaining >= 0
                              ? 'الباقي على العميل: ${MoneyInput.format(remaining)}'
                              : 'المبلغ يتجاوز الإجمالي!',
                          style: TextStyle(
                            color: remaining >= 0
                                ? Colors.blue.shade700
                                : Colors.red,
                          ),
                        ),
                    ],
                    if (mode == _PayMode.cash || mode == _PayMode.card)
                      Text(
                        'يُحصَّل الإجمالي كاملاً في '
                        '${widget.state.db.cashRegisters[_registerId]?.name ?? _registerId}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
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
                    Navigator.of(ctx).pop();
                    _payWithMode(
                      mode,
                      customerId: customerId,
                      cashPortionMinor:
                          mode == _PayMode.mixed ? cashPortion : null,
                    );
                  },
                  icon: const Icon(Icons.check_circle),
                  label: const Text('تأكيد الدفع'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── الواجهة ──

  @override
  Widget build(BuildContext context) {
    final register = widget.state.db.cashRegisters[_registerId];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('نقطة البيع', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 12),
            // حقل الباركود في الأعلى — دعم ماسح Keyboard Wedge (Enter يضيف).
            TextField(
              controller: _barcodeCtrl,
              focusNode: _focusBarcode,
              autofocus: false,
              textInputAction: TextInputAction.done,
              onSubmitted: _addByBarcode,
              decoration: InputDecoration(
                labelText: 'باركود الصنف (امسح بالقارئ أو اكتب ثم Enter)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.qr_code_scanner),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.add_shopping_cart),
                  tooltip: 'إضافة بالباركود',
                  onPressed: () => _addByBarcode(_barcodeCtrl.text),
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _registerId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'صندوق التحصيل',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final r in widget.state.registers)
                  DropdownMenuItem(
                    value: r.id,
                    child: Text(
                      '${r.name} (${r.currencyCode}) — ${MoneyInput.format(r.balanceMinor)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _registerId = v ?? _registerId),
            ),
            const SizedBox(height: 8),
            if (register != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Chip(
                  label: Text('الرصيد: ${MoneyInput.format(register.balanceMinor)}'),
                  backgroundColor: Colors.blue.shade50,
                ),
              ),
            const SizedBox(height: 12),
            // حقول البيع اليدوي + زر التنفيذ الكبير أعلى الشاشة — مسار البيع
            // السريع بلا سلة (نصوصه محفوظة حرفياً ويبقى قابلاً للنقر مباشرة
            // في 360×800 دون تمرير).
            _PosFields(
              itemCtrl: _itemCtrl,
              qtyCtrl: _qtyCtrl,
              priceCtrl: _priceCtrl,
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _sellManual,
                icon: const Icon(Icons.shopping_cart_checkout),
                label: const Text('تنفيذ البيع وتحصيل الصندوق', style: TextStyle(fontSize: 16)),
              ),
            ),
            if (_feedback.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                _feedback,
                style: TextStyle(
                  color: _feedback.startsWith('تم') || _feedback.startsWith('أُضيف')
                      ? Colors.green.shade700
                      : Colors.red.shade700,
                ),
              ),
            ],
            const SizedBox(height: 16),
            // الأزرار السريعة الثمانية — دورة «العلوي» الكاملة.
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showPaymentDialog(),
                  icon: const Icon(Icons.payments),
                  label: const Text('بيع/دفع'),
                ),
                OutlinedButton.icon(
                  onPressed: _holdInvoice,
                  icon: const Icon(Icons.pause_circle),
                  label: const Text('تعليق الفاتورة'),
                ),
                OutlinedButton.icon(
                  onPressed: _resumeHeld,
                  icon: const Icon(Icons.play_circle),
                  label: Text('استعادة المعلقة (${_heldInvoices.length})'),
                ),
                OutlinedButton.icon(
                  onPressed: _showRefundDialog,
                  icon: const Icon(Icons.undo),
                  label: const Text('مرتجع'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showVoucherDialog(receipt: true),
                  icon: const Icon(Icons.download),
                  label: const Text('سند قبض'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showVoucherDialog(receipt: false),
                  icon: const Icon(Icons.upload),
                  label: const Text('سند صرف'),
                ),
                OutlinedButton.icon(
                  onPressed: _showDrawerDialog,
                  icon: const Icon(Icons.lock_open),
                  label: const Text('فتح درج النقدية'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _showPaymentDialog(initialMode: _PayMode.credit),
                  icon: const Icon(Icons.schedule),
                  label: const Text('آجل'),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _showPaymentDialog(initialMode: _PayMode.card),
                  icon: const Icon(Icons.credit_card),
                  label: const Text('بطاقة/بنك'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // سلة الفاتورة — الصنف والوحدة والكمية والسعر والخصم والإجمالي.
            _CartView(
              cart: _cart,
              selectedLine: _selectedLine,
              onSelect: (i) => setState(() => _selectedLine = i),
              onRemove: _removeLine,
            ),
            const SizedBox(height: 12),
            // لوحة الأرقام — كمية/سعر/خصم للسطر المحدد.
            _Keypad(
              enabled: _selectedLine != null,
              mode: _keypadMode,
              onModeChanged: (m) => setState(() => _keypadMode = m),
              onDigit: (d) => _keypadDigit(d, _keypadMode),
              onBackspace: () => _keypadBackspace(_keypadMode),
            ),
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

/// عرض سلة الفاتورة — جدول مضغوط: الصنف، الوحدة، الكمية، السعر، الخصم،
/// الإجمالي، والنقر على السطر يحدده للتعديل بلوحة الأرقام.
class _CartView extends StatelessWidget {
  final List<_CartLine> cart;
  final int? selectedLine;
  final void Function(int) onSelect;
  final void Function(int) onRemove;

  const _CartView({
    required this.cart,
    required this.selectedLine,
    required this.onSelect,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    if (cart.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const Icon(Icons.shopping_cart_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'السلة فارغة — امسح باركود الصنف في الحقل أعلاه لإضافته',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      );
    }
    var total = 0;
    for (final l in cart) {
      total += l.lineTotalMinor;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // رأس الجدول — أعمدة السلة الستة.
            Container(
              color: const Color(0xFF0F172A),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: const Row(
                children: [
                  Expanded(flex: 3, child: Text('الصنف', style: _headerStyle)),
                  Expanded(child: Text('الوحدة', style: _headerStyle)),
                  Expanded(child: Text('الكمية', style: _headerStyle)),
                  Expanded(child: Text('السعر', style: _headerStyle)),
                  Expanded(child: Text('الخصم', style: _headerStyle)),
                  Expanded(child: Text('الإجمالي', style: _headerStyle)),
                  SizedBox(width: 32),
                ],
              ),
            ),
            for (var i = 0; i < cart.length; i++) ...[
              InkWell(
                onTap: () => onSelect(i),
                child: Container(
                  color: selectedLine == i
                      ? const Color(0xFFDBEAFE)
                      : null,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          '${cart[i].itemId} — ${cart[i].name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Expanded(
                        child: Text(cart[i].unit,
                            style: const TextStyle(fontSize: 12)),
                      ),
                      Expanded(
                        child: Text('${cart[i].qty}',
                            style: const TextStyle(fontSize: 12)),
                      ),
                      Expanded(
                        child: Text(
                          MoneyInput.format(cart[i].unitPriceMinor),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          MoneyInput.format(cart[i].discountMinor),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            MoneyInput.format(cart[i].lineTotalMinor),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 32,
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 18,
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'حذف السطر',
                          onPressed: () => onRemove(i),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  const Text(
                    'الإجمالي:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const Spacer(),
                  // Flexible + FittedBox: المبلغ يتقلص بدل الفيض مهما طال.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        MoneyInput.format(total),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                    ),
                  ),
                  const Text(' ل.س', style: TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _headerStyle = TextStyle(
    color: Colors.white,
    fontSize: 11,
    fontWeight: FontWeight.bold,
  );
}

/// أوضاع لوحة الأرقام.
enum _KeypadMode { qty, price, discount }

/// لوحة الأرقام السريعة — كمية/سعر/خصم بلمسات الأصابع، تعمل على السطر
/// المحدد في السلة (متعطلة بلون باهت حين لا يوجد سطر محدد).
class _Keypad extends StatelessWidget {
  final bool enabled;
  final _KeypadMode mode;
  final void Function(_KeypadMode mode) onModeChanged;
  final void Function(String digit) onDigit;
  final VoidCallback onBackspace;

  const _Keypad({
    required this.enabled,
    required this.mode,
    required this.onModeChanged,
    required this.onDigit,
    required this.onBackspace,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'لوحة الإدخال السريع:',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    enabled
                        ? 'الوضع: ${_modeLabel(mode)} — اكتب الرقم وسيُطبق على السطر المحدد'
                        : 'حدد سطراً من السلة أولاً',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: enabled ? Colors.green.shade700 : Colors.grey,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _modeChip('كمية', _KeypadMode.qty),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _modeChip('سعر', _KeypadMode.price),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _modeChip('خصم', _KeypadMode.discount),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final (i, d) in const [
                  '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '00'
                ].indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          enabled ? () => onDigit(d) : null,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        minimumSize: const Size(0, 36),
                      ),
                      child: Text(d, style: const TextStyle(fontSize: 13)),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                // مضاعف المرونة 2: زر المسح يحتاج عرضاً أكبر من خانة رقم
                // واحدة (أيقونة + نص) — التساوي الكامل كان يطرح 3.3px.
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    onPressed: enabled ? onBackspace : null,
                    style: OutlinedButton.styleFrom(
                      // حشوة أفقية مضغوطة: الزر يشارك الصف مع لوحة الأرقام
                      // في أضيق المسارات — الحشوة الافتراضية كانت تطرح 22px.
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.backspace_outlined, size: 16),
                    // صف الزر الداخلي يلفّ التسمية بـ Flexible تلقائياً —
                    // FittedBox وحده يجعل النص يتقلص بدل الطرح أضيق ما يكون.
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('مسح', style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// رقاقة اختيار الوضع — كمية/سعر/خصم للسطر المحدد.
  Widget _modeChip(String label, _KeypadMode m) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: enabled && mode == m,
      onSelected: enabled ? (_) => onModeChanged(m) : null,
    );
  }

  static String _modeLabel(_KeypadMode mode) => switch (mode) {
        _KeypadMode.qty => 'كمية',
        _KeypadMode.price => 'سعر',
        _KeypadMode.discount => 'خصم',
      };
}

/// حقول الصنف والكمية والسعر — صف واحد على العريض، صفّان متراصان على الهاتف.
class _PosFields extends StatelessWidget {
  final TextEditingController itemCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController priceCtrl;

  const _PosFields({
    required this.itemCtrl,
    required this.qtyCtrl,
    required this.priceCtrl,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 700;
        if (!narrow) {
          return Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: itemCtrl,
                  decoration: const InputDecoration(
                    labelText: 'معرّف الصنف (مثال IT-1)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: qtyCtrl,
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
                  controller: priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'سعر الوحدة (مثال 150.25)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          );
        }
        // الهاتف: الصنف يمثل الصف الأول كاملاً، والكمية والسعر في الصف الثاني.
        return Column(
          children: [
            TextField(
              controller: itemCtrl,
              decoration: const InputDecoration(
                labelText: 'معرّف الصنف (مثال IT-1)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'الكمية',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'سعر الوحدة (150.25)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
