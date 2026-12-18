/// شاشة الإعدادات — سعر الصرف والفرع ومعلومات الإصدار.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:governance/governance.dart';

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
