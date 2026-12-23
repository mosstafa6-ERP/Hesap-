/// شاشة الإعدادات — سعر الصرف والفرع ومعلومات الإصدار.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../core/permissions/permission_service.dart';
import '../diagnostics.dart' show toggleDiagnosticsBar, kDiagnosticsVisible;
import '../version.dart';
import '../widgets/app_ui.dart';

class SettingsScreen extends StatefulWidget {
  final AppState state;

  /// خدمة الأذونات المحقونة — للاختبارات وكيلاً وهمياً بلا جهاز؛
  /// null يعني الوكيل الحقيقي فوق المنصة.
  final AppPermissionService? permissionService;

  const SettingsScreen({super.key, required this.state, this.permissionService});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// تغذية راجعة موحدة — SnackBar أخضر للنجاح وأحمر للرفض.
  /// [ok] صريحة تتفوق على الاستنتاج من أول كلمة — فلون النجاح لا يتحول
  /// أحمر أبداً حتى لو بدأت الرسالة بكلمة غير مدرجة (تحديث سعر الصرف
  /// مثلها: «حُدّث سعر الصرف: …» نجاح أخضر حصراً).
  void _notify(String message, {bool? ok}) {
    if (mounted) {
      showSnack(context, message, ok: ok ?? snackIsOk(message));
    }
  }

  /// هل الدور الحالي يملك إدارة الصناديق (سعر الصرف والصناديق)؟
  /// المدير حصراً — أزرار الإدارة تظهر له وحده فلا يرى غير المصرّح
  /// زراً يرفضه بعد النقر.
  bool get _canManageCash =>
      Rbac.has(widget.state.session, Permission.manageCashRegisters);

  /// تشغيل الإشعارات عبر خدمة الأذونات الموحدة — POST_NOTIFICATIONS
  /// على أندرويد 13+ فقط: الممنوح يُثبت بالرسالة العربية، والمرفوض
  /// يعرض SnackBar الخدمة مع «إعادة المحاولة»، والرفض الدائم يفتح
  /// إعدادات النظام تلقائياً — والنجاح وحده يعطي رسالة خضراء صريحة.
  Future<void> _enableNotifications() async {
    final service =
        widget.permissionService ?? const AppPermissionService();
    final AppPermissionStatus status =
        await service.ensure(AppPermission.notifications, context: context);
    if (!mounted) return;
    if (status == AppPermissionStatus.granted) {
      showSnack(
          context, 'الإشعارات مفعّلة — ستصلك تنبيهات المخزون والمستحقات');
    }
  }

