/// لوحة القيادة 2026 — أرصدة الصناديق + زر نقطة البيع الضخم في المنتصف.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

class DashboardScreen extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenPos;

  const DashboardScreen({super.key, required this.state, required this.onOpenPos});

  @override
  Widget build(BuildContext context) {
    final registers = state.registers;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'لوحة القيادة 2026',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 6),
            Text(
              'الفرع الرئيسي — المستخدم: ${state.session.userId} (${state.session.role.ar})',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                for (final r in registers)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: _RegisterCard(
                        name: r.name,
                        currency: r.currencyCode,
                        balanceMinor: r.balanceMinor,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 32),
            Center(
              child: Column(
                children: [
                  SizedBox(
                    width: 260,
                    height: 140,
                    child: ElevatedButton.icon(
                      onPressed: onOpenPos,
                      icon: const Icon(Icons.point_of_sale, size: 44),
                      label: const Text(
                        'نقطة البيع',
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        elevation: 8,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'بيع سريع — تحصيل فوري في صندوق العملة',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            Text(
              'آخر فواتير البيع',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ...state.invoices.take(5).map((i) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.receipt_long),
                    title: Text('${i.id} — ${i.customerId ?? "بيع نقدي"}'),
                    subtitle: Text(
                      '${MoneyInput.format(i.totalMinor)} ${i.currencyCode}'
                      '  •  سعر الصرف ${(i.exchangeRateMicro / 1000000).toStringAsFixed(2)}'
                      '  •  ${i.status == SalesInvoiceStatus.paid ? "مسددة" : "آجلة"}',
                    ),
                    trailing: Text(
                      '${i.lines.length} أسطر',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                )),
            if (state.invoices.isEmpty)
              Text(
                'لا فواتير بعد — ابدأ من نقطة البيع.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

class _RegisterCard extends StatelessWidget {
  final String name;
  final String currency;
  final int balanceMinor;

  const _RegisterCard({
    required this.name,
    required this.currency,
    required this.balanceMinor,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Text(
              name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 6),
            Text(
              MoneyInput.format(balanceMinor),
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: currency == 'USD' ? const Color(0xFF16A34A) : const Color(0xFF2563EB),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              currency == 'USD' ? 'دولار أمريكي' : 'ليرة سورية',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
