/// شاشة الصناديق والعملات — إنشاء صناديق ل.س/$، إيداع، سحب، تحويل بعملتين،
/// واعتماد أسعار الصرف. المال int حصراً والرفض من طبقة الخدمة.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton.dart';

class CashRegistersScreen extends StatelessWidget {
  final AppState state;

  const CashRegistersScreen({super.key, required this.state});

  Future<void> _showDepositWithdraw(
    BuildContext context,
    CashRegisterState register,
    bool isDeposit,
  ) async {
    final amountCtrl = TextEditingController();
    final memoCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(isDeposit ? 'إيداع في ${register.name}' : 'سحب من ${register.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'المبلغ (مثال 150.50)'),
              ),
              TextField(
                controller: memoCtrl,
                decoration: const InputDecoration(labelText: 'البيان'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تنفيذ')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final result = state.runOp(isDeposit ? 'deposit' : 'withdraw', () {
      final amountMinor = MoneyInput.parseToMinor(amountCtrl.text);
      if (amountMinor == null) throw ArgumentError('المبلغ إلزامي');
      if (isDeposit) {
        state.cash.deposit(
          session: state.session,
          registerId: register.id,
          amountMinor: amountMinor,
          memo: memoCtrl.text.trim().isEmpty ? 'إيداع' : memoCtrl.text.trim(),
          at: DateTime.now().toUtc(),
        );
        return 'تم الإيداع ${MoneyInput.format(amountMinor)} ${register.currencyCode}';
      } else {
        state.cash.withdraw(
          session: state.session,
          registerId: register.id,
          amountMinor: amountMinor,
          memo: memoCtrl.text.trim().isEmpty ? 'سحب' : memoCtrl.text.trim(),
          at: DateTime.now().toUtc(),
        );
        return 'تم السحب ${MoneyInput.format(amountMinor)} ${register.currencyCode}';
      }
    });
    _notify(context, result);
  }

