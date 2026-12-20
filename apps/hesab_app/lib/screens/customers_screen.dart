/// شاشة العملاء — كشف حساب وأعمار وحدود ائتمان وإشعارات دائنة وولاء.
///
/// توحيد الميزات 6.2.0+59: كل ما بُني عبر بطاقات T8/T14/T20 أصبح ملموساً
/// من هذه الشاشة حصراً — كشف الحساب وأعمار الذمم (T14) والإشعار الدائن
/// (T14) وحساب الولاء بقواعد النقاط والعروض الموسمية (T20) — بلا تكرار
/// وبلا أي ميزة تعيش في النواة بلا واجهة.
library;

import 'package:flutter/material.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_ui.dart';

/// أسماء عربية لشرائح أعمار الذمم.
const Map<AgingBucket, String> kAgingBucketAr = {
  AgingBucket.current: 'جارية',
  AgingBucket.d30: '1-30 يوم',
  AgingBucket.d60: '31-60 يوم',
  AgingBucket.d90plus: 'فوق 90 يوم',
};

class CustomersScreen extends StatefulWidget {
  final AppState state;

  const CustomersScreen({super.key, required this.state});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  /// شريط بحث العملاء — طبقة عرض حصراً فوق القائمة الحية.
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _showFeedback(String message, {bool ok = true}) {
    if (mounted) {
      showSnack(context, message, ok: ok);
    }
  }

  void _run(String opName, String Function() body) {
    final result = widget.state.runOp(opName, body);
    _showFeedback(result.message, ok: result.ok);
  }

  // ── إضافة عميل ──

