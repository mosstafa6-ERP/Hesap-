/// لوحة القيادة 2026 — مركزية مختصرة حسب الدور (Role-Aware).
///
/// المبدأ الجديد (6.4.0): الشاشة الرئيسية لا تحمل شبكة بطاقات الأقسام
/// الكبيرة إطلاقاً — الأقسام تُفتح من القائمة الجانبية (Drawer/الشريط
/// الثابت) أو من نافذة «جميع الأقسام» عند الطلب عبر زر «المزيد/الأقسام».
/// اللوحة تعرض فقط ما يحتاجه المستخدم الحالي (state.session.role) في
/// تمرير عمودي قصير:
/// 1. رأس مختصر: الفرع + المستخدم + الدور — وسطر تشخيص الإقلاع مخفي
///    افتراضياً (نفس مفتاح الإعدادات/الضغط المطول) ولا يظهر إطلاقاً
///    إلا عند الطلب.
/// 2. بطاقات المؤشرات (KPIs) حسب الدور حصراً — الكاشير لا يرى أرباحاً
///    ولا تكاليف ولا مشتريات ولا إعدادات، وأمين المخزن لا يرى مالاً.
/// 3. بطاقة التنبيهات الذكية المضغوطة: أعلى 3 + «عرض الكل» بنافذة كاملة.
/// 4. الإجراءات السريعة المبطنة حسب الدور (2–4 أزرار فقط).
/// 5. آخر 3 فواتير + «عرض الكل» — وللكاشير فواتيره وحده.
///
/// كل بيانات القراءة آمنة try/catch — أي فشل يظهر صفراً ولا يُسقط اللوحة.
/// استجابية كاملة: كل شيء داخل SingleChildScrollView قابل للتمرير، والأرقام
/// داخل FittedBox فلا تفيض أبداً مهما طالت، وحالات صريحة لا فراغ صامت.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../diagnostics.dart' show kDiagnosticsVisible;
import '../widgets/app_ui.dart';

/// ألوان بطاقات الأقسام — هوية بصرية ثابتة لكل إدارة.
const List<Color> kSectionColors = [
  Color(0xFF2563EB), // المبيعات — أزرق
  Color(0xFF7C3AED), // المشتريات — بنفسجي
  Color(0xFF0D9488), // الصناديق — تركواز
  Color(0xFFCA8A04), // المخازن — ذهبي
  Color(0xFFDC2626), // الأصناف — أحمر
  Color(0xFFDB2777), // العملاء — وردي
  Color(0xFFEA580C), // الموردون — برتقالي
  Color(0xFF4F46E5), // الحسابات — نيلي
  Color(0xFF059669), // التقارير — أخضر
  Color(0xFF9333EA), // الموارد البشرية — موف
  Color(0xFF0284C7), // الأصول الثابتة — سماوي
  Color(0xFF334155), // الإعدادات — رمادي داكن
  Color(0xFF06B6D4), // الوكيل الذكي — سماوي فاتح
];

/// بطاقات شبكة الأقسام — عنوان القسم + نص «العلوي» المكافئ.
/// تغطية كاملة لكل أقسام [AppSection] عدا dashboard نفسها: بطاقات الشبكة
/// (15) + لوحة القيادة — لا قسم بلا مدخل من اللوحة بعد إصلاح التكامل.
/// تنظيم الشاشات 6.2.6: البطاقات بأربع مجموعات عملية بترتيب دورة العمل
/// الحقيقية (التشغيل ← الجهات ← المال ← الإدارة) — «الفواتير» صارت
/// بطاقة تشغيلية مباشرة بعد «المبيعات» لأنها أول ما يفتحه المستخدم
/// بعد البيع. كل مجموعة بمرشّح RBAC نفسه فلا يظهر منها إلا المسموح.
/// منذ 6.4.0 هذه المجموعات تُعرض داخل نافذة «جميع الأقسام» عند الطلب
/// حصراً — لا شبكة بطاقات على الشاشة الرئيسية.
const List<({String title, List<({AppSection section, String title, IconData icon})> cards})>
    kDashboardGroups = [
  (
    title: 'التشغيل اليومي',
    cards: [
      (section: AppSection.pos, title: 'المبيعات', icon: Icons.point_of_sale),
      (section: AppSection.invoices, title: 'الفواتير', icon: Icons.receipt),
      (section: AppSection.purchases, title: 'المشتريات', icon: Icons.local_shipping),
      (section: AppSection.transfers, title: 'المخازن', icon: Icons.warehouse),
    ],
  ),
  (
    title: 'الجهات والأصناف',
    cards: [
      (section: AppSection.items, title: 'الأصناف', icon: Icons.inventory_2),
      (section: AppSection.customers, title: 'العملاء', icon: Icons.groups),
      (section: AppSection.suppliers, title: 'الموردون', icon: Icons.business),
    ],
  ),
  (
    title: 'المال والتقارير',
    cards: [
      (section: AppSection.cashRegisters, title: 'الصناديق', icon: Icons.account_balance_wallet),
      (section: AppSection.accounts, title: 'الحسابات', icon: Icons.receipt_long),
      (section: AppSection.reports, title: 'التقارير', icon: Icons.bar_chart),
    ],
  ),
  (
    title: 'الإدارة والحوكمة',
    cards: [
      (section: AppSection.hr, title: 'الموارد البشرية', icon: Icons.badge),
      (section: AppSection.fixedAssets, title: 'الأصول الثابتة', icon: Icons.home_work),
      (section: AppSection.settings, title: 'الإعدادات', icon: Icons.settings),
      (section: AppSection.governance, title: 'الحوكمة والنسخ', icon: Icons.security),
      (section: AppSection.aiAgent, title: 'الوكيل الذكي', icon: Icons.smart_toy),
    ],
  ),
];