  Future<void> _showTransfer(BuildContext context, List<CashRegisterState> registers) async {
    if (registers.length < 2) {
      _notify(context, (ok: false, message: 'التحويل يحتاج صندوقين على الأقل'));
      return;
    }
    final fromCtrl = TextEditingController(text: registers.first.id);
    final toCtrl = TextEditingController(text: registers.last.id);
    final amountCtrl = TextEditingController();
    final rateCtrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحويل بين الصناديق (عملة ⇄ عملة)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: fromCtrl.text,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'من صندوق'),
                items: [
                  for (final r in registers)
                    DropdownMenuItem(value: r.id, child: Text('${r.name} (${r.currencyCode})')),
                ],
                onChanged: (v) => fromCtrl.text = v ?? fromCtrl.text,
              ),
              DropdownButtonFormField<String>(
                value: toCtrl.text,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'إلى صندوق'),
                items: [
                  for (final r in registers)
                    DropdownMenuItem(value: r.id, child: Text('${r.name} (${r.currencyCode})')),
                ],
                onChanged: (v) => toCtrl.text = v ?? toCtrl.text,
              ),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'المبلغ بعملة الصندوق المصدر',
                ),
              ),
              TextField(
                controller: rateCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'سعر الصرف (وحدات الهدف لكل وحدة مصدر)',
                  helperText: 'مثال: 14500 لكل دولار واحد — أو 0.000069 للعكس',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('تحويل')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final result = state.runOp('register-transfer', () {
      final amountMinor = MoneyInput.parseToMinor(amountCtrl.text);
      if (amountMinor == null) throw ArgumentError('المبلغ إلزامي');
      final rateText = rateCtrl.text.trim().replaceAll(',', '');
      if (rateText.isEmpty) throw ArgumentError('سعر الصرف إلزامي للتحويل');
      // السعر يُدخل كنسبة عملة كبيرة (14500) أو كسر عشري (0.000069) —
      // نحوله إلى rateMicro بمسلسلات نصية بلا double:
      final rateMicro = _parseRateToMicro(rateText);
      final result = state.cash.transferBetweenRegisters(
        session: state.session,
        fromRegisterId: fromCtrl.text,
        toRegisterId: toCtrl.text,
        amountMinorInFromCurrency: amountMinor,
        rateMicro: rateMicro,
        memo: 'تحويل من شاشة الصناديق',
        at: DateTime.now().toUtc(),
      );
      return 'تم التحويل: ${MoneyInput.format(result.amountOutMinor)} → ${MoneyInput.format(result.amountInMinor)}';
    });
    _notify(context, result);
  }

  Future<void> _showCreateRegister(BuildContext context) async {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    String currency = 'SYP';
    final openingCtrl = TextEditingController(text: '0');
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('إنشاء صندوق جديد'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(labelText: 'المعرّف (مثال R-EUR)'),
                ),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'اسم الصندوق'),
                ),
                DropdownButtonFormField<String>(
                  value: currency,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'العملة'),
                  items: const [
                    DropdownMenuItem(value: 'SYP', child: Text('ليرة سورية (SYP)')),
                    DropdownMenuItem(value: 'USD', child: Text('دولار أمريكي (USD)')),
                  ],
                  onChanged: (v) => setDialogState(() => currency = v ?? currency),
                ),
                TextField(
                  controller: openingCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'الرصيد الافتتاحي'),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
              ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إنشاء')),
            ],
          ),
        ),
      ),
    );
    if (saved != true) return;
    final result = state.runOp('create-register', () {
      final openingMinor = MoneyInput.parseToMinor(openingCtrl.text) ?? 0;
      state.cash.createRegister(
        session: state.session,
        id: idCtrl.text.trim(),
        name: nameCtrl.text.trim(),
        currencyCode: currency,
        openingBalanceMinor: openingMinor,
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      return 'أنشئ الصندوق «${nameCtrl.text.trim()}» بعملة $currency';
    });
    _notify(context, result);
  }

  /// بطاقة T12: كشف حركة الصندوق من القيود — ورقة سفلية تمرير آمنة على الهاتف.
  void _showStatement(BuildContext context, CashRegisterState register) {
    final st = state.runOp('register-statement', () {
      final svc = CashStatementService(state.db, state.cash);
      final statement = svc.statementOf(register.id);
      final buffer = StringBuffer();
      buffer.writeln('الافتتاحي: ${MoneyInput.format(statement.openingMinor)}');
      for (final row in statement.rows) {
        buffer.writeln(
            '${row.docType} | ${row.isIncoming ? "داخل" : "خارج"} ${MoneyInput.format(row.debitMinor + row.creditMinor)} | الرصيد ${MoneyInput.format(row.runningMinor)} | ${row.memo}');
      }
      buffer.writeln('الإغلاق: ${MoneyInput.format(statement.closingMinor)} ${statement.currencyCode}');
      final diffTotal = svc.totalRealizedFxDifference(registerId: register.id);
      if (diffTotal != 0) {
        buffer.writeln('فارق العملة المحقق: ${MoneyInput.format(diffTotal < 0 ? -diffTotal : diffTotal)} ${diffTotal < 0 ? "خسارة" : "مكسب"}');
      }
      return buffer.toString();
    });
    if (!context.mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              // ارتفاع مقيّد بجزء الشاشة — لا فيض على الهاتف.
              height: MediaQuery.of(ctx).size.height * 0.6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('كشف الصندوق: ${register.name}',
                      style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Text(
                        st.ok
                            ? st.message
                            : 'تعذر توليد الكشف: ${st.message}',
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// تعطيل صندوق (حذف منطقي) — المدير حصراً في الخدمة، ويُرفض ما دام
  /// رصيده غير صفري (لا تُهمل أموال حية).
  void _showDeactivateRegister(BuildContext context, CashRegisterState register) {
    final reasonCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('تعطيل الصندوق ${register.name}',
              style: const TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'الرصيد الحالي: ${MoneyInput.format(register.balanceMinor)} '
                '${register.currencyCode} — التعطيل يُرفض ما دام الرصيد غير صفري.',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'سبب التعطيل (إلزامي)',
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
            FilledButton.tonal(
              onPressed: () {
                final result = state.runOp('register-deactivate', () {
                  final r = state.cash.deactivateRegister(
                    session: state.session,
                    registerId: register.id,
                    reason: reasonCtrl.text.trim(),
                    at: DateTime.now().toUtc(),
                  );
                  return 'عُطّل الصندوق «${r.name}» حذفاً منطقياً';
                });
                Navigator.of(ctx).pop();
                _notify(context, result);
              },
              child: const Text('تعطيل'),
            ),
          ],
        ),
      ),
    );
  }

  /// تغذية راجعة موحدة — نجاح أخضر ورفض أحمر، والإشعار السابق
  /// المعلّق يُخفى فوراً فلا يبقى خطأ أحمر قديماً بعد نجاح لاحق.
  void _notify(BuildContext context, ({bool ok, String message}) result) {
    showSnack(context, result.message, ok: result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final registers = state.registers;
    // صلاحيات الدور الحالي — أزرار الإدارة تظهر للمصرَّح به حصراً
    // (الرفض النهائي يبقى في طبقة الخدمة):
    // إدارة الصناديق (إنشاء/تحويل/تعطيل/سعر الصرف) — المدير حصراً،
    // والإيداع/السحب — المدير والمحاسب (settlePayment).
    final canManage =
        Rbac.has(state.session, Permission.manageCashRegisters);
    final canSettle = Rbac.has(state.session, Permission.settlePayment);
    // بطاقة T12: الأرصدة بالعملة مع تحويلها إلى الأساس (قراءة حصراً).
    final balances = CashStatementService(state.db, state.cash)
        .balancesByCurrency(baseCurrencyCode: 'SYP', branchId: 1);
    return Directionality(
      textDirection: TextDirection.rtl,
      // Pull-to-refresh الموحد + هياكل عظمية أثناء التحديث الحي.
      child: RefreshIndicator(
        onRefresh: () => state.refresh(),
        child: SkeletonOverlay(
          refreshing: state.refreshing,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الصناديق والعملات', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            // أزرار الرأس في Wrap — تتوزع أسفل العنوان على الهاتف بلا فيض.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                // إدارة الصناديق للمدير حصراً — الزر يختفي عن غير المصرَّح
                // بدل رسالة رفض تقنية بعد النقر.
                if (canManage)
                  ElevatedButton.icon(
                    key: const ValueKey('create-register-button'),
                    onPressed: () => _showCreateRegister(context),
                    icon: const Icon(Icons.add),
                    label: const Text('صندوق جديد'),
                  ),
                if (canManage)
                  ElevatedButton.icon(
                    key: const ValueKey('transfer-button'),
                    onPressed: () => _showTransfer(context, registers),
                    icon: const Icon(Icons.currency_exchange),
                    label: const Text('تحويل بعملتين'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'السعر المعتمد حالياً: ' +
                  (state.cash.exchangeRateMicro('USD', 'SYP') == null
                      ? 'لم يُعتمد بعد'
                      : '1 دولار = ${formatMinorGrouped(state.cash.exchangeRateMicro("USD", "SYP")! ~/ 1000000)} ل.س'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            // بطاقة T12: أرصدة الصناديق محوّلة إلى عملة الأساس.
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('الأرصدة بعملة الأساس (ل.س)',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    // سطران واضحان لكل صندوق — لا سطر مقطوع بحذف:
                    // الأول اسم الصندوق ورصيده بعملته، والثاني التحويل
                    // إلى عملة الأساس عند توفر سعر معتمد.
                    for (final row in balances)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${row.name}: ${formatMinorGrouped(row.balanceMinor)} ${_currencyAr(row.currencyCode)}',
                            ),
                            if (!row.isBaseCurrency &&
                                row.convertedToBaseMinor != null)
                              Text(
                                '= ${formatMinorGrouped(row.convertedToBaseMinor!)} ل.س',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            if (!row.isBaseCurrency &&
                                row.convertedToBaseMinor == null)
                              const Text(
                                '— بلا سعر معتمد بعد',
                                style: TextStyle(
                                    fontSize: 11, color: Color(0xFFCA8A04)),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            for (final r in registers)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  // عمود المعلومات فوق صف الأزرار — لا صف مكتظ يفيض على الهاتف.
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${r.name} — ${r.id}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  '${MoneyInput.format(r.balanceMinor)} ${r.currencyCode}',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    color: r.currencyCode == 'USD'
                                        ? Colors.green.shade700
                                        : Colors.blue.shade700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          // الإيداع والسحب للدورين المصرَّح بهما حصراً
                          // (المدير والمحاسب — صلاحية settlePayment).
                          if (canSettle)
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _showDepositWithdraw(context, r, true),
                              icon: const Icon(Icons.download),
                              label: const Text('إيداع'),
                            ),
                          if (canSettle)
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _showDepositWithdraw(context, r, false),
                              icon: const Icon(Icons.upload),
                              label: const Text('سحب'),
                            ),
                          ElevatedButton.icon(
                            onPressed: () => _showStatement(context, r),
                            icon: const Icon(Icons.receipt_long),
                            label: const Text('كشف'),
                          ),
                          // تعطيل الصندوق إدارة حصراً — يظهر للمدير وحده.
                          if (canManage)
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _showDeactivateRegister(context, r),
                              icon: const Icon(Icons.block),
                              label: const Text('تعطيل'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),
            Text('آخر الدفعات', style: Theme.of(context).textTheme.titleMedium),
            ...state.db.payments.reversed.take(8).map(
                  (p) => ListTile(
                    dense: true,
                    leading: Icon(
                      p.direction == PaymentDirection.incoming
                          ? Icons.arrow_downward
                          : Icons.arrow_upward,
                      color: p.direction == PaymentDirection.incoming ? Colors.green : Colors.red,
                    ),
                    title: Text('${MoneyInput.format(p.amountMinor)} ${p.currencyCode} — ${p.registerId}'),
                    subtitle: Text('${p.invoiceRef ?? "عملية حرة"} • ${p.memo}'),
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

/// تحويل نص السعر إلى rateMicro بمسلسلات نصية بحتة — بلا double.
/// «14500» → 14500 × 1e6 ÷ 100... الوحدة: السعر يعبر عن عملات كبيرة
/// (1 دولار = 14500 ل.س) فنحوّله إلى (وحدات مصغرة هدف لكل وحدة مصغرة مصدر × 1e6):
/// 14500 ل.س لكل دولار = 1450000 مصغر ل.س لكل 100 مصغر دولار ⇒ × 1e6 = 1.45e10.
/// الأسعار العكسية الصغيرة («0.000069») تُحسب بنفس المسلسل النصي.
///
/// ملاحظة الإصلاح (6.4.1): كانت الأنماط مكتوبة `\\d` داخل raw string
/// فتطابق الشرطة المائلة حرفاً لا الأرقام — فرفض «15000» خطأً.
int _parseRateToMicro(String text) {
  final t = text.trim().replaceAll('٫', '.');
  final dot = t.indexOf('.');
  int rateMicro;
  if (dot == -1) {
    // سعر صحيح بعملات كبيرة: 14500 → 14500 × 1e6 ÷ 100 = 1.45e10.
    if (!RegExp(r'^\d+$').hasMatch(t)) {
      throw ArgumentError('سعر غير صالح («$t») — أدخل أرقاماً فقط');
    }
    rateMicro = int.parse(t) * 10000;
  } else {
    final whole = t.substring(0, dot);
    final frac = t.substring(dot + 1);
    if (!RegExp(r'^\d*$').hasMatch(whole) || !RegExp(r'^\d+$').hasMatch(frac)) {
      throw ArgumentError('سعر غير صالح («$t») — أدخل أرقاماً فقط');
    }
    // كسر عشري: rateMicro = roundHalfUp(t × 1e6) بمسلسل نصي.
    final digits = '$whole$frac';
    final scale = frac.length;
    // نضرب بالوحدات الصحيحة ثم نقسم مضبوطاً: (digits × 1e6) ÷ 10^scale.
    final numerator = BigInt.parse(digits) * BigInt.from(1000000);
    final denominator = BigInt.from(1) * BigInt.from(10).pow(scale);
    final half = denominator;
    final q = numerator ~/ denominator;
    final remainder = numerator % denominator;
    rateMicro = (remainder * BigInt.from(2) >= half ? q + BigInt.one : q).toInt();
  }
  if (rateMicro <= 0) throw ArgumentError('سعر الصرف موجب حصراً');
  return rateMicro;
}

/// رمز العملة كما يفهمه التاجر — دولار بالرمز والبقية ل.س.
String _currencyAr(String code) => code == 'USD' ? '\$' : 'ل.س';