  void _openAddDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final limitCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إضافة عميل'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم العميل',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'الهاتف (اختياري)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: limitCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'حد الائتمان (ل.س — صفر = بلا آجل)',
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
                final result = widget.state.runOp('customer-add', () {
                  final limit = MoneyInput.parseToMinor(limitCtrl.text) ?? 0;
                  final c = widget.state.customersService.createCustomer(
                    session: widget.state.session,
                    actor: widget.state.session.userId,
                    name: nameCtrl.text.trim(),
                    currency: 'SYP',
                    creditLimitMinor: limit,
                    phone: phoneCtrl.text.trim().isEmpty
                        ? null
                        : phoneCtrl.text.trim(),
                  );
                  return 'أُضيف العميل «${c.name}» (${c.id})';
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

  // ── كشف حساب العميل (T14) ──

  void _showStatement(Customer c) {
    final st = widget.state.customerSupplierService.customerStatement(c.id);
    final buffer = StringBuffer();
    buffer.writeln('الرصيد الافتتاحي: ${MoneyInput.format(st.openingMinor)}');
    for (final r in st.rows) {
      buffer.writeln(
          '${r.at.toLocal().toString().substring(0, 10)} ${r.docType} '
          '${r.docId} — مدين ${MoneyInput.format(r.debitMinor)} • '
          'دائن ${MoneyInput.format(r.creditMinor)} → '
          'جاري ${MoneyInput.format(r.runningMinor)}');
    }
    buffer.writeln('الرصيد الختامي: ${MoneyInput.format(st.closingMinor)}');
    _showRowsDialog('كشف حساب العميل «${c.name}» (${c.id})', buffer.toString());
  }

  // ── أعمار الذمم (T14) ──

  void _showAging() {
    final report = widget.state.customerSupplierService
        .agingReport(asOf: DateTime.now().toUtc());
    final buffer = StringBuffer();
    if (report.rows.isEmpty) {
      buffer.writeln('لا ذمم قائمة — كل العملاء مسددون.');
    }
    for (final r in report.rows) {
      buffer.writeln('${r.customerName} (${r.customerId}) — '
          'الإجمالي ${MoneyInput.format(r.totalOutstandingMinor)} ل.س');
      r.bucketsMinor.forEach((bucket, amount) {
        if (amount > 0) {
          buffer.writeln('   • ${kAgingBucketAr[bucket]}: '
              '${MoneyInput.format(amount)}');
        }
      });
    }
    _showRowsDialog('أعمار الذمم المدينة', buffer.toString());
  }

  // ── الإشعار الدائن (T14) ──

  void _openCreditNoteDialog(Customer c) {
    final amountCtrl = TextEditingController();
    final reasonCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('إشعار دائن — ${c.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'المبلغ (ل.س)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'السبب (إلزامي)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'الإشعار الدائن يخفض ذمة العميل القائمة — يتجاوزها مرفوض.',
                style: TextStyle(fontSize: 11),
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
                _run('customer-credit-note', () {
                  final amount = MoneyInput.parseToMinor(amountCtrl.text);
                  if (amount == null || amount <= 0) {
                    throw ArgumentError('المبلغ رقم موجب');
                  }
                  final note = widget.state.customerSupplierService
                      .issueCustomerCreditNote(
                    session: widget.state.session,
                    customerId: c.id,
                    amountMinor: amount,
                    reason: reasonCtrl.text.trim(),
                    at: DateTime.now().toUtc(),
                  );
                  return 'أُصدر الإشعار الدائن ${note.id} بمبلغ '
                      '${MoneyInput.format(note.amountMinor)} ل.س';
                });
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.note_add),
              label: const Text('إصدار'),
            ),
          ],
        ),
      ),
    );
  }

  // ── الولاء (T20) ──

  void _openLoyaltyDialog(Customer c) {
    final account = widget.state.db.loyaltyAccounts[c.id];
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('ولاء العميل «${c.name}»'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(account == null
                  ? 'لا حساب ولاء بعد — افتحه أولاً.'
                  : 'النقاط: ${account.points} • مكتسب: '
                      '${account.lifetimeEarned} • مستبدل: '
                      '${account.lifetimeRedeemed}'
                      '${account.suspended ? " • ⚠ معلّق" : ""}'),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (account == null)
                    ElevatedButton(
                      onPressed: () {
                        _run('loyalty-ensure', () {
                          final a = widget.state.loyalty.ensureAccount(
                            session: widget.state.session,
                            customerId: c.id,
                            at: DateTime.now().toUtc(),
                          );
                          return 'فُتح حساب ولاء للعميل «${c.name}» — '
                              'النقاط ${a.points}';
                        });
                        Navigator.of(ctx).pop();
                      },
                      child: const Text('فتح حساب ولاء'),
                    ),
                  if (account != null) ...[
                    ElevatedButton(
                      onPressed: () {
                        _run('loyalty-earn', () {
                          final last = widget.state.invoices
                              .where((i) => i.status != SalesInvoiceStatus.voided)
                              .toList();
                          if (last.isEmpty) {
                            throw StateError('لا فواتير بيع بعد — اكتساب '
                                'النقاط من فاتورة حقيقية حصراً');
                          }
                          final inv = last.first;
                          final total = inv.lines.fold<int>(
                              0, (sum, line) => sum + line.lineTotalMinor);
                          final e = widget.state.loyalty.earn(
                            session: widget.state.session,
                            customerId: c.id,
                            invoiceId: inv.id,
                            currency: inv.currencyCode,
                            amountMinor: total,
                            at: DateTime.now().toUtc(),
                          );
                          return 'اكتسب العميل «${c.name}» ${e.pointsDelta} نقطة '
                              'من الفاتورة ${inv.id}';
                        });
                        Navigator.of(ctx).pop();
                      },
                      child: const Text('اكتساب من فاتورة'),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        _run('loyalty-redeem', () {
                          final e = widget.state.loyalty.redeem(
                            session: widget.state.session,
                            customerId: c.id,
                            points: 100,
                            memo: 'استبدال من الشاشة',
                            at: DateTime.now().toUtc(),
                          );
                          return 'استبدل العميل «${c.name}» 100 نقطة '
                              '(${e.id})';
                        });
                        Navigator.of(ctx).pop();
                      },
                      child: const Text('استبدال 100 نقطة'),
                    ),
                    // تعليق/تنشيط حساب الولاء — القاعدة والرفض من الخدمة.
                    OutlinedButton(
                      onPressed: () {
                        final suspending = !account.suspended;
                        _run('loyalty-suspend', () {
                          final a = widget.state.loyalty.setSuspended(
                            session: widget.state.session,
                            customerId: c.id,
                            suspended: suspending,
                            at: DateTime.now().toUtc(),
                          );
                          return suspending
                              ? 'عُلّق حساب ولاء العميل «${c.name}»'
                              : 'أُعيد تنشيط حساب ولاء العميل «${c.name}» — '
                                  'النقاط ${a.points}';
                        });
                        Navigator.of(ctx).pop();
                      },
                      child: Text(account.suspended
                          ? 'تنشيط الحساب'
                          : 'تعليق الحساب'),
                    ),
                    // تطبيق عرض موسمي على فاتورة حقيقية — يمنح نقاط المكافأة.
                    ElevatedButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        _openApplyOfferDialog(c);
                      },
                      child: const Text('تطبيق عرض موسمي'),
                    ),
                  ],
                ],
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

  /// تطبيق عرض موسمي على فاتورة العميل — يختار العرض النشط والفاتورة
  /// ويمنح نقاط المكافأة عبر خدمة الولاء داخل المعاملة الذرّية.
  void _openApplyOfferDialog(Customer c) {
    final now = DateTime.now().toUtc();
    final offers = widget.state.db.loyaltyOffers.values
        .where((o) => !o.isDeleted && o.activeAt(now))
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    String? offerId;
    if (offers.isNotEmpty) {
      offerId = offers.first.id;
    }
    final invoices = widget.state.invoices
        .where((i) =>
            i.customerId == c.id && i.status != SalesInvoiceStatus.voided)
        .toList();
    String? invoiceId;
    if (invoices.isNotEmpty) {
      invoiceId = invoices.first.id;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: Text('تطبيق عرض على فاتورة — ${c.name}',
                style: const TextStyle(fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (offers.isEmpty)
                  const Text('لا عروض نشطة الآن — أنشئ عرضاً موسمياً أولاً.')
                else
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isDense: true,
                      style: const TextStyle(fontSize: 12),
                      value: offerId,
                      decoration: const InputDecoration(
                        labelText: 'العرض النشط',
                        border: OutlineInputBorder(),
                      ),
                      items: offers
                          .map((o) => DropdownMenuItem(
                                value: o.id,
                                child: Text(
                                    '${o.id}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12)),
                              ))
                          .toList(),
                      onChanged: (v) => setDialogState(() => offerId = v),
                    ),
                  ),
                const SizedBox(height: 8),
                if (invoices.isEmpty)
                  const Text(
                      'لا فواتير بيع لهذا العميل — العرض يُطبّق على فاتورة حقيقية.')
                else
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isDense: true,
                      style: const TextStyle(fontSize: 12),
                      value: invoiceId,
                      decoration: const InputDecoration(
                        labelText: 'فاتورة العميل',
                        border: OutlineInputBorder(),
                      ),
                      items: invoices
                          .map((i) => DropdownMenuItem(
                                value: i.id,
                                child: Text('${i.id}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12)),
                              ))
                          .toList(),
                      onChanged: (v) => setDialogState(() => invoiceId = v),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: (offerId == null || invoiceId == null)
                    ? null
                    : () {
                        final result =
                            widget.state.runOp('loyalty-apply-offer', () {
                          final inv = widget.state.invoices
                              .firstWhere((i) => i.id == invoiceId);
                          final total = inv.lines.fold<int>(0,
                              (sum, line) => sum + line.lineTotalMinor);
                          final entry = widget.state.loyalty.applyOffer(
                            session: widget.state.session,
                            offerId: offerId!,
                            customerId: c.id,
                            invoiceId: invoiceId!,
                            amountMinor: total,
                            at: DateTime.now().toUtc(),
                          );
                          return 'طُبّق العرض على الفاتورة $invoiceId — '
                              'مُنح العميل ${entry.pointsDelta} نقطة (${entry.id})';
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
                child: const Text('تطبيق'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── قاعدة الولاء والعروض الموسمية ──

  void _openLoyaltyRuleDialog() {
    final ptsCtrl = TextEditingController(text: '10');
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('قاعدة الولاء (عملة الليرة)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('نقاط لكل 1000 وحدة مصغرة (10 ل.س) من الفاتورة — '
                  'المبلغ تحت 1000 وحدة لا يمنح نقاطاً.',
                  style: TextStyle(fontSize: 11)),
              const SizedBox(height: 8),
              TextField(
                controller: ptsCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'نقاط لكل 1000 وحدة مصغرة',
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
                _run('loyalty-rule', () {
                  final pts = int.tryParse(ptsCtrl.text.trim());
                  if (pts == null || pts <= 0) {
                    throw ArgumentError('النقاط رقم موجب');
                  }
                  final rule = widget.state.loyalty.setRule(
                    session: widget.state.session,
                    currency: 'SYP',
                    pointsPerThousandMinor: pts,
                    at: DateTime.now().toUtc(),
                  );
                  return 'حُددت قاعدة الولاء: ${rule.pointsPerThousandMinor} '
                      'نقطة لكل 1000 وحدة (ل.س)';
                });
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  void _openSeasonalOfferDialog() {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final bonusCtrl = TextEditingController();
    final minCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('عرض موسمي بنقاط مكافأة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: idCtrl,
                decoration: const InputDecoration(
                  labelText: 'معرّف العرض (مثل OFF-EID)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم العرض',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: bonusCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'نقاط المكافأة',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: minCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'أدنى فاتورة (ل.س)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              const Text('النافذة: من الآن إلى +30 يوماً — تُحفظ تلقائياً.',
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
                _run('loyalty-offer', () {
                  final bonus = int.tryParse(bonusCtrl.text.trim());
                  final min = MoneyInput.parseToMinor(minCtrl.text);
                  if (bonus == null || bonus <= 0) {
                    throw ArgumentError('نقاط المكافأة رقم موجب');
                  }
                  if (min == null || min <= 0) {
                    throw ArgumentError('أدنى فاتورة رقم موجب');
                  }
                  final now = DateTime.now().toUtc();
                  final offer = widget.state.loyalty.createOffer(
                    session: widget.state.session,
                    id: idCtrl.text.trim(),
                    name: nameCtrl.text.trim(),
                    bonusPoints: bonus,
                    minInvoiceMinor: min,
                    from: now,
                    to: now.add(const Duration(days: 30)),
                    at: now,
                  );
                  return 'أُنشئ العرض «${offer.name}» — مكافأة '
                      '${offer.bonusPoints} نقطة';
                });
                Navigator.of(ctx).pop();
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  // ── نافذة عرض النصوص ──

  void _showRowsDialog(String title, String body) {
    AppSheet.show<void>(
      context,
      title: title,
      initialHeight: 0.8,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              body,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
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

  // ── الواجهة ──

  @override
  Widget build(BuildContext context) {
    final customers = widget.state.customers;
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = [
      for (final c in customers)
        if (!c.isDeleted)
          if (query.isEmpty ||
              c.name.toLowerCase().contains(query) ||
              c.id.toLowerCase().contains(query) ||
              (c.phone ?? '').toLowerCase().contains(query))
            c,
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // زر «إضافة عميل» العائم — نموذج الإضافة في نافذة منبثقة.
        floatingActionButton: FloatingActionButton.extended(
          key: const ValueKey('customers-add-fab'),
          onPressed: _openAddDialog,
          icon: const Icon(Icons.person_add),
          label: const Text('إضافة عميل'),
        ),
        body: Column(
          children: [
            // شريط أعلى الشاشة: العنوان + قائمة «أدوات العملاء»
            // (أعمار الذمم، قاعدة الولاء، العروض الموسمية) بدل صف أزرار
            // دائم، وشريط بحث برصيد كل عميل في البطاقات.
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('العملاء',
                            style: Theme.of(context).textTheme.headlineSmall),
                      ),
                      PopupMenuButton<String>(
                        key: const ValueKey('customers-tools'),
                        tooltip: 'أدوات العملاء',
                        icon: const Icon(Icons.more_vert),
                        onSelected: (v) {
                          switch (v) {
                            case 'aging':
                              _showAging();
                            case 'loyalty-rule':
                              _openLoyaltyRuleDialog();
                            case 'seasonal':
                              _openSeasonalOfferDialog();
                          }
                        },
                        itemBuilder: (ctx) => const [
                          PopupMenuItem(
                            value: 'aging',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.schedule),
                              title: Text('أعمار الذمم'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'loyalty-rule',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.stars),
                              title: Text('قاعدة الولاء'),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'seasonal',
                            child: ListTile(
                              dense: true,
                              leading: Icon(Icons.card_giftcard),
                              title: Text('عرض موسمي'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey('customers-search'),
                    controller: _searchCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'بحث بالاسم أو الهاتف أو الرقم',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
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
                          const Icon(Icons.groups_outlined, size: 40),
                          const SizedBox(height: 8),
                          const Text('لا عملاء مسجلين بعد',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Text(
                            'أضف عملاءك لتشتري آجلاً وتُطابق كشوفهم وأعمار '
                            'ديونهم وتجمع نقاط ولائهم.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 84),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final c = filtered[index];
                        final outstanding =
                            widget.state.customersService.outstandingOf(c.id);
                        return Card(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          child: InkWell(
                            key: ValueKey('customer-card-${c.id}'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _openCustomerProfile(c),
                            child: ListTile(
                              leading: const Icon(Icons.person_outline),
                              title: Text('${c.name} (${c.id})',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14)),
                              subtitle: Text(
                                'هاتف: ${c.phone ?? "—"} • حد الائتمان: '
                                '${MoneyInput.format(c.creditLimitMinor)} ${c.currency}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text('الرصيد',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                    Text(
                                      '${MoneyInput.format(outstanding)} ${c.currency}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: outstanding > 0
                                            ? Colors.red.shade700
                                            : Colors.green.shade700,
                                      ),
                                    ),
                                  ],
                                ),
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

  /// ملف العميل — نافذة قابلة للتمرير ببيانات العميل وأزراره
  /// (كشف حساب، إشعار دائن، الولاء، تطبيق عرض موسمي).
  void _openCustomerProfile(Customer c) {
    final outstanding = widget.state.customersService.outstandingOf(c.id);
    AppSheet.show<void>(
      context,
      title: 'ملف العميل — ${c.name}',
      initialHeight: 0.62,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'الرقم: ${c.id} • الهاتف: ${c.phone ?? "—"}\n'
            'حد الائتمان: ${MoneyInput.format(c.creditLimitMinor)} ${c.currency} • '
            'الرصيد المستحق: ${MoneyInput.format(outstanding)} ${c.currency}',
            style: const TextStyle(fontSize: 12, height: 1.6),
          ),
          const Divider(height: 20),
          ListTile(
            key: const ValueKey('customer-action-statement'),
            leading: const Icon(Icons.receipt_long),
            title: const Text('كشف الحساب'),
            subtitle: const Text('قابل للتمرير والتصدير'),
            onTap: () {
              Navigator.of(ctx).pop();
              _showStatement(c);
            },
          ),
          ListTile(
            key: const ValueKey('customer-action-credit-note'),
            leading: const Icon(Icons.note_add),
            title: const Text('إشعار دائن'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openCreditNoteDialog(c);
            },
          ),
          ListTile(
            key: const ValueKey('customer-action-loyalty'),
            leading: const Icon(Icons.stars),
            title: const Text('الولاء والنقاط'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openLoyaltyDialog(c);
            },
          ),
          ListTile(
            key: const ValueKey('customer-action-offer'),
            leading: const Icon(Icons.card_giftcard),
            title: const Text('تطبيق عرض موسمي'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openApplyOfferDialog(c);
            },
          ),
        ],
      ),
    );
  }
}
