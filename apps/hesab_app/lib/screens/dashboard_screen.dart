/// لوحة القيادة 2026 — أرصدة الصناديق الحية + زر نقطة البيع الضخم.
///
/// استجابية كاملة: بطاقات الأرصدة تنتظم في صفين على الهاتف وصف واحد على
/// الشاشات العريضة، والأرقام داخل FittedBox فلا تفيض أبداً مهما طالت.
/// حالات صريحة لا فراغ صامت أبداً: أثناء التهيئة مؤشر تحميل، وعند فشلها
/// رسالة عربية مع زر إعادة المحاولة، وفي أعلى اللوحة سطر تشخيص حي يعرض:
/// حالة مخزن البيانات، الجلسة والدور، عدد الأصناف والفواتير، واسم الخطوة
/// التي ينتظرها التطبيق (مؤقت بحكم التشخيص — يُحذف بعد استقرار الإقلاع).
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
    // حالة التحميل الصريحة — لا فراغ صامت أثناء انتظار خطوات الإقلاع.
    if (!state.ready) {
      return _DashboardLoadingView(state: state);
    }
    // حالة الخطأ الصريحة — رسالة عربية + زر إعادة المحاولة.
    if (state.bootError != null) {
      return _DashboardErrorView(state: state);
    }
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
            const SizedBox(height: 12),
            // سطر التشخيص الحي أعلى اللوحة (مؤقت): حالة المخزن، الدور،
            // عدد الأصناف والفواتير، واسم الخطوة التي ينتظرها التطبيق.
            _BootDiagnosticsLine(state: state),
            const SizedBox(height: 12),
            // بطاقة أول تشغيل: جلسة المدير الافتراضية والبذرة أُنشئتا محلياً.
            if (state.firstRunSessionCreated || state.firstRunSeedCreated)
              Card(
                color: const Color(0xFFEFF6FF),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'أول تشغيل: أُنشئ دور مدير افتراضي محلي وجلسة '
                    '«${state.session.userId}» مع الفرع الرئيسي وصندوقي '
                    'الليرة والدولار (عملة أساسية SYP). يمكنك البدء من '
                    'نقطة البيع مباشرة.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            const SizedBox(height: 12),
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

/// سطر التشخيص الحي أعلى اللوحة — حالة المخزن والجلسة والعدادات والخطوة.
///
/// مؤقت بحكم التشخيص: يُظهر على الجهاز الحقيقي حرفياً أين وصل الإقلاع،
/// فلا تظل أي حالة عمياء. أي فشل في العدادات يظهر «؟» ولا يُسقط السطر.
class _BootDiagnosticsLine extends StatelessWidget {
  final AppState state;

  const _BootDiagnosticsLine({required this.state});

  @override
  Widget build(BuildContext context) {
    final (itemsCount, invoicesCount) = _counts;
    return Card(
      color: const Color(0xFF0F172A),
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              children: [
                Icon(Icons.monitor_heart_outlined, size: 14, color: Color(0xFF7DD3FC)),
                SizedBox(width: 6),
                Text(
                  'تشخيص الإقلاع:',
                  style: TextStyle(
                    color: Color(0xFF7DD3FC),
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'قاعدة البيانات: ${state.dbStateAr} — الدور: ${state.session.role.ar}'
              ' — أصناف: ${itemsCount < 0 ? "؟" : itemsCount}'
              ' — فواتير: ${invoicesCount < 0 ? "؟" : invoicesCount}',
              style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11),
            ),
            const SizedBox(height: 2),
            Text(
              'الخطوة التي ينتظرها التطبيق: ${state.bootStep}',
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  /// لقطة العدادات الحية — أي فشل يظهر «؟» ولا يُسقط السطر إطلاقاً.
  (int, int) get _counts {
    try {
      return (state.items.length, state.invoices.length);
    } catch (_) {
      return (-1, -1);
    }
  }
}

/// حالة التحميل داخل اللوحة — مؤشر دوّار + الخطوة المنتظَرة بالعربية.
class _DashboardLoadingView extends StatelessWidget {
  final AppState state;

  const _DashboardLoadingView({required this.state});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            const Text('جارٍ تهيئة لوحة القيادة…'),
            const SizedBox(height: 6),
            Text(
              'الخطوة: ${state.bootStep}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// حالة الخطأ داخل اللوحة — رسالة عربية + زر إعادة المحاولة، لا فراغ أبداً.
class _DashboardErrorView extends StatelessWidget {
  final AppState state;

  const _DashboardErrorView({required this.state});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.error_outline, size: 56, color: Colors.red),
              const SizedBox(height: 16),
              const Text(
                'تعذّر تهيئة لوحة القيادة',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'حدث خطأ أثناء تجهيز البيانات: ${state.bootError}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Text(
                'الخطوة عند الفشل: ${state.bootStep}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => state.retryBoot(),
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة المحاولة'),
              ),
            ],
          ),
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