/// قائمة مستوية مشتقة من المجموعات — نفس الترتيب المنظّم حصراً؛
/// كل قراءة قديمة (اختبارات التغطية والترتيب) تقرأ من هنا فلا تنفصام
/// بين العرض المجمّع وقائمة الأقسام.
final List<({AppSection section, String title, IconData icon})> kDashboardCards = [
  for (final g in kDashboardGroups) ...g.cards,
];

class DashboardScreen extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenPos;

  /// فتح أي قسم من نوافذ اللوحة (جميع الأقسام/الإجراءات) — null يعني
  /// تجاهل النقر (الاختبارات).
  final void Function(AppSection)? onOpenSection;

  const DashboardScreen({
    super.key,
    required this.state,
    required this.onOpenPos,
    this.onOpenSection,
  });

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
    final role = state.session.role;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // الزر العائم حسب الدور: مدير → قائمة الإجراءات السريعة، كاشير →
        // بيع سريع مباشر، محاسب → قيد/تقرير سريع، أمين مخزن → استلام سريع.
        floatingActionButton: _fabFor(context, role),
        body: SingleChildScrollView(
          // الهامش السفلي 132 يضمن أن آخر عنصر في التمرير يمرّ فوق نطاق
          // الزر العائم كاملاً (الزر الممتد + هامشه) — فلا تراكب مع بطاقة
          // صندوق الليرة ولا أي بطاقة أخرى مهما طال المحتوى.
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 132),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // الرأس المختصر: الفرع + المستخدم + الدور.
              Text(
                'لوحة القيادة',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                'الفرع الرئيسي — المستخدم: ${state.session.userId} '
                '(${state.session.role.ar})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              // سطر تشخيص الإقلاع مخفي افتراضياً بعد استقرار الإقلاع
              // (نفس مفتاح شريط التشخيص) — بياناته باقية والمساحة حرّة.
              ValueListenableBuilder<bool>(
                valueListenable: kDiagnosticsVisible,
                builder: (context, visible, _) => visible
                    ? Column(children: [
                        _BootDiagnosticsLine(state: state),
                        const SizedBox(height: 12),
                      ])
                    : const SizedBox.shrink(),
              ),
              // شريط مؤشرات الأداء حسب الدور — بطاقات مضغوطة من بيانات اليوم.
              _RoleKpiBar(state: state),
              const SizedBox(height: 12),
              // بطاقة التنبيهات الذكية المضغوطة — للكاشير لا تنبيهات
              // تشغيل عامة (ممنوع رؤية الذمم والمشتريات والرواتب).
              if (role != Role.cashier) ...[
                _AlertsCard(state: state),
                const SizedBox(height: 12),
              ],
              // بطاقة أول تشغيل: تظهر حصراً حين أُنشئت الجلسة/البذرة
              // في هذا الإقلاع، ومعها زر إغلاق (×) — وبعد الإغلاق
              // تختفي حصراً ولا تعود في هذه الجلسة
              // (firstRunCardDismissed في AppState).
              if ((state.firstRunSessionCreated || state.firstRunSeedCreated) &&
                  !state.firstRunCardDismissed)
                Card(
                  key: const ValueKey('first-run-card'),
                  color: const Color(0xFFEFF6FF),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                    child: Column(
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: IconButton(
                            key: const ValueKey('first-run-dismiss'),
                            tooltip: 'إخفاء هذه البطاقة',
                            icon: const Icon(Icons.close, size: 20),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => state.dismissFirstRunCard(),
                          ),
                        ),
                        Text(
                          'أول تشغيل: أُنشئ دور مدير افتراضي محلي وجلسة '
                          '«${state.session.userId}» مع الفرع الرئيسي وصندوقي '
                          'الليرة والدولار (عملة أساسية SYP). يمكنك البدء من '
                          'نقطة البيع مباشرة.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              // الإجراءات السريعة المبطنة حسب الدور — 2–4 أزرار فقط.
              _QuickActionsRow(
                state: state,
                onOpenPos: onOpenPos,
                onOpenSection: onOpenSection,
              ),
              const SizedBox(height: 16),
              // أرصدة الصناديق الحية — للمدير حصراً (الصناديق إدارته).
              if (role == Role.manager) ...[
                if (state.registers.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          const Icon(Icons.account_balance_wallet_outlined,
                              size: 40),
                          const SizedBox(height: 8),
                          const Text(
                            'لا توجد صناديق نقدية بعد',
                            style: TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'افتح شاشة «الصناديق والعملات» وأضف صندوقاً '
                            'لتظهر أرصدته هنا.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  _RegistersGrid(registers: state.registers),
                const SizedBox(height: 20),
              ],
              // آخر الفواتير — قائمة مضغوطة بأول 3 فواتير فقط، و«عرض
              // الكل» يفتح تبويب الفواتير فلا القائمة الطويلة تشغل اللوحة.
              // وللكاشير فواتيره هو حصراً (الصنع = معرّف الجلسة).
              _RecentInvoicesCard(
                state: state,
                onOpenSection: onOpenSection,
                mineOnly: role == Role.cashier,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// الزر العائم حسب الدور — المفتاح الواحد «dashboard-quick-actions»
  /// ثابت على كل الأدوار فلا اختبار ينكسر، والسلوك يتغير حسب الدور.
  Widget _fabFor(BuildContext context, Role role) {
    switch (role) {
      case Role.cashier:
        return FloatingActionButton.extended(
          key: const ValueKey('dashboard-quick-actions'),
          onPressed: onOpenPos,
          icon: const Icon(Icons.point_of_sale),
          label: const Text('بيع سريع'),
        );
      case Role.accountant:
        return FloatingActionButton.extended(
          key: const ValueKey('dashboard-quick-actions'),
          onPressed: () => _showQuickActions(context),
          icon: const Icon(Icons.bolt),
          label: const Text('قيد/تقرير سريع'),
        );
      case Role.warehouseKeeper:
        return FloatingActionButton.extended(
          key: const ValueKey('dashboard-quick-actions'),
          onPressed: () => _showQuickActions(context),
          icon: const Icon(Icons.bolt),
          label: const Text('استلام سريع'),
        );
      case Role.manager:
      case Role.hr:
        return FloatingActionButton.extended(
          key: const ValueKey('dashboard-quick-actions'),
          onPressed: () => _showQuickActions(context),
          icon: const Icon(Icons.bolt),
          label: const Text('إجراءات سريعة'),
        );
    }
  }

  /// نافذة «الإجراءات السريعة» — حسب الدور: بيع، فاتورة، تقارير، أصناف،
  /// صناديق (مدير) أو قيد/تقرير (محاسب) أو استلام (أمين مخزن) — كلها من
  /// زر واحد بدل صفوف أزرار دائمة تشغل جسم اللوحة.
  void _showQuickActions(BuildContext context) {
    final role = state.session.role;
    final actions = switch (role) {
      Role.accountant => [
        AppAction(
          'تقارير اليوم',
          icon: Icons.bar_chart,
          onTap: () => onOpenSection?.call(AppSection.reports),
        ),
        AppAction(
          'الحسابات والقيود',
          icon: Icons.receipt_long,
          onTap: () => onOpenSection?.call(AppSection.accounts),
        ),
        AppAction(
          'الصناديق والعملات',
          icon: Icons.account_balance_wallet,
          onTap: () => onOpenSection?.call(AppSection.cashRegisters),
        ),
        AppAction(
          'الفواتير',
          icon: Icons.receipt,
          onTap: () => onOpenSection?.call(AppSection.invoices),
        ),
      ],
      Role.warehouseKeeper => [
        AppAction(
          'الأصناف والمخزون',
          icon: Icons.inventory_2,
          onTap: () => onOpenSection?.call(AppSection.items),
        ),
        AppAction(
          'المشتريات والاستلام',
          icon: Icons.local_shipping,
          onTap: () => onOpenSection?.call(AppSection.purchases),
        ),
        AppAction(
          'التحويلات والباركود',
          icon: Icons.warehouse,
          onTap: () => onOpenSection?.call(AppSection.transfers),
        ),
      ],
      _ => [
        AppAction(
          'بيع سريع — نقطة البيع',
          icon: Icons.point_of_sale,
          color: const Color(0xFF2563EB),
          onTap: onOpenPos,
        ),
        if (onOpenSection != null) ...[
          AppAction(
            'إنشاء فاتورة',
            icon: Icons.receipt,
            onTap: () => onOpenSection!(AppSection.invoices),
          ),
          AppAction(
            'تقارير اليوم',
            icon: Icons.bar_chart,
            onTap: () => onOpenSection!(AppSection.reports),
          ),
          AppAction(
            'الأصناف والمخزون',
            icon: Icons.inventory_2,
            onTap: () => onOpenSection!(AppSection.items),
          ),
          AppAction(
            'الصناديق والعملات',
            icon: Icons.account_balance_wallet,
            onTap: () => onOpenSection!(AppSection.cashRegisters),
          ),
        ],
      ],
    };
    AppActionMenu.show(context, title: 'إجراءات سريعة', actions: actions);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// القراءات الآمنة للمؤشرات — كل فشل يعود صفراً فلا تُسقط اللوحة أبداً
// ═══════════════════════════════════════════════════════════════════════════

/// هل اللحظة اليوم (مقارنة UTC بنمط dashboardKpis نفسه).
bool _isToday(DateTime at) {
  final now = DateTime.now().toUtc();
  final d = at.toUtc();
  return d.year == now.year && d.month == now.month && d.day == now.day;
}

/// عدّادات المخزون: (نفاد، تحت حد الطلب، صلاحية مراقبة = منتهية + موشكة).
(int, int, int) _inventoryCounts(AppState state) {
  try {
    final out = state.items.where((i) => i.qty <= 0).length;
    final low =
        state.items.where((i) => i.qty > 0 && i.minQty > 0 && i.qty < i.minQty).length;
    final expiring = state.activeAlerts
        .where((a) =>
            a.kind == AlertKind.batchExpired ||
            a.kind == AlertKind.batchExpiringSoon)
        .length;
    return (out, low, expiring);
  } catch (_) {
    return (0, 0, 0);
  }
}

/// أرصدة الصناديق: (مجموع الليرة غير الدولارية، مجموع الدولاري) بالميكرو.
(int, int) _registerBalances(AppState state) {
  try {
    var syp = 0;
    var usd = 0;
    for (final r in state.registers) {
      if (r.currencyCode == 'USD') {
        usd += r.balanceMinor;
      } else {
        syp += r.balanceMinor;
      }
    }
    return (syp, usd);
  } catch (_) {
    return (0, 0);
  }
}

/// يوم الكاشير: (مبيعاته اليوم بالليرة، فواتيره اليوم) — فواتيره فقط
/// (createdBy = معرّف الجلسة) والملغاة مستبعدة.
(int, int) _myDay(AppState state) {
  try {
    final me = state.session.userId;
    var sypSales = 0;
    var count = 0;
    for (final inv in state.invoices) {
      if (inv.createdBy != me || inv.status == SalesInvoiceStatus.voided) {
        continue;
      }
      if (!_isToday(inv.createdAt)) continue;
      count++;
      if (inv.currencyCode != 'USD') {
        sypSales += inv.totalMinor;
      }
    }
    return (sypSales, count);
  } catch (_) {
    return (0, 0);
  }
}

/// فواتيري — فواتير الجلسة الحالية حصراً (للكاشير).
List<SalesInvoiceState> _myInvoices(AppState state) {
  final me = state.session.userId;
  try {
    return state.invoices
        .where((i) => i.createdBy == me && i.status != SalesInvoiceStatus.voided)
        .toList();
  } catch (_) {
    return const [];
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// شريط المؤشرات حسب الدور — 4 بطاقات (3 للكاشير) بلا أي مؤشر محجوب
// ═══════════════════════════════════════════════════════════════════════════

class _RoleKpiBar extends StatelessWidget {
  final AppState state;

  const _RoleKpiBar({required this.state});

  @override
  Widget build(BuildContext context) {
    final role = state.session.role;
    final cards = switch (role) {
      Role.manager => _managerCards(),
      Role.accountant => _accountantCards(),
      Role.cashier => _cashierCards(),
      Role.warehouseKeeper => _warehouseCards(),
      Role.hr => _hrCards(),
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        // على الهاتف: شبكة 2×2 مرتاحة بلا تقلص أرقام؛ على العريض: صف واحد.
        if (w < 500) {
          final cardWidth = (w - 8) / 2;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final card in cards)
                SizedBox(width: cardWidth, child: card),
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: cards[i]),
            ],
          ],
        );
      },
    );
  }

  /// مدير: مبيعات اليوم، أرباح اليوم، أرصدة الصناديق (ل.س/$)، تنبيهات المخزون.
  List<Widget> _managerCards() {
    final kpis = state.dashboardKpis;
    final (out, low, expiring) = _inventoryCounts(state);
    final (syp, usd) = _registerBalances(state);
    return [
      _KpiCard(
        label: 'مبيعات اليوم',
        value: MoneyInput.format(kpis.salesMinor),
        icon: Icons.trending_up,
        color: const Color(0xFF2563EB),
      ),
      _KpiCard(
        label: 'أرباح اليوم',
        value: MoneyInput.format(kpis.profitMinor),
        icon: Icons.savings,
        color: const Color(0xFF059669),
      ),
      _KpiCard(
        label: 'أرصدة الصناديق',
        value: 'ل.س ${MoneyInput.format(syp)}',
        secondValue: usd > 0 ? '\$ ${MoneyInput.format(usd)}' : null,
        icon: Icons.account_balance_wallet,
        color: const Color(0xFF0D9488),
      ),
      _KpiCard(
        label: 'تنبيهات المخزون',
        value: '${out + low}',
        subtitle: 'صلاحية مراقبة: $expiring',
        icon: Icons.warning_amber,
        color: (out + low) > 0
            ? const Color(0xFFDC2626)
            : const Color(0xFF64748B),
      ),
    ];
  }

  /// محاسب: مبيعات اليوم، ذمم الموردين، المستحقات الآجلة، حالة الإقفال المالي.
  List<Widget> _accountantCards() {
    final kpis = state.dashboardKpis;
    final unpaidSuppliers = state.supplierInvoices
        .where((s) => s.status != SupplierInvoiceStatus.paid)
        .length;
    final openCredits = state.invoices
        .where((i) =>
            i.status != SalesInvoiceStatus.voided && i.remainingMinor > 0)
        .length;
    var periodClosed = false;
    var periodKey = '—';
    try {
      periodClosed = state.periods.isClosed(DateTime.now());
      periodKey = PeriodLockingService.periodOf(DateTime.now());
    } catch (_) {}
    return [
      _KpiCard(
        label: 'مبيعات اليوم',
        value: MoneyInput.format(kpis.salesMinor),
        icon: Icons.trending_up,
        color: const Color(0xFF2563EB),
      ),
      _KpiCard(
        label: 'ذمم الموردين',
        value: '$unpaidSuppliers',
        subtitle: 'فاتورة غير مسددة',
        icon: Icons.local_shipping,
        color: unpaidSuppliers > 0
            ? const Color(0xFFEA580C)
            : const Color(0xFF64748B),
      ),
      _KpiCard(
        label: 'المستحقات الآجلة',
        value: '$openCredits',
        subtitle: 'فاتورة آجلة مفتوحة',
        icon: Icons.schedule,
        color: openCredits > 0
            ? const Color(0xFF7C3AED)
            : const Color(0xFF64748B),
      ),
      _KpiCard(
        label: 'الإقفال المالي',
        value: periodClosed ? 'مقفلة' : 'مفتوحة',
        subtitle: 'الفترة $periodKey',
        icon: Icons.lock_outline,
        color: periodClosed
            ? const Color(0xFFDC2626)
            : const Color(0xFF059669),
      ),
    ];
  }

  /// كاشير: مبيعاته اليوم، الوردية والصندوق، فواتيره اليوم — بلا أرباح
  /// ولا تكاليف ولا مشتريات ولا إعدادات إطلاقاً.
  List<Widget> _cashierCards() {
    final (mySales, myCount) = _myDay(state);
    final shiftActive = myCount > 0;
    final registerName = state.registers.isEmpty
        ? 'لا صندوق مسجل'
        : state.registers.first.name;
    return [
      _KpiCard(
        label: 'مبيعاتي اليوم',
        value: MoneyInput.format(mySales),
        subtitle: 'خاصة بك حصراً (ل.س)',
        icon: Icons.trending_up,
        color: const Color(0xFF2563EB),
      ),
      _KpiCard(
        label: 'الوردية والصندوق',
        value: shiftActive ? 'نشطة' : 'جاهزة',
        subtitle: registerName,
        icon: Icons.storefront,
        color: shiftActive
            ? const Color(0xFF059669)
            : const Color(0xFF64748B),
      ),
      _KpiCard(
        label: 'فواتيري اليوم',
        value: '$myCount',
        icon: Icons.receipt,
        color: const Color(0xFF7C3AED),
      ),
    ];
  }

  /// موارد بشرية: الموظفون، تنبيهات الرواتب، فواتير اليوم — بلا أي
  /// مؤشر مالي تفصيلي خارج نطاق الدور.
  List<Widget> _hrCards() {
    final kpis = state.dashboardKpis;
    final employees = state.employees.length;
    final payroll = state.activeAlerts
        .where((a) => a.kind == AlertKind.payrollPending)
        .length;
    return [
      _KpiCard(
        label: 'الموظفون النشطون',
        value: '$employees',
        icon: Icons.people,
        color: const Color(0xFF9333EA),
      ),
      _KpiCard(
        label: 'تنبيهات الرواتب',
        value: '$payroll',
        subtitle: 'مسيور بانتظار التنفيذ',
        icon: Icons.payments,
        color: payroll > 0
            ? const Color(0xFFEA580C)
            : const Color(0xFF64748B),
      ),
      _KpiCard(
        label: 'فواتير اليوم',
        value: '${kpis.invoicesCount}',
        icon: Icons.receipt,
        color: const Color(0xFF7C3AED),
      ),
    ];
  }

  /// أمين مخزن: تحت حد الطلب، الصلاحية، أوامر الشراء بانتظار الاستلام،
  /// تحويلات اليوم — بلا أي مؤشر مالي.
  List<Widget> _warehouseCards() {
    final (out, low, expiring) = _inventoryCounts(state);
    final poPending = state.purchaseOrders
        .where((p) => p.status == PurchaseOrderStatus.approved)
        .length;
    final transfersToday =
        state.transferLog.where((t) => _isToday(t.at)).length;
    return [
      _KpiCard(
        label: 'أصناف تحت حد الطلب',
        value: '$low',
        subtitle: 'نفاد كامل: $out',
        icon: Icons.inventory_2,
        color: (low + out) > 0
            ? const Color(0xFFDC2626)
            : const Color(0xFF64748B),
      ),
      _KpiCard(
        label: 'الصلاحية المراقَبة',
        value: '$expiring',
        subtitle: 'منتهية وموشكة على الانتهاء',
        icon: Icons.event_busy,
        color: expiring > 0
            ? const Color(0xFFEA580C)
            : const Color(0xFF64748B),
      ),
      _KpiCard(
        label: 'أوامر شراء بانتظار الاستلام',
        value: '$poPending',
        subtitle: 'معتمدة بلا استلام بعد',
        icon: Icons.local_shipping,
        color: poPending > 0
            ? const Color(0xFFCA8A04)
            : const Color(0xFF64748B),
      ),
      _KpiCard(
        label: 'تحويلات اليوم',
        value: '$transfersToday',
        subtitle: 'بين المستودعات',
        icon: Icons.warehouse,
        color: const Color(0xFF0D9488),
      ),
    ];
  }
}

/// بطاقة مؤشر واحدة — أرقام صغيرة بخط FittedBox فلا فيض على 360.
class _KpiCard extends StatelessWidget {
  final String label;
  final String value;

  /// سطر قيمة ثانٍ (أرصدة الصناديق: ل.س + $) — اختياري.
  final String? secondValue;

  /// سطر توضيحي صغير تحت القيمة — اختياري.
  final String? subtitle;
  final IconData icon;
  final Color color;

  const _KpiCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.secondValue,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    secondValue == null ? value : '$value • $secondValue',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: color,
                    ),
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: color.withOpacity(0.85)),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 9,
                        ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// بطاقة التنبيهات الذكية المضغوطة — أعلى 3 + «عرض الكل» بنافذة كاملة
// ═══════════════════════════════════════════════════════════════════════════

/// بطاقة التنبيهات الذكية — أعلى ثلاثة تنبيهات من خدمة النواة مرتبة
/// حتماً (الحرج أولاً) بألوان الشدة، وزر «عرض الكل» يفتح نافذة كل
/// التنبيهات، وحالة «كل شيء سليم» عند الخلو — قراءة من
/// [AppState.activeAlerts] فقط.
class _AlertsCard extends StatelessWidget {
  final AppState state;

  const _AlertsCard({required this.state});

  /// نافذة كل التنبيهات — قائمة كاملة قابلة للتمرير داخل AppSheet.
  void _showAllAlerts(BuildContext context) {
    AppSheet.show<void>(
      context,
      title: 'كل التنبيهات',
      initialHeight: 0.8,
      builder: (ctx) {
        final alerts = state.activeAlerts;
        if (alerts.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'كل المؤشرات سليمة — لا تنبيهات حالياً',
              style: TextStyle(color: Color(0xFF059669)),
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final alert in alerts) _AlertRow(alert: alert),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final alerts = state.activeAlerts;
    final top = alerts.length > 3 ? alerts.sublist(0, 3) : alerts;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.notifications_active, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'التنبيهات الذكية',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    alerts.isEmpty ? 'لا تنبيهات' : 'الإجمالي: ${alerts.length}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: alerts.isEmpty
                          ? const Color(0xFF059669)
                          : const Color(0xFFDC2626),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // شعارات الوكيل الذكي: كل شارة = نوع تنبيه مجمّع بعدّه، والنقر
            // يفتح إشعاراتها فعلياً — تُقرأ من اللقطة المخزنة حصراً.
            _AgentBadgesRow(state: state),
            const SizedBox(height: 8),
            if (alerts.isEmpty)
              Text(
                'كل شيء سليم — لا نفاد مخزون ولا صلاحيات منتهية ولا ذمم '
                'متأخرة ولا مشاكل سيولة.',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else ...[
              ...List.generate(top.length, (i) => _AlertRow(alert: top[i])),
              if (alerts.length > 3)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('alerts-view-all'),
                    onPressed: () => _showAllAlerts(context),
                    icon: const Icon(Icons.expand_more, size: 18),
                    label: Text('عرض الكل (${alerts.length})'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// سطر تنبيه واحد — الشدة + العنوان + التفصيل بألوان الشدة نفسها.
class _AlertRow extends StatelessWidget {
  final AlertItem alert;

  const _AlertRow({required this.alert});

  Color get _color => switch (alert.severity) {
        AlertSeverity.critical => const Color(0xFFDC2626),
        AlertSeverity.warning => const Color(0xFFEA580C),
        AlertSeverity.info => const Color(0xFF2563EB),
      };

  IconData get _icon => switch (alert.severity) {
        AlertSeverity.critical => Icons.error,
        AlertSeverity.warning => Icons.warning_amber,
        AlertSeverity.info => Icons.info_outline,
      };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_icon, size: 16, color: _color),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${alert.severity.ar}: ${alert.titleAr}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _color,
                  ),
                ),
                Text(
                  alert.detailAr,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// شعارات الوكيل الذكي بالتنبيهات — صف شارات مجمّعة من خدمة النواة
/// (AgentBadgeService عبر اللقطة المخزنة في AppState): كل شارة تحمل
/// نوع التنبيه وعدده وأيقونته بلون الشدة، والنقر عليها يفتح نافذة
/// إشعاراتها الفعلية مرتبة حتماً — فالشارة مدخل للإشعارات لا زخرفة.
class _AgentBadgesRow extends StatelessWidget {
  final AppState state;

  const _AgentBadgesRow({required this.state});

  Color _severityColor(AlertSeverity severity) => switch (severity) {
        AlertSeverity.critical => const Color(0xFFDC2626),
        AlertSeverity.warning => const Color(0xFFEA580C),
        AlertSeverity.info => const Color(0xFF2563EB),
      };

  IconData _kindIcon(AlertKind kind) => switch (kind) {
        AlertKind.outOfStock => Icons.remove_shopping_cart,
        AlertKind.lowStock => Icons.inventory_2,
        AlertKind.batchExpired => Icons.event_busy,
        AlertKind.batchExpiringSoon => Icons.schedule,
        AlertKind.receivableOverdue => Icons.account_balance_wallet,
        AlertKind.payableDue => Icons.local_shipping,
        AlertKind.cashNegative => Icons.savings,
        AlertKind.fxRateMissing => Icons.currency_exchange,
        AlertKind.saasExpired => Icons.cloud_off,
        AlertKind.saasEndingSoon => Icons.cloud_queue,
        AlertKind.saasInvoiceUnpaid => Icons.receipt_long,
        AlertKind.payrollPending => Icons.people,
        AlertKind.assetDepreciationPending => Icons.computer,
      };

  void _openNotifications(BuildContext context, AgentBadge badge) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            'إشعارات: ${badge.labelAr} (${badge.count})',
            style: const TextStyle(fontSize: 16),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: badge.notifications.length,
              itemBuilder: (ctx, i) {
                final a = badge.notifications[i];
                final color = _severityColor(a.severity);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${a.severity.ar}: ${a.titleAr}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: color,
                          )),
                      Text(a.detailAr,
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                );
              },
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

  @override
  Widget build(BuildContext context) {
    final summary = state.activeBadges;
    if (summary.isSafe) {
      return Row(
        children: [
          const Icon(Icons.verified_user,
              size: 16, color: Color(0xFF059669)),
          const SizedBox(width: 4),
          Expanded(
            child: Text(summary.statusAr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 11, color: Color(0xFF059669))),
          ),
        ],
      );
    }
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final badge in summary.badges)
          InkWell(
            onTap: () => _openNotifications(context, badge),
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: _severityColor(badge.severity), width: 1),
                color: _severityColor(badge.severity).withOpacity(0.08),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_kindIcon(badge.kind),
                      size: 13, color: _severityColor(badge.severity)),
                  const SizedBox(width: 4),
                  Text(
                    '${badge.labelAr} ${badge.count}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: _severityColor(badge.severity),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// شبكة جميع الأقسام — نافذة عند الطلب حصراً (م_PUBLIC لاستخدامها في الـ Sheet)
// ═══════════════════════════════════════════════════════════════════════════

/// شبكة الأقسام — عمودان على الهاتف وأربعة على العريض، وكل بطاقة تفتح
/// شاشتها. البطاقات المغلقة RBAC لا تُبنى أصلاً فلا تظهر ولا تُعرف.
/// منذ 6.4.0 تُعرض داخل نافذة «جميع الأقسام» بدل الشاشة الرئيسية.
class DashboardSectionsGrid extends StatelessWidget {
  final AppState state;
  final void Function(AppSection)? onOpenSection;

  const DashboardSectionsGrid({
    super.key,
    required this.state,
    this.onOpenSection,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final columns = w < 500 ? 2 : (w < 900 ? 3 : 4);
        final gap = 8.0;
        final cardWidth = (w - gap * (columns - 1)) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // تنظيم الشاشات: أربع مجموعات مُعنونة بترتيب دورة العمل —
            // كل مجموعة ترشّح RBAC أولًا فلا تظهر إلا أقسام الدور المسموح.
            for (final group in kDashboardGroups)
              if (group.cards.any((c) => state.canSee(c.section))) ...[
                Padding(
                  key: ValueKey('group-${group.title}'),
                  padding: const EdgeInsets.only(top: 10, bottom: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: Color(0xFF2563EB),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        group.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Divider(color: Color(0xFFCBD5E1)),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (var i = 0; i < group.cards.length; i++)
                      if (state.canSee(group.cards[i].section))
                        SizedBox(
                          width: cardWidth,
                          child: _SectionCard(
                            title: group.cards[i].title,
                            icon: group.cards[i].icon,
                            color: kSectionColors[i % kSectionColors.length],
                            onTap: () =>
                                onOpenSection?.call(group.cards[i].section),
                          ),
                        ),
                  ],
                ),
              ],
          ],
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 26),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// الإجراءات السريعة المبطنة — 2–4 أزرار حسب الدور حصراً
// ═══════════════════════════════════════════════════════════════════════════

class _QuickActionsRow extends StatelessWidget {
  final AppState state;
  final VoidCallback onOpenPos;
  final void Function(AppSection)? onOpenSection;

  const _QuickActionsRow({
    required this.state,
    required this.onOpenPos,
    this.onOpenSection,
  });

  /// نافذة «ورديتي» للكاشير — ملخص يومه الحقيقي من النواة: مبيعاته
  /// وفواتيره والصندوق الحالي، بلا أي مؤشر مالي محجوب عنه.
  void _showMyShift(BuildContext context) {
    final (mySales, myCount) = _myDay(state);
    final registerName = state.registers.isEmpty
        ? 'لا صندوق مسجل'
        : state.registers.first.name;
    AppSheet.show<void>(
      context,
      title: 'ورديتي اليوم',
      initialHeight: 0.5,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: const Icon(Icons.trending_up),
            title: const Text('مبيعاتي اليوم (ل.س)'),
            trailing: Text(MoneyInput.format(mySales),
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          ListTile(
            leading: const Icon(Icons.receipt),
            title: const Text('فواتيري اليوم'),
            trailing: Text('$myCount',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet),
            title: const Text('الصندوق الحالي'),
            trailing: Text(registerName,
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = state.session.role;
    final openSection = onOpenSection;
    final sectionButton = (String label, AppSection section) => OutlinedButton(
          onPressed: openSection == null ? null : () => openSection(section),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          child: Text(label),
        );
    return switch (role) {
      // مدير: نقطة البيع بارزة + الفواتير + التقارير + المزيد/الأقسام.
      Role.manager => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const ValueKey('qa-pos'),
              onPressed: onOpenPos,
              icon: const Icon(Icons.point_of_sale),
              label: const Text('نقطة البيع'),
              style: FilledButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
            sectionButton('الفواتير', AppSection.invoices),
            sectionButton('التقارير', AppSection.reports),
            OutlinedButton.icon(
              key: const ValueKey('dashboard-all-sections'),
              onPressed: openSection == null
                  ? null
                  : () => _openAllSections(context),
              icon: const Icon(Icons.grid_view, size: 18),
              label: const Text('المزيد/الأقسام'),
            ),
          ],
        ),
      // كاشير: نقطة البيع زر ضخم + ورديتي + فواتيري — لا غير.
      Role.cashier => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton.icon(
                key: const ValueKey('qa-pos'),
                onPressed: onOpenPos,
                icon: const Icon(Icons.point_of_sale),
                label: const Text(
                  'نقطة البيع — بيع سريع',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('qa-my-shift'),
                  onPressed: () => _showMyShift(context),
                  icon: const Icon(Icons.storefront, size: 18),
                  label: const Text('ورديتي'),
                ),
                sectionButton('فواتيري', AppSection.invoices),
              ],
            ),
          ],
        ),
      // محاسب: الفواتير + التقارير + الحسابات + الصناديق.
      Role.accountant => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            sectionButton('الفواتير', AppSection.invoices),
            sectionButton('التقارير', AppSection.reports),
            sectionButton('الحسابات', AppSection.accounts),
            sectionButton('الصناديق', AppSection.cashRegisters),
          ],
        ),
      // أمين مخزن: الأصناف والمخزون + المشتريات والاستلام + التحويلات.
      Role.warehouseKeeper => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            sectionButton('الأصناف والمخزون', AppSection.items),
            sectionButton('المشتريات والاستلام', AppSection.purchases),
            sectionButton('التحويلات', AppSection.transfers),
          ],
        ),
      Role.hr => Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            sectionButton('الفواتير', AppSection.invoices),
            sectionButton('التقارير', AppSection.reports),
          ],
        ),
    };
  }

  /// فتح نافذة «جميع الأقسام» من الصف — نفس نافذة اللوحة.
  void _openAllSections(BuildContext context) {
    AppSheet.show<void>(
      context,
      title: 'جميع الأقسام',
      initialHeight: 0.9,
      builder: (sheetCtx) => DashboardSectionsGrid(
        state: state,
        onOpenSection: onOpenSection == null
            ? null
            : (section) {
                Navigator.of(sheetCtx).pop();
                onOpenSection!(section);
              },
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// آخر الفواتير — 3 حصراً + «عرض الكل»، وللكاشير فواتيره وحده
// ═══════════════════════════════════════════════════════════════════════════

class _RecentInvoicesCard extends StatelessWidget {
  final AppState state;
  final void Function(AppSection)? onOpenSection;

  /// الكاشير يرى فواتيره هو حصراً (createdBy = معرّف الجلسة).
  final bool mineOnly;

  const _RecentInvoicesCard({
    required this.state,
    this.onOpenSection,
    this.mineOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final invoices =
        mineOnly ? _myInvoices(state) : List<SalesInvoiceState>.from(state.invoices);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                mineOnly ? 'آخر فواتيري' : 'آخر فواتير البيع',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            if (onOpenSection != null)
              TextButton.icon(
                key: const ValueKey('view-all-invoices'),
                onPressed: () => onOpenSection!(AppSection.invoices),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('عرض الكل'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ...invoices.take(3).map((i) => Card(
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.receipt_long),
                title: Text('${i.id} — ${i.customerId ?? "بيع نقدي"}'),
                subtitle: Text(
                  '${MoneyInput.format(i.totalMinor)} ${i.currencyCode}'
                  ' • ${(i.exchangeRateMicro / 1000000).toStringAsFixed(2)}'
                  ' • ${i.status == SalesInvoiceStatus.paid ? "مسددة" : "آجلة"}',
                ),
              ),
            )),
        if (invoices.isEmpty)
          Text(
            'لا فواتير بعد — ابدأ من نقطة البيع.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// التشخيص وحالات الإقلاع — كما هي، مخفية افتراضياً بلا أي استثناء
// ═══════════════════════════════════════════════════════════════════════════

/// سطر التشخيص الحي أعلى اللوحة — حالة المخزن والجلسة والعدادات والخطوة.
///
/// مؤقت بحكم التشخيص: يُظهر على الجهاز الحقيقي حرفياً أين وصل الإقلاع،
/// فلا تظل أي حالة عمياء. أي فشل في العدادات يظهر «؟» ولا يُسقط السطر.
/// مخفي افتراضياً — لا يظهر إلا بمفتاح التشخيص الموحد.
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