  void _openFxDialog() {
    final rateCtrl = TextEditingController(
        text: widget.state.fxRateUsdToSypMicro > 0
            ? '${widget.state.fxRateUsdToSypMicro ~/ 1000000}'
            : '');
    AppDialog.show<void>(
      context,
      title: 'تحديث سعر الصرف دولار → ليرة',
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
            'تحديث سعر الصرف متاح للمدير حصراً.',
            style: TextStyle(fontSize: 11),
          ),
          const SizedBox(height: 12),
          // Wrap بدل Row: أزرار النافذة تُنتقل لسطر ثانٍ عند الضيق
          // فلا RenderFlex Overflow على أضيق الشاشات (360).
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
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
                  // النجاح أخضر حصراً (ok صريحة من العملية نفسها) —
                  // ولا يبقى خطأ أحمر قديم معلقاً بعد نجاح لاحق
                  // (showSnack يخفي الإشعار السابق أولاً).
                  _notify(result.message, ok: result.ok);
                },
                icon: const Icon(Icons.save),
                label: const Text('اعتماد'),
              ),
            ],
          ),
        ],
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
                    throw ArgumentError('سقف الفواتير شهرياً رقم موجب');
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
                _notify(result.message);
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
                _notify(result.message);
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
                        _notify(result.message);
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
                  _notify(result.message);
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
                              _notify(result.message);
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
                              _notify(result.message);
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
                              _notify(result.message);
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
                        _notify(result.message);
                      },
                child: const Text('تعطيل'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── الواجهة ──

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final isManager = state.session.role == Role.manager;
    final activePlans = state.db.saasPlans.values.where((p) => !p.isDeleted);
    final tenants = state.db.saasTenants.values.where((t) => !t.isDeleted);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 16),
          children: [
            Text('الإعدادات', style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            // سعر الصرف — زر «تحديث» يظهر للمدير حصراً (صلاحية
            // manageCashRegisters)؛ وغير المصرّح يرى تلميحاً واضحاً بدل
            // زر يرفضه بعد النقر برسالة تقنية.
            Card(
              child: ListTile(
                leading: const Icon(Icons.currency_exchange),
                title: const Text('سعر الصرف دولار → ليرة'),
                subtitle: Text(
                  state.fxRateUsdToSypMicro > 0
                      ? '1\$ = ${state.fxRateUsdToSypMicro ~/ 1000000} ل.س'
                      : 'غير معيّن',
                ),
                trailing: _canManageCash
                    ? FilledButton(
                        key: const ValueKey('fx-update-button'),
                        onPressed: _openFxDialog,
                        child: const Text('تحديث'),
                      )
                    : const Text(
                        'التحديث للمدير حصراً',
                        style: TextStyle(fontSize: 11),
                      ),
              ),
            ),
            // بطاقة الوضع الليلي (7.2.0+76): فاتح / ليلي / حسب النظام —
            // التفضيل يُحفظ محلياً عبر التخزين الآمن ويُطبق حياً فوراً
            // (HesabApp يعيد بناء الثيم من إشعار الحالة حصراً).
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.dark_mode_outlined),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'مظهر التطبيق',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'حسب النظام هو الافتراضي — والاختيار يُحفظ محلياً '
                      'ويبقى بعد إغلاق التطبيق.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Semantics(
                      label: 'اختيار مظهر التطبيق — فاتح أو ليلي أو حسب النظام',
                      child: SegmentedButton<String>(
                        key: const ValueKey('settings-theme-segments'),
                        segments: const [
                          ButtonSegment(
                            value: 'light',
                            icon: Icon(Icons.light_mode_outlined, size: 18),
                            label: Text('فاتح'),
                          ),
                          ButtonSegment(
                            value: 'dark',
                            icon: Icon(Icons.dark_mode, size: 18),
                            label: Text('ليلي'),
                          ),
                          ButtonSegment(
                            value: 'system',
                            icon: Icon(Icons.settings_suggest_outlined,
                                size: 18),
                            label: Text('حسب النظام'),
                          ),
                        ],
                        selected: {state.themeModePref},
                        onSelectionChanged: (selection) {
                          final value = selection.first;
                          // تحديث الحالة حصراً عبر خدمتها الموحدة —
                          // لا علم موازٍ ولا تكرار منطق حفظ.
                          state.setThemeModePref(value);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Card(
              child: const ListTile(
                leading: Icon(Icons.store),
                title: Text('الفرع النشط'),
                subtitle: Text('الفرع الرئيسي (branch 1) — المستودع 1'),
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
            // بطاقة الإشعارات (6.8.0+73) — أندرويد 13+: الطلب الأولى لطيف
            // عبر حوار الفائدة عند أول تشغيل، وهذه البطاقة نقطة التشغيل
            // اليدوية الدائمة عند الرفض — لا تكرار تلقائي للطلب أبداً،
            // والرفض الدائم يفتح إعدادات النظام عبر الخدمة الموحدة.
            Card(
              child: ListTile(
                key: const ValueKey('settings-notifications-card'),
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('تشغيل الإشعارات'),
                subtitle: const Text(
                    'لتصلك تنبيهات المخزون والمستحقات — أندرويد 13 وما بعده'),
                trailing: OutlinedButton(
                  key: const ValueKey('settings-notifications-enable'),
                  onPressed: _enableNotifications,
                  child: const Text('تشغيل'),
                ),
              ),
            ),
            // بطاقة المنصة كخدمة SaaS — الخطة الحالية والحدود فقط، وأزرار
            // الإدارة كلها خلف «إدارة المنصة» للمدير حصراً.
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.cloud_outlined),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text('المنصة كخدمة (SaaS)',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                        if (isManager)
                          OutlinedButton.icon(
                            key: const ValueKey('saas-admin-open'),
                            onPressed: _openSaasAdminSheet,
                            icon: const Icon(Icons.admin_panel_settings,
                                size: 18),
                            label: const Text('إدارة المنصة'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // بيانات الخطة والمستأجرين بصيغة عربية واضحة — بلا
                    // رموز تقنية ولا أسماء حالات إنجليزية (active مثلها):
                    // اسم الخطة، قيمة الاشتراك، الحدود، وحالة الاشتراك.
                    Text(
                      activePlans.isEmpty
                          ? 'لا خطط مسجلة بعد'
                          : 'الخطط المسجلة: ' +
                              activePlans
                                  .map((p) =>
                                      '«${p.name}» — الاشتراك ${_planFeeAr(p.monthlyFeeMinor, p.currency)} شهرياً — حتى ${p.maxUsers} مستخدمين و${p.maxInvoicesPerMonth} فاتورة شهرياً')
                                  .join(' • '),
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tenants.isEmpty
                          ? 'لا مستأجرين مسجلين بعد'
                          : 'المستأجرون: ' +
                              tenants
                                  .map((t) =>
                                      '${t.name} — الاشتراك ${_tenantStatusAr(t.status)}')
                                  .join(' • '),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            // تشخيص متقدم — مفتاح إظهار/إخفاء شريط التشخيص وبياناته
            // (نفس مفتاح الضغط المطول على عنوان الـ AppBar).
            ValueListenableBuilder<bool>(
              valueListenable: kDiagnosticsVisible,
              builder: (context, visible, _) => Card(
                child: ListTile(
                  key: const ValueKey('settings-diagnostics'),
                  leading: const Icon(Icons.monitor_heart_outlined),
                  title: const Text('تشخيص متقدم'),
                  subtitle: const Text(
                    'إظهار شريط التشخيص وبيانات الإقلاع — أو اضغط مطولاً '
                    'عنوان أي شاشة',
                  ),
                  trailing: Switch(
                    value: visible,
                    onChanged: (_) {
                      toggleDiagnosticsBar();
                      setState(() {});
                    },
                  ),
                ),
              ),
            ),
            // Dropdown «تبديل الدور» — داخل «تشخيص متقدم» حصراً منذ
            // 7.0.0+74 (انسحب من الواجهة العادية): أداة اختبار سلوك RBAC
            // للمدير الذي يتحول مؤقتاً إلى أدوار أخرى ويشاهد الحجب،
            // والجلسة الحقيقية تُستعاد بإعادة الدخول. للمدير حصراً حتى
            // لا يمتلك دور آخر صلاحية ترقية نفسه.
            ValueListenableBuilder<bool>(
              valueListenable: kDiagnosticsVisible,
              builder: (context, visible, _) {
                if (!visible || !isManager) return const SizedBox.shrink();
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('أداة اختبار الأدوار (تشخيص متقدم)',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        DropdownButton<Role>(
                          key: const ValueKey('diagnostics-role-dropdown'),
                          value: widget.state.session.role,
                          isExpanded: true,
                          hint: const Text('تبديل الدور'),
                          items: [
                            for (final role in Role.values)
                              DropdownMenuItem(
                                value: role,
                                child: Text('مستخدم بدور ${role.ar}'),
                              ),
                          ],
                          onChanged: (role) {
                            if (role != null) {
                              setState(() => widget.state.switchRole(role));
                            }
                          },
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'أداة اختبار حصراً — الدخول الحقيقي من شاشة '
                          'الدخول، والعودة بإعادة تسجيل الدخول.',
                          style: TextStyle(
                              fontSize: 11, color: Colors.grey.shade700),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text('$kAppName — الإصدار $kAppVersion (بناء $kAppBuild)'),
                subtitle: const Text(
                  'واجهة 2026 — لوحة قيادة، نقطة بيع، أصناف وصناديق متعددة '
                  'العملات، مشتريات ومخازن وتقارير.',
                ),
                onTap: _openAboutDialog,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// قيمة الاشتراك الشهري بالعربية — دولار بالرمز والبقية ل.س،
  /// والأرقام مجمعة بالآلاف للقراءة السهلة.
  String _planFeeAr(int minor, String currency) =>
      currency == 'USD'
          ? '${formatMinorGrouped(minor)} \$'
          : '${formatMinorGrouped(minor)} ل.س';

  /// حالة اشتراك المستأجر بالعربية — بلا أسماء تعداد إنجليزية
  /// (active/suspended/cancelled) على واجهة التاجر.
  String _tenantStatusAr(SaasTenantStatus status) => switch (status) {
        SaasTenantStatus.active => 'نشط',
        SaasTenantStatus.suspended => 'معلّق',
        SaasTenantStatus.cancelled => 'ملغى',
      };

  /// «حول التطبيق» يبقى Dialog — الإصدار والبناء ظاهران بوضوح.
  void _openAboutDialog() {
    AppDialog.show<void>(
      context,
      title: '$kAppName — حول التطبيق',
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'الإصدار: $kAppVersion (بناء $kAppBuild)',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'واجهة 2026 الاستجابية — شريط تنقل سفلي على الهاتف، شريط ثابت '
            'على الشاشات العريضة.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 8),
          const Text(
            'مال int بالوحدة الصغرى حصراً، RBAC وتدقيق بسلسلة هاش، ومحرك '
            'عملات ليرة سورية ودولار.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 14),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }

  /// نافذة «إدارة المنصة» — للمدير حصراً: كل أزرار SaaS القديمة
  /// (إنشاء خطة، تسجيل مستأجر، تجديد، سداد، تعليق/إلغاء، تعطيل)
  /// من نافذة واحدة فلا تظهر للتابع العادي إطلاقاً.
  void _openSaasAdminSheet() {
    // حاجز RBAC واضح في الواجهة أيضاً — الرفض النهائي في طبقة الخدمة.
    if (widget.state.session.role != Role.manager) {
      showSnack(context, 'إدارة المنصة للمدير حصراً', ok: false);
      return;
    }
    AppSheet.show<void>(
      context,
      title: 'إدارة المنصة (SaaS)',
      initialHeight: 0.6,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.add_business),
            title: const Text('إنشاء خطة'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openSaasPlanDialog(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt),
            title: const Text('تسجيل مستأجر'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openSaasTenantDialog(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.event_repeat),
            title: const Text('تجديد اشتراك'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openSaasRenewDialog(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.receipt),
            title: const Text('سداد فاتورة'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openSaasPayDialog(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.pause_circle_outline),
            title: const Text('تعليق/استئناف/إلغاء مستأجر'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openSaasTenantActionsDialog(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.block),
            title: const Text('تعطيل خطة اشتراك'),
            onTap: () {
              Navigator.of(ctx).pop();
              _openSaasDeactivatePlanDialog(context);
            },
          ),
        ],
      ),
    );
  }
}
