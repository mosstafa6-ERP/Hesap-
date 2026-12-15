/// لوحة القيادة 2026 — أرصدة الصناديق الحية + زر نقطة البيع الضخم.
///
/// استجابية كاملة: بطاقات الأرصدة تنتظم في صفين على الهاتف وصف واحد على
/// الشاشات العريضة، والأرقام داخل FittedBox فلا تفيض أبداً مهما طالت.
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
        padding: const EdgeInsets.all(16),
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            // حالة فارغة صريحة: قاعدة بلا صناديق تُشرح ولا تُترك صامتة.
            if (registers.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.account_balance_wallet_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text(
                        'لا توجد صناديق نقدية بعد',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'افتح شاشة «الصناديق والعملات» وأضف صندوقاً لتظهر أرصدته هنا.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              _RegistersGrid(registers: registers),
            const SizedBox(height: 24),
            Center(
              child: Column(
                children: [
                  SizedBox(
                    width: 260,
                    height: 120,
                    child: ElevatedButton.icon(
                      onPressed: onOpenPos,
                      icon: const Icon(Icons.point_of_sale, size: 40),
                      label: const Text(
                        'نقطة البيع',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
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
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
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
                      ' • صرف ${(i.exchangeRateMicro / 1000000).toStringAsFixed(2)}'
                      ' • ${i.status == SalesInvoiceStatus.paid ? "مسددة" : "آجلة"}',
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

/// شبكة بطاقات الأرصدة — صفّان على الهاتف، صف واحد على العريض، مرنة دائماً.
class _RegistersGrid extends StatelessWidget {
  final List<CashRegisterState> registers;

  const _RegistersGrid({required this.registers});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        // عمودان على الهاتف، ثلاثة فأكثر على العريض.
        final columns = w < 500 ? 2 : (w < 900 ? 3 : registers.length.clamp(1, 4));
        final gap = 8.0;
        final cardWidth = (w - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final r in registers)
              SizedBox(
                width: cardWidth,
                child: _RegisterCard(
                  name: r.name,
                  currency: r.currencyCode,
                  balanceMinor: r.balanceMinor,
                ),
              ),
          ],
        );
      },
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
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(height: 6),
            // FittedBox يضمن أن أطول رصيد لا يفيض أبداً — يتقلص بحجم العرض.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                MoneyInput.format(balanceMinor),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: currency == 'USD' ? const Color(0xFF16A34A) : const Color(0xFF2563EB),
                ),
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
