/// شاشة الإعدادات — سعر الصرف والفرع ومعلومات الإصدار.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../version.dart';

class SettingsScreen extends StatefulWidget {
  final AppState state;

  const SettingsScreen({super.key, required this.state});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _feedback = '';

  void _openFxDialog() {
    final rateCtrl = TextEditingController(
        text: widget.state.fxRateUsdToSypMicro > 0
            ? '${widget.state.fxRateUsdToSypMicro ~/ 1000000}'
            : '');
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تحديث سعر الصرف دولار → ليرة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'السعر الحالي: ${widget.state.fxRateUsdToSypMicro > 0 ? widget.state.fxRateUsdToSypMicro ~/ 1000000 : "غير معيّن"} ل.س للدولار',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              TextField(
                controller: rateCtrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'السعر الجديد (ل.س للدولار الواحد)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'تحديث سعر الصرف للمدير حصراً — غير المصرح يرفض في الخدمة.',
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
                final result = widget.state.runOp('settings-fx', () {
                  final rate = int.tryParse(rateCtrl.text.trim());
                  if (rate == null || rate <= 0) {
                    throw ArgumentError('السعر رقم موجب');
                  }
                  widget.state.cash.setExchangeRate(
                    session: widget.state.session,
                    fromCurrency: 'USD',
                    toCurrency: 'SYP',
                    rateMicro: rate * 1000000,
                    at: DateTime.now().toUtc(),
                  );
                  return 'حُدّث سعر الصرف: 1\$ = $rate ل.س';
                });
                Navigator.of(ctx).pop();
                setState(() => _feedback = result.message);
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  // ── إنشاء خطة SaaS (T19) ──

  void _openSaasPlanDialog(BuildContext context) {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final feeCtrl = TextEditingController();
    final usersCtrl = TextEditingController(text: '5');
    final invoicesCtrl = TextEditingController(text: '500');
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إنشاء خطة اشتراك', style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: idCtrl,
                decoration: const InputDecoration(
                  labelText: 'معرّف الخطة (مثل PLAN-BASIC)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم الخطة',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: feeCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'الاشتراك الشهري (ل.س)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: usersCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'سقف المستخدمين',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: invoicesCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'سقف الفواتير شهرياً',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final result = widget.state.runOp('saas-create-plan', () {
                  final fee = MoneyInput.parseToMinor(feeCtrl.text);
                  final users = int.tryParse(usersCtrl.text.trim());
                  final invoices = int.tryParse(invoicesCtrl.text.trim());
                  if (fee == null || fee <= 0) {
                    throw ArgumentError('الاشتراك الشهري رقم موجب');
                  }
                  if (users == null || users <= 0) {
                    throw ArgumentError('سقف المستخدمين رقم موجب');
                  }
                  if (invoices == null || invoices <= 0) {
                    throw ArgumentError('سقف الفواتير رقم موجب');
                  }
                  final plan = widget.state.saas.createPlan(
                    session: widget.state.session,
                    id: idCtrl.text.trim(),
                    name: nameCtrl.text.trim(),
                    monthlyFeeMinor: fee,
                    currency: 'SYP',
                    maxUsers: users,
                    maxInvoicesPerMonth: invoices,
                    at: DateTime.now().toUtc(),
                  );
                  return 'أُنشئت الخطة «${plan.name}» باشتراك شهري '
                      '${MoneyInput.format(plan.monthlyFeeMinor)} ل.س';
                });
                Navigator.pop(ctx);
                setState(() => _feedback = result.message);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  // ── تسجيل مستأجر على خطة ──

  void _openSaasTenantDialog(BuildContext context) {
    final nameCtrl = TextEditingController();
    final planCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تسجيل مستأجر', style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم المستأجر (المتجر)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: planCtrl,
                decoration: const InputDecoration(
                  labelText: 'معرّف الخطة',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                final result = widget.state.runOp('saas-subscribe', () {
                  final t = widget.state.saas.subscribe(
                    session: widget.state.session,
                    name: nameCtrl.text.trim(),
                    planId: planCtrl.text.trim(),
                    at: DateTime.now().toUtc(),
                  );
                  return 'سُجّل المستأجر «${t.name}» (${t.id}) — '
                      'نشط حتى ${t.periodEnd.toLocal().toString().substring(0, 10)}';
                });
                Navigator.pop(ctx);
                setState(() => _feedback = result.message);
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  // ── تجديد مستأجر (يولّد فاتورة SINV بقيد متوازن) ──

  void _openSaasRenewDialog(BuildContext context) {
    final tenants = widget.state.db.saasTenants.values
        .where((t) => !t.isDeleted && t.status != SaasTenantStatus.cancelled)
        .toList();
    String? tenantId;
    if (tenants.isNotEmpty) {
      tenantId = tenants.first.id;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: const Text('تجديد اشتراك مستأجر',
                style: TextStyle(fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tenants.isEmpty)
                  const Text('لا مستأجرين نشطين للتجديد')
                else
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isDense: true,
                      style: const TextStyle(fontSize: 12),
                      value: tenantId,
                      decoration: const InputDecoration(
                        labelText: 'المستأجر',
                        border: OutlineInputBorder(),
                      ),
                      items: tenants
                          .map((t) => DropdownMenuItem(
                                value: t.id,
                                child: Text('${t.id}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12)),
                              ))
                          .toList(),
                      onChanged: (v) => setDialogState(() => tenantId = v),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'التجديد يمدّ الفترة شهراً ويولّد فاتورة مرقّمة بقيد '
                  'متوازن — السداد لاحقاً من الصندوق.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: tenantId == null
                    ? null
                    : () {
                        final result = widget.state.runOp('saas-renew', () {
                          final inv = widget.state.saas.renew(
                            session: widget.state.session,
                            tenantId: tenantId!,
                            at: DateTime.now().toUtc(),
                          );
                          return 'جُدّد الاشتراك — فاتورة ${inv.id} بقيمة '
                              '${MoneyInput.format(inv.amountMinor)} ${inv.currency}';
                        });
                        Navigator.pop(ctx);
                        setState(() => _feedback = result.message);
                      },
                child: const Text('تجديد'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── سداد فاتورة SaaS من صندوق ──

  void _openSaasPayDialog(BuildContext context) {
    final unpaid = widget.state.db.saasInvoices
        .where((SaasInvoiceState i) => !i.paid)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    String? invoiceId;
    if (unpaid.isNotEmpty) {
      invoiceId = unpaid.first.id;
    }
    final registers = widget.state.registers;
    String? registerId;
    if (registers.isNotEmpty) {
      registerId = registers.first.id;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: const Text('سداد فاتورة SaaS',
                style: TextStyle(fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (unpaid.isEmpty)
                  const Text('لا فواتير غير مسددة')
                else
                  DropdownButtonFormField<String>(
                    value: invoiceId,
                    decoration: const InputDecoration(
                      labelText: 'الفاتورة',
                      border: OutlineInputBorder(),
                    ),
                    items: unpaid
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
                const SizedBox(height: 8),
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<String>(
                    isDense: true,
                    style: const TextStyle(fontSize: 12),
                    value: registerId,
                    decoration: const InputDecoration(
                      labelText: 'الصندوق',
                      border: OutlineInputBorder(),
                    ),
                    items: registers
                        .map((r) => DropdownMenuItem(
                              value: r.id,
                              child: Text('${r.id} — ${r.currencyCode}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12)),
                            ))
                        .toList(),
                    onChanged: (v) => setDialogState(() => registerId = v),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed:
                    (invoiceId == null || registerId == null) ? null : () {
                  final result = widget.state.runOp('saas-pay', () {
                    final pay = widget.state.saas.payInvoice(
                      session: widget.state.session,
                      invoiceId: invoiceId!,
                      registerId: registerId!,
                      at: DateTime.now().toUtc(),
                    );
                    return 'سُددت فاتورة ${pay.invoiceId} — '
                        '${MoneyInput.format(pay.amountMinor)} ${pay.currency} '
                        'من ${pay.registerId}';
                  });
                  Navigator.pop(ctx);
                  setState(() => _feedback = result.message);
                },
                child: const Text('سداد'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── تعليق / استئناف / إلغاء مستأجر ──

  void _openSaasTenantActionsDialog(BuildContext context) {
    final tenants = widget.state.db.saasTenants.values
        .where((t) => !t.isDeleted)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    String? tenantId;
    if (tenants.isNotEmpty) {
      tenantId = tenants.first.id;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: const Text('إدارة حالة المستأجر',
                style: TextStyle(fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tenants.isEmpty)
                  const Text('لا مستأجرين بعد')
                else
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isDense: true,
                      style: const TextStyle(fontSize: 12),
                      value: tenantId,
                      decoration: const InputDecoration(
                        labelText: 'المستأجر',
                        border: OutlineInputBorder(),
                      ),
                      items: tenants
                          .map((t) => DropdownMenuItem(
                                value: t.id,
                                child: Text('${t.id}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12)),
                              ))
                          .toList(),
                      onChanged: (v) => setDialogState(() => tenantId = v),
                    ),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: tenantId == null
                          ? null
                          : () {
                              final result = widget.state
                                  .runOp('saas-suspend', () {
                                final t = widget.state.saas.suspendTenant(
                                  session: widget.state.session,
                                  tenantId: tenantId!,
                                  at: DateTime.now().toUtc(),
                                );
                                return 'عُلّق المستأجر «${t.name}»';
                              });
                              setDialogState(() {});
                              setState(() => _feedback = result.message);
                            },
                      child: const Text('تعليق'),
                    ),
                    OutlinedButton(
                      onPressed: tenantId == null
                          ? null
                          : () {
                              final result = widget.state
                                  .runOp('saas-resume', () {
                                final t = widget.state.saas.resumeTenant(
                                  session: widget.state.session,
                                  tenantId: tenantId!,
                                  at: DateTime.now().toUtc(),
                                );
                                return 'استُؤنف المستأجر «${t.name}»';
                              });
                              setDialogState(() {});
                              setState(() => _feedback = result.message);
                            },
                      child: const Text('استئناف'),
                    ),
                    FilledButton.tonal(
                      onPressed: tenantId == null
                          ? null
                          : () {
                              final result = widget.state
                                  .runOp('saas-cancel', () {
                                final t = widget.state.saas.cancelTenant(
                                  session: widget.state.session,
                                  tenantId: tenantId!,
                                  at: DateTime.now().toUtc(),
                                );
                                return 'أُلغي اشتراك المستأجر «${t.name}»';
                              });
                              setDialogState(() {});
                              setState(() => _feedback = result.message);
                            },
                      child: const Text('إلغاء الاشتراك'),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── تعطيل خطة ──

  void _openSaasDeactivatePlanDialog(BuildContext context) {
    final plans = widget.state.db.saasPlans.values
        .where((p) => !p.isDeleted)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    String? planId;
    if (plans.isNotEmpty) {
      planId = plans.first.id;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            title: const Text('تعطيل خطة اشتراك',
                style: TextStyle(fontSize: 16)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (plans.isEmpty)
                  const Text('لا خطط بعد')
                else
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      isDense: true,
                      style: const TextStyle(fontSize: 12),
                      value: planId,
                      decoration: const InputDecoration(
                        labelText: 'الخطة',
                        border: OutlineInputBorder(),
                      ),
                      items: plans
                          .map((p) => DropdownMenuItem(
                                value: p.id,
                                child: Text('${p.id}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12)),
                              ))
                          .toList(),
                      onChanged: (v) => setDialogState(() => planId = v),
                    ),
                  ),
                const SizedBox(height: 8),
                const Text(
                  'التعطيل حذف منطقي — تبقى الخطة بسجلات اشتراكاتها.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              FilledButton.tonal(
                onPressed: planId == null
                    ? null
                    : () {
                        final result =
                            widget.state.runOp('saas-deactivate-plan', () {
                          final p = widget.state.saas.deactivatePlan(
                            session: widget.state.session,
                            planId: planId!,
                            at: DateTime.now().toUtc(),
                          );
                          return 'عُطّلت الخطة «${p.name}»';
                        });
                        Navigator.pop(ctx);
                        setState(() => _feedback = result.message);
                      },
                child: const Text('تعطيل'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الإعدادات', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.currency_exchange),
                title: const Text('سعر الصرف دولار → ليرة'),
                subtitle: Text(
                  state.fxRateUsdToSypMicro > 0
                      ? '1\$ = ${state.fxRateUsdToSypMicro ~/ 1000000} ل.س'
                      : 'غير معيّن',
                ),
                trailing: FilledButton(
                  onPressed: _openFxDialog,
                  child: const Text('تحديث'),
                ),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.store),
                title: const Text('الفرع النشط'),
                subtitle: const Text('الفرع الرئيسي (branch 1) — المستودع 1'),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_circle),
                title: const Text('الجلسة الحالية'),
                subtitle: Text(
                  'المستخدم: ${state.session.userId} — الدور: ${state.session.role.ar}',
                ),
              ),
            ),
            // بطاقة المنصة كخدمة SaaS (T19) — الخطط والمستأجرون والتجديد.
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('المنصة كخدمة (SaaS)',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(
                      'الخطط: ${state.db.saasPlans.values.where((p) => !p.isDeleted).map((p) => "${p.name} (${p.monthlyFeeMinor ~/ 100} ${p.currency}، ${p.maxUsers} مستخدمين، ${p.maxInvoicesPerMonth} فاتورة/شهر)").join(" • ")}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'المستأجرون: ${state.db.saasTenants.values.where((t) => !t.isDeleted).map((t) => "${t.name} (${t.status.name})").join(" • ")}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton(
                          onPressed: () => _openSaasPlanDialog(context),
                          child: const Text('إنشاء خطة'),
                        ),
                        ElevatedButton(
                          onPressed: () => _openSaasTenantDialog(context),
                          child: const Text('تسجيل مستأجر'),
                        ),
                        ElevatedButton(
                          onPressed: () => _openSaasRenewDialog(context),
                          child: const Text('تجديد اشتراك'),
                        ),
                        ElevatedButton(
                          onPressed: () => _openSaasPayDialog(context),
                          child: const Text('سداد فاتورة'),
                        ),
                        OutlinedButton(
                          onPressed: () =>
                              _openSaasTenantActionsDialog(context),
                          child: const Text('تعليق/استئناف/إلغاء'),
                        ),
                        OutlinedButton(
                          onPressed: () =>
                              _openSaasDeactivatePlanDialog(context),
                          child: const Text('تعطيل خطة'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text('$kAppName — الإصدار $kAppVersion (بناء $kAppBuild)'),
                subtitle: const Text(
                  'واجهة 2026 — لوحة قيادة، نقطة بيع، أصناف وصناديق متعددة '
                  'العملات، مشتريات ومخازن وتقارير.',
                ),
              ),
            ),
            if (_feedback.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_feedback, style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }
}
