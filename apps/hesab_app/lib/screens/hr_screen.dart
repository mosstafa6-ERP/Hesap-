/// شاشة الموارد البشرية 2026 — القسم الكامل بجودة وسلاسة على مقاس الهاتف:
///
/// 1. قائمة الموظفين: بحث بالاسم/الرقم/الهاتف، فلاتر (الكل/نشط/في إجازة/
///    معطل) وفلترة بالقسم، وبطاقة مختصرة بملخص سريع (حضور اليوم، رصيد
///    السلفة، رصيد الإجازة السنوية).
/// 2. تسجيل/تعديل موظف بنموذج شامل داخل نافذة سفلية قابلة للتمرير.
/// 3. الحضور والانصراف: منتقي التاريخ والوقت + «حضور الآن» و«انصراف
///    الآن» بضغطة واحدة — لا حقول دقائق 0-1439 إطلاقاً.
/// 4. الإجازات بأنواعها (سنوية/مرضية/طارئة/بدون راتب) بحساب الأيام
///    تلقائياً وخصم الرصيد السنوي.
/// 5. السلف بخطة سداد تقسيطية مع عرض المتبقي لكل سلفة.
/// 6. مسير الرواتب: معاينة قبل التنفيذ، اعتماد ذرّي، قسيمة راتب لكل
///    موظف قابلة للمشاركة، وسجل المسيورات السابقة.
/// 7. تعطيل/إنهاء خدمة بتسوية نهائية مبسطة، ويُرفض وعلى الموظف سلفة.
/// 8. تقارير الموارد البشرية في نافذة واحدة قابلة للتمرير ومشاركة نصية.
/// 9. رسائل عربية وودّية حصراً — لا نصوص تقنية ولا أسماء استثناءات ولا
///    أسماء صلاحيات، وSnackBar أخضر للنجاح وأحمر للرفض بلا معلّق.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';
import '../widgets/app_empty_state.dart';
import '../widgets/app_ui.dart';
import '../widgets/document_timeline.dart';
import '../widgets/skeleton.dart';

/// تسمية العملة للعرض — ل.س لليرة و$ للدولار والرمز نفسه لغيرهما.
String currencyLabelAr(String code) => switch (code.toUpperCase()) {
      'SYP' || 'SYR' => 'ل.س',
      'USD' => '\$',
      _ => code,
    };

/// تنسيق دقيقة منذ منتصف الليل إلى «HH:MM».
String fmtTimeOfDay(int minutes) {
  final m = minutes.clamp(0, 1439);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// تنسيق مبلغ بالعملة — عرض حصراً والقيم int مخزنة.
String fmtMoney(int minor, String currency) =>
    '${formatMinorGrouped(minor)} ${currencyLabelAr(currency)}';

/// شاشة الموارد البشرية الكاملة.
class HrScreen extends StatefulWidget {
  /// حالة التطبيق المحقونة.
  final AppState state;

  const HrScreen({super.key, required this.state});

  @override
  State<HrScreen> createState() => _HrScreenState();
}

class _HrScreenState extends State<HrScreen> {
  String _query = '';
  String _statusFilter = 'all';
  String? _deptFilter;

  AppState get _state => widget.state;

  bool get _hasManageHr => Rbac.has(_state.session, Permission.manageHr);

  // ── حالة الموظف للعرض ──

  String _statusOf(EmployeeState e) {
    if (e.isDeleted) return 'معطل';
    if (_state.hrService.isOnLeaveToday(e.id, DateTime.now())) {
      return 'في إجازة';
    }
    return 'نشط';
  }

  Color _statusColor(String status) => switch (status) {
        'نشط' => Colors.green.shade700,
        'في إجازة' => Colors.orange.shade700,
        _ => Colors.blueGrey,
      };

  AttendanceRecord? _todayAttendance(String employeeId) {
    final now = DateTime.now();
    for (final r in _state.db.attendance) {
      if (r.employeeId == employeeId &&
          r.day.year == now.year &&
          r.day.month == now.month &&
          r.day.day == now.day) {
        return r;
      }
    }
    return null;
  }

  List<String> get _departments {
    final set = <String>{};
    for (final e in _state.employeesAll) {
      if (e.department.trim().isNotEmpty) set.add(e.department.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  List<EmployeeState> get _visibleEmployees {
    final q = _query.trim().toLowerCase();
    return _state.employeesAll.where((e) {
      final status = _statusOf(e);
      if (_statusFilter == 'active' && status != 'نشط') return false;
      if (_statusFilter == 'onLeave' && status != 'في إجازة') return false;
      if (_statusFilter == 'disabled' && status != 'معطل') return false;
      if (_deptFilter != null && e.department != _deptFilter) return false;
      if (q.isEmpty) return true;
      return e.name.toLowerCase().contains(q) ||
          e.id.toLowerCase().contains(q) ||
          e.phone.toLowerCase().contains(q);
    }).toList();
  }

  // ── النوافذ ──

  void _openEmployeeForm({EmployeeState? existing}) {
    AppSheet.show<void>(
      context,
      title: existing == null ? 'تسجيل موظف جديد' : 'تعديل بيانات الموظف',
      initialHeight: 0.85,
      builder: (ctx) => _EmployeeFormSheet(
        state: _state,
        existing: existing,
        onDone: (message, ok) {
          Navigator.of(ctx).pop();
          showSnack(context, message, ok: ok);
        },
      ),
    );
  }

  void _openAttendanceSheet(String employeeId, String employeeName) {
    AppSheet.show<void>(
      context,
      title: 'تسجيل حضور — $employeeName',
      initialHeight: 0.8,
      builder: (ctx) => _AttendanceSheet(
        state: _state,
        employeeId: employeeId,
        onDone: (message, ok) {
          Navigator.of(ctx).pop();
          showSnack(context, message, ok: ok);
        },
      ),
    );
  }

  void _openLeaveSheet(String employeeId, String employeeName) {
    AppSheet.show<void>(
      context,
      title: 'اعتماد إجازة — $employeeName',
      initialHeight: 0.8,
      builder: (ctx) => _LeaveSheet(
        state: _state,
        employeeId: employeeId,
        onDone: (message, ok) {
          Navigator.of(ctx).pop();
          showSnack(context, message, ok: ok);
        },
      ),
    );
  }

  void _openAdvanceSheet(String employeeId, String employeeName) {
    AppSheet.show<void>(
      context,
      title: 'صرف سلفة — $employeeName',
      initialHeight: 0.8,
      builder: (ctx) => _AdvanceSheet(
        state: _state,
        employeeId: employeeId,
        onDone: (message, ok) {
          Navigator.of(ctx).pop();
          showSnack(context, message, ok: ok);
        },
      ),
    );
  }

  void _openPayrollSheet() {
    AppSheet.show<void>(
      context,
      title: 'تشغيل مسير رواتب',
      initialHeight: 0.88,
      builder: (ctx) => _PayrollSheet(
        state: _state,
        onDone: (message, ok) {
          showSnack(context, message, ok: ok);
        },
      ),
    );
  }

  void _openDeactivateSheet(EmployeeState e) {
    AppSheet.show<void>(
      context,
      title: 'تعطيل / إنهاء خدمة — ${e.name}',
      initialHeight: 0.8,
      builder: (ctx) => _DeactivateSheet(
        state: _state,
        employee: e,
        onDone: (message, ok) {
          Navigator.of(ctx).pop();
          showSnack(context, message, ok: ok);
        },
      ),
    );
  }

  void _openPayslipSheet(PayrollResult result, EmployeeState? employee) {
    AppSheet.show<void>(
      context,
      title: 'قسيمة الراتب — ${result.period}',
      initialHeight: 0.75,
      builder: (ctx) => _PayslipSheet(
        state: _state,
        result: result,
        employee: employee,
      ),
    );
  }

  void _openProfileSheet(EmployeeState e) {
    AppSheet.show<void>(
      context,
      title: 'ملف الموظف — ${e.name}',
      initialHeight: 0.88,
      scrollable: false,
      builder: (ctx) => _ProfileSheet(
        state: _state,
        employeeId: e.id,
        onAction: (message, ok) => showSnack(context, message, ok: ok),
        onOpenForm: () {
          Navigator.of(ctx).pop();
          _openEmployeeForm(existing: _state.db.employees[e.id]);
        },
        onOpenAttendance: () {
          Navigator.of(ctx).pop();
          _openAttendanceSheet(e.id, e.name);
        },
        onOpenLeave: () {
          Navigator.of(ctx).pop();
          _openLeaveSheet(e.id, e.name);
        },
        onOpenAdvance: () {
          Navigator.of(ctx).pop();
          _openAdvanceSheet(e.id, e.name);
        },
        onOpenPayslip: (r) {
          Navigator.of(ctx).pop();
          _openPayslipSheet(r, _state.db.employees[r.employeeId]);
        },
      ),
    );
  }

  void _openMoreMenu(EmployeeState e) {
    final lastPayroll = _lastPayrollOf(e.id);
    AppActionMenu.show(context, title: 'إجراءات — ${e.name}', actions: [
      AppAction('ملف الموظف',
          icon: Icons.person, onTap: () => _openProfileSheet(e)),
      AppAction('تعديل الموظف',
          icon: Icons.edit, onTap: () => _openEmployeeForm(existing: e)),
      AppAction('كشف السلف',
          icon: Icons.account_balance_wallet,
          onTap: () => _openProfileSheet(e)),
      if (lastPayroll != null)
        AppAction('قسيمة آخر راتب',
            icon: Icons.receipt_long,
            onTap: () => _openPayslipSheet(
                lastPayroll, _state.db.employees[e.id])),
      AppAction('تسجيل غياب',
          icon: Icons.event_busy, onTap: () => _openAbsenceSheet(e)),
      AppAction('تعطيل / إنهاء خدمة',
          icon: Icons.person_off,
          color: Colors.red.shade700,
          onTap: () => _openDeactivateSheet(e)),
    ]);
  }

  void _openAbsenceSheet(EmployeeState e) {
    AppSheet.show<void>(
      context,
      title: 'تسجيل غياب — ${e.name}',
      initialHeight: 0.6,
      builder: (ctx) => _AbsenceSheet(
        state: _state,
        employee: e,
        onDone: (message, ok) {
          Navigator.of(ctx).pop();
          showSnack(context, message, ok: ok);
        },
      ),
    );
  }

  void _openReportsSheet() {
    AppSheet.show<void>(
      context,
      title: 'تقارير الموارد البشرية',
      initialHeight: 0.88,
      builder: (ctx) => _ReportsSheet(state: _state),
    );
  }

  PayrollResult? _lastPayrollOf(String employeeId) {
    PayrollResult? last;
    for (final r in _state.db.payrollRuns.values) {
      if (r.employeeId != employeeId) continue;
      if (last == null || r.paidAt.isAfter(last.paidAt)) last = r;
    }
    return last;
  }

  // ── الواجهة ──

  @override
  Widget build(BuildContext context) {
    if (!_hasManageHr) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Center(
          child: Card(
            margin: const EdgeInsets.all(16),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 40),
                  const SizedBox(height: 12),
                  const Text(
                    'هذا القسم متاح للمدير والمحاسب ومسؤول الموارد البشرية فقط',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'لإدارة الموظفين والحضور والإجازات والسلف والمسيورات، '
                    'جرّب الدخول بحساب ذي صلاحية الإدارة.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final employees = _visibleEmployees;
    final activeCount =
        _state.employeesAll.where((e) => _statusOf(e) == 'نشط').length;

    return Directionality(
      textDirection: TextDirection.rtl,
      // Pull-to-refresh الموحد + هياكل عظمية أثناء التحديث الحي —
      // قائمة الموظفين الحية تُعاد بالسحب فتظهر الهياكل ثم تعود.
      child: RefreshIndicator(
        onRefresh: () => _state.refresh(),
        child: SkeletonOverlay(
          refreshing: _state.refreshing,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الموارد البشرية',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'إدارة موظفيك: الحضور والإجازات والسلف ومسيور الرواتب — '
              'أزرار واضحة ورسائل بسيطة، وكل عملية محفوظة وموثّقة.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('hr-add-employee'),
                    onPressed: () => _openEmployeeForm(),
                    icon: const Icon(Icons.person_add_alt, size: 18),
                    label: const Text('تسجيل موظف'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('hr-payroll-open'),
                    onPressed: _openPayrollSheet,
                    icon: const Icon(Icons.request_quote, size: 18),
                    label: const Text('مسير الرواتب'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('hr-reports'),
                    onPressed: _openReportsSheet,
                    icon: const Icon(Icons.assessment_outlined, size: 18),
                    label: const Text('تقارير الموارد البشرية'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('hr-payroll-history'),
                    onPressed: _openPayrollHistorySheet,
                    icon: const Icon(Icons.history, size: 18),
                    label: const Text('سجل المسيرات'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('hr-search'),
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: 'بحث بالاسم أو الرقم الوظيفي أو الهاتف',
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _filterChip('all', 'الكل'),
                _filterChip('active', 'نشط ($activeCount)'),
                _filterChip(
                    'onLeave',
                    'في إجازة (${_state.employeesAll.where((e) => _statusOf(e) == 'في إجازة').length})'),
                _filterChip(
                    'disabled',
                    'معطل (${_state.employeesAll.where((e) => _statusOf(e) == 'معطل').length})'),
                for (final dept in _departments)
                  FilterChip(
                    key: ValueKey('hr-dept-${dept.hashCode.abs()}'),
                    selected: _deptFilter == dept,
                    label: Text('قسم: $dept',
                        style: const TextStyle(fontSize: 12)),
                    onSelected: (sel) =>
                        setState(() => _deptFilter = sel ? dept : null),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (employees.isEmpty)
              AppEmptyState(
                icon: Icons.badge_outlined,
                title: _query.isEmpty && _statusFilter == 'all'
                    ? 'لا موظفين مسجلين بعد'
                    : 'لا نتائج مطابقة للبحث أو الفلترة',
                subtitle: _query.isEmpty && _statusFilter == 'all'
                    ? 'سجّل موظفيك لتفعيل الحضور والإجازات والسلف '
                        'ومسيور الرواتب الشهرية.'
                    : 'جرّب كلمة بحث أخرى أو أعد ضبط الفلاتر.',
              )
            else
              ...employees.map(_buildEmployeeCard),
            const SizedBox(height: 12),
          ],
        ),
        ),
        ),
      ),
    );
  }

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Widget _filterChip(String value, String label) {
    return FilterChip(
      key: ValueKey('hr-filter-$value'),
      selected: _statusFilter == value,
      label: Text(label, style: const TextStyle(fontSize: 12)),
      onSelected: (sel) => setState(() => _statusFilter = sel ? value : 'all'),
    );
  }

  Widget _buildEmployeeCard(EmployeeState e) {
    final status = _statusOf(e);
    final advanceDebt = _state.hrService.advanceOutstanding(e.id);
    final leaveRemaining = _state.hrService.remainingAnnualLeave(e.id);
    final today = _todayAttendance(e.id);
    final todayAr = today == null
        ? 'غياب'
        : (today.isOngoing
            ? 'حاضر ${fmtTimeOfDay(today.checkInMinutes)}'
            : 'داخل ${fmtTimeOfDay(today.checkInMinutes)} • '
                'خارج ${fmtTimeOfDay(today.checkOutMinutes!)}');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.badge_outlined, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    onTap: () => _openProfileSheet(e),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${e.name} (${e.id})',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                        Text(
                          '${e.position}'
                          '${e.department.isEmpty ? '' : ' • ${e.department}'}'
                          ' • راتب أساسي: ${fmtMoney(e.baseSalaryMinor, e.currency)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _statusColor(status),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest
                    .withOpacity(0.4),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text('حضور اليوم: $todayAr',
                      style: const TextStyle(fontSize: 12)),
                  Text(
                      'رصيد السلفة: ${fmtMoney(advanceDebt, e.currency)}',
                      style: const TextStyle(fontSize: 12)),
                  Text('الإجازة السنوية: $leaveRemaining يوم',
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _cardAction(
                  key: ValueKey('hr-att-${e.id}'),
                  icon: Icons.access_time,
                  label: 'حضور',
                  onTap: e.isDeleted
                      ? null
                      : () => _openAttendanceSheet(e.id, e.name),
                ),
                _cardAction(
                  key: ValueKey('hr-leave-${e.id}'),
                  icon: Icons.event_available,
                  label: 'إجازة',
                  onTap: e.isDeleted
                      ? null
                      : () => _openLeaveSheet(e.id, e.name),
                ),
                _cardAction(
                  key: ValueKey('hr-adv-${e.id}'),
                  icon: Icons.payments,
                  label: 'سلفة',
                  onTap: e.isDeleted
                      ? null
                      : () => _openAdvanceSheet(e.id, e.name),
                ),
                _cardAction(
                  key: ValueKey('hr-payroll-${e.id}'),
                  icon: Icons.request_quote,
                  label: 'مسير',
                  onTap: e.isDeleted ? null : _openPayrollSheet,
                ),
                _cardAction(
                  key: ValueKey('hr-more-${e.id}'),
                  icon: Icons.more_vert,
                  label: 'المزيد',
                  onTap: () => _openMoreMenu(e),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardAction({
    required ValueKey<String> key,
    required IconData icon,
    required String label,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: OutlinedButton.icon(
        key: key,
        onPressed: onTap,
        icon: Icon(icon, size: 15),
        label: Text(label, style: const TextStyle(fontSize: 12)),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          minimumSize: const Size(0, 34),
        ),
      ),
    );
  }

  void _openPayrollHistorySheet() {
    AppSheet.show<void>(
      context,
      title: 'سجل المسيرات السابقة',
      initialHeight: 0.85,
      builder: (ctx) => _PayrollHistorySheet(
        state: _state,
        onOpenPayslip: (r) {
          Navigator.of(ctx).pop();
          _openPayslipSheet(r, _state.db.employees[r.employeeId]);
        },
        onOpenBatch: (b) {
          Navigator.of(ctx).pop();
          AppSheet.show<void>(
            context,
            title: 'تفاصيل المسير ${b.id} — ${b.period}',
            initialHeight: 0.88,
            builder: (ctx2) => _PayrollBatchDetailSheet(
              state: _state,
              batch: b,
              onOpenPayslip: (r) {
                Navigator.of(ctx2).pop();
                _openPayslipSheet(r, _state.db.employees[r.employeeId]);
              },
            ),
          );
        },
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// نموذج تسجيل/تعديل الموظف — حقول شاملة وتحقق فوري برسائل عربية
// ═══════════════════════════════════════════════════════════════════════

class _EmployeeFormSheet extends StatefulWidget {
  final AppState state;
  final EmployeeState? existing;
  final void Function(String message, bool ok) onDone;

  const _EmployeeFormSheet({
    required this.state,
    required this.existing,
    required this.onDone,
  });

  @override
  State<_EmployeeFormSheet> createState() => _EmployeeFormSheetState();
}

class _EmployeeFormSheetState extends State<_EmployeeFormSheet> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _idNumber;
  late final TextEditingController _position;
  late final TextEditingController _department;
  late final TextEditingController _salary;
  late final TextEditingController _housing;
  late final TextEditingController _transport;
  late final TextEditingController _phoneAllowance;
  late final TextEditingController _deductions;
  late final TextEditingController _leaveDays;
  String _contractType = 'fullTime';
  String _currency = 'SYP';
  DateTime? _hireDate;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _phone = TextEditingController(text: e?.phone ?? '');
    _idNumber = TextEditingController(text: e?.idNumber ?? '');
    _position = TextEditingController(text: e?.position ?? '');
    _department = TextEditingController(text: e?.department ?? '');
    _salary = TextEditingController(
        text: e == null ? '' : MoneyInput.format(e.baseSalaryMinor));
    _housing = TextEditingController(
        text: e == null || e.housingAllowanceMinor == 0
            ? ''
            : MoneyInput.format(e.housingAllowanceMinor));
    _transport = TextEditingController(
        text: e == null || e.transportAllowanceMinor == 0
            ? ''
            : MoneyInput.format(e.transportAllowanceMinor));
    _phoneAllowance = TextEditingController(
        text: e == null || e.phoneAllowanceMinor == 0
            ? ''
            : MoneyInput.format(e.phoneAllowanceMinor));
    _deductions = TextEditingController(
        text: e == null || e.fixedDeductionsMinor == 0
            ? ''
            : MoneyInput.format(e.fixedDeductionsMinor));
    _leaveDays = TextEditingController(text: '${e?.annualLeaveDays ?? 21}');
    _contractType = e?.contractType ?? 'fullTime';
    _currency = e?.currency ?? 'SYP';
    _hireDate = e?.hireDate;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _idNumber.dispose();
    _position.dispose();
    _department.dispose();
    _salary.dispose();
    _housing.dispose();
    _transport.dispose();
    _phoneAllowance.dispose();
    _deductions.dispose();
    _leaveDays.dispose();
    super.dispose();
  }

  int? _parseMoney(String text) {
    try {
      return MoneyInput.parseToMinor(text);
    } on ArgumentError {
      return null;
    }
  }

  Future<void> _pickHireDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _hireDate ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _hireDate = picked);
  }

  void _submit() {
    final name = _name.text.trim();
    final position = _position.text.trim();
    final salary = _parseMoney(_salary.text);
    if (name.isEmpty) {
      setState(() => _error = 'اسم الموظف إلزامي');
      return;
    }
    if (position.isEmpty) {
      setState(() => _error = 'المسمى الوظيفي إلزامي');
      return;
    }
    if (salary == null || salary <= 0) {
      setState(() => _error = 'الراتب الأساسي إلزامي وأكبر من صفر');
      return;
    }
    final leaveDays = int.tryParse(_leaveDays.text.trim());
    if (leaveDays == null || leaveDays < 0) {
      setState(() => _error = 'رصيد الإجازة السنوية رقم غير سالب');
      return;
    }
    final housing = _housing.text.trim().isEmpty
        ? 0
        : (_parseMoney(_housing.text) ?? -1);
    if (housing < 0) {
      setState(() => _error = 'بدل السكن مبلغ صحيح أو اتركه فارغاً');
      return;
    }
    final transport = _transport.text.trim().isEmpty
        ? 0
        : (_parseMoney(_transport.text) ?? -1);
    if (transport < 0) {
      setState(() => _error = 'بدل المواصلات مبلغ صحيح أو اتركه فارغاً');
      return;
    }
    final phoneAllowance = _phoneAllowance.text.trim().isEmpty
        ? 0
        : (_parseMoney(_phoneAllowance.text) ?? -1);
    if (phoneAllowance < 0) {
      setState(() => _error = 'بدل الهاتف مبلغ صحيح أو اتركه فارغاً');
      return;
    }
    final deductions = _deductions.text.trim().isEmpty
        ? 0
        : (_parseMoney(_deductions.text) ?? -1);
    if (deductions < 0) {
      setState(() => _error = 'الخصم الثابت مبلغ صحيح أو اتركه فارغاً');
      return;
    }

    final existing = widget.existing;
    final result = widget.state.runOp('hr-employee-form', () {
      if (existing == null) {
        final emp = widget.state.hrService.createEmployee(
          session: widget.state.session,
          name: name,
          position: position,
          baseSalaryMinor: salary,
          currency: _currency,
          phone: _phone.text.trim(),
          idNumber: _idNumber.text.trim(),
          department: _department.text.trim(),
          hireDate: _hireDate,
          contractType: _contractType,
          housingAllowanceMinor: housing,
          transportAllowanceMinor: transport,
          phoneAllowanceMinor: phoneAllowance,
          fixedDeductionsMinor: deductions,
          annualLeaveDays: leaveDays,
          at: DateTime.now().toUtc(),
        );
        return 'تم تسجيل الموظف «${emp.name}» برقم ${emp.id}';
      } else {
        final emp = widget.state.hrService.updateEmployee(
          session: widget.state.session,
          employeeId: existing.id,
          name: name,
          position: position,
          baseSalaryMinor: salary,
          phone: _phone.text.trim(),
          idNumber: _idNumber.text.trim(),
          department: _department.text.trim(),
          hireDate: _hireDate,
          contractType: _contractType,
          housingAllowanceMinor: housing,
          transportAllowanceMinor: transport,
          phoneAllowanceMinor: phoneAllowance,
          fixedDeductionsMinor: deductions,
          annualLeaveDays: leaveDays,
          at: DateTime.now().toUtc(),
        );
        return 'حُدّثت بيانات الموظف «${emp.name}» بنجاح — السجلات '
            'السابقة محفوظة كما هي';
      }
    });
    widget.onDone(result.message, result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final hint =
        TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.outline);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _error!,
              style: TextStyle(
                  color: Colors.red.shade700, fontWeight: FontWeight.bold),
            ),
          ),
        TextField(
          key: const ValueKey('hr-form-name'),
          controller: _name,
          decoration: const InputDecoration(
            labelText: 'الاسم الكامل (إلزامي)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم الهاتف',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _idNumber,
                decoration: const InputDecoration(
                  labelText: 'الهوية / الإقامة',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('hr-form-position'),
                controller: _position,
                decoration: const InputDecoration(
                  labelText: 'الوظيفة (إلزامية)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _department,
                decoration: const InputDecoration(
                  labelText: 'القسم',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: _pickHireDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'تاريخ التعيين',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.calendar_month, size: 18),
                  ),
                  child: Text(
                    _hireDate == null
                        ? 'اختر التاريخ'
                        : '${_hireDate!.year}-${_hireDate!.month.toString().padLeft(2, '0')}-${_hireDate!.day.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _contractType,
                isExpanded: true,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'نوع العقد',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                      value: 'fullTime',
                      child: Text('دوام كامل',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(
                      value: 'partTime',
                      child: Text('دوام جزئي',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(
                      value: 'temporary',
                      child: Text('مؤقت',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13))),
                ],
                onChanged: (v) =>
                    setState(() => _contractType = v ?? 'fullTime'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _currency,
                isExpanded: true,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'عملة الراتب',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                      value: 'SYP',
                      child: Text('ليرة سورية',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13))),
                  DropdownMenuItem(
                      value: 'USD',
                      child: Text('دولار أمريكي',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13))),
                ],
                onChanged: (v) => setState(() => _currency = v ?? 'SYP'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('hr-form-salary'),
                controller: _salary,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'الراتب الأساسي (${currencyLabelAr(_currency)})',
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _housing,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'بدل السكن',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _transport,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'بدل المواصلات',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _phoneAllowance,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'بدل الهاتف',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _deductions,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'خصومات ثابتة',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _leaveDays,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'الإجازة السنوية (يوم)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'المبالغ بالوحدة المحلية والبدلات والخصومات اختيارية — التعديل لا '
          'يغيّر الحضور ولا الرواتب السابقة للموظف.',
          style: hint,
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('hr-form-save'),
          onPressed: _submit,
          icon: const Icon(Icons.save, size: 18),
          label: const Text('حفظ الموظف'),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// نافذة تسجيل الحضور — منتقي التاريخ والوقت + أزرار لحظية
// ═══════════════════════════════════════════════════════════════════════

class _AttendanceSheet extends StatefulWidget {
  final AppState state;
  final String employeeId;
  final void Function(String message, bool ok) onDone;

  const _AttendanceSheet({
    required this.state,
    required this.employeeId,
    required this.onDone,
  });

  @override
  State<_AttendanceSheet> createState() => _AttendanceSheetState();
}

class _AttendanceSheetState extends State<_AttendanceSheet> {
  DateTime _day = DateTime.now();
  TimeOfDay _in = TimeOfDay.now();
  TimeOfDay? _out;

  int _minutesOf(TimeOfDay t) => t.hour * 60 + t.minute;

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null) setState(() => _day = picked);
  }

  Future<void> _pickIn() async {
    final picked = await showTimePicker(context: context, initialTime: _in);
    if (picked != null) setState(() => _in = picked);
  }

  Future<void> _pickOut() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _out ?? const TimeOfDay(hour: 16, minute: 0),
    );
    if (picked != null) setState(() => _out = picked);
  }

  ({int hours, int minutes, String status, int lateMinutes})? get _computed {
    if (_out == null) return null;
    final inM = _minutesOf(_in);
    final outM = _minutesOf(_out!);
    if (outM <= inM) return null;
    final worked = outM - inM;
    final late = inM > 480 ? inM - 480 : 0;
    return (
      hours: worked ~/ 60,
      minutes: worked % 60,
      status: late > 0 ? 'متأخر' : 'حاضر',
      lateMinutes: late,
    );
  }

  void _checkInNow() {
    final now = DateTime.now();
    final result = widget.state.runOp('hr-checkin-now', () {
      final rec = widget.state.hrService.checkInNow(
        session: widget.state.session,
        employeeId: widget.employeeId,
        minutes: now.hour * 60 + now.minute,
        day: now,
        at: now.toUtc(),
      );
      return 'سُجّل الحضور ${fmtTimeOfDay(rec.checkInMinutes)} — بانتظار '
          'الانصراف لحساب ساعات العمل';
    });
    widget.onDone(result.message, result.ok);
  }

  void _checkOutNow() {
    final now = DateTime.now();
    final result = widget.state.runOp('hr-checkout-now', () {
      final rec = widget.state.hrService.checkOutNow(
        session: widget.state.session,
        employeeId: widget.employeeId,
        minutes: now.hour * 60 + now.minute,
        at: now.toUtc(),
      );
      return 'سُجّل الانصراف ${fmtTimeOfDay(rec.checkOutMinutes ?? 0)} '
          '— ساعات العمل ${rec.workedMinutes ~/ 60}س ${rec.workedMinutes % 60}د';
    });
    widget.onDone(result.message, result.ok);
  }

  void _saveFull() {
    final result = widget.state.runOp('hr-attendance-save', () {
      final rec = widget.state.hrService.recordAttendance(
        session: widget.state.session,
        employeeId: widget.employeeId,
        day: _day,
        checkInMinutes: _minutesOf(_in),
        checkOutMinutes: _minutesOf(_out!),
        at: DateTime.now().toUtc(),
      );
      return 'سُجّل حضور ${_day.year}-${_day.month.toString().padLeft(2, '0')}-'
          '${_day.day.toString().padLeft(2, '0')} — ساعات العمل '
          '${rec.workedMinutes ~/ 60}س ${rec.workedMinutes % 60}د';
    });
    widget.onDone(result.message, result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final computed = _computed;
    final hasOngoing = widget.state.db.attendance
        .any((r) => r.employeeId == widget.employeeId && r.isOngoing);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('hr-att-day'),
                onTap: _pickDay,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'التاريخ',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.calendar_month, size: 18),
                  ),
                  child: Text(
                    '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const ValueKey('hr-att-in'),
                onTap: _pickIn,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'وقت الحضور',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.access_time, size: 18),
                  ),
                  child: Text(fmtTimeOfDay(_minutesOf(_in)),
                      style: const TextStyle(fontSize: 14)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                key: const ValueKey('hr-att-out'),
                onTap: _pickOut,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'وقت الانصراف',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.access_time, size: 18),
                  ),
                  child: Text(
                      _out == null ? 'اختر الوقت' : fmtTimeOfDay(_minutesOf(_out!)),
                      style: const TextStyle(fontSize: 14)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (computed != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context)
                  .colorScheme
                  .surfaceContainerHighest
                  .withOpacity(0.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                Text(
                    'ساعات العمل: ${computed.hours}س ${computed.minutes}د',
                    style: const TextStyle(fontSize: 13)),
                Text(
                    computed.lateMinutes > 0
                        ? 'تأخير: ${computed.lateMinutes} دقيقة عن بداية الدوام'
                        : 'بلا تأخير عن بداية الدوام (08:00)',
                    style: const TextStyle(fontSize: 13)),
                Text('الحالة: ${computed.status}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold)),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'اختر وقتي الحضور والانصراف لاحتساب ساعات العمل تلقائياً، '
              'أو استخدم الزرّين اللحظيين أدناه.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                key: const ValueKey('hr-att-now'),
                onPressed: _checkInNow,
                icon: const Icon(Icons.login, size: 18),
                label: const Text('حضور الآن'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('hr-att-out-now'),
                onPressed: hasOngoing ? _checkOutNow : null,
                icon: const Icon(Icons.logout, size: 18),
                label: const Text('انصراف الآن'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('hr-att-save'),
          onPressed: _out == null ? null : _saveFull,
          icon: const Icon(Icons.event_available, size: 18),
          label: const Text('حفظ الحضور الكامل'),
        ),
        const SizedBox(height: 4),
        Text(
          'لا يتكرر حضور نفس اليوم للموظف، ويمكن تسجيل الغياب من قائمة '
          '«المزيد» على بطاقة الموظف.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// نافذة اعتماد الإجازة — نوع الإجازة وحساب الأيام والرصيد تلقائياً
// ═══════════════════════════════════════════════════════════════════════

class _LeaveSheet extends StatefulWidget {
  final AppState state;
  final String employeeId;
  final void Function(String message, bool ok) onDone;

  const _LeaveSheet({
    required this.state,
    required this.employeeId,
    required this.onDone,
  });

  @override
  State<_LeaveSheet> createState() => _LeaveSheetState();
}

class _LeaveSheetState extends State<_LeaveSheet> {
  LeaveType _type = LeaveType.annual;
  DateTime _from = DateTime.now();
  DateTime _to = DateTime.now();
  final _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  int get _days => _to.difference(_from).inDays + 1;

  Future<void> _pick({required bool isFrom}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? _from : _to,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _from = picked;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = picked;
        if (_to.isBefore(_from)) _from = _to;
      }
    });
  }

  void _approve() {
    final result = widget.state.runOp('hr-leave-approve', () {
      final leave = widget.state.hrService.approveLeave(
        session: widget.state.session,
        employeeId: widget.employeeId,
        from: _from,
        to: _to,
        type: _type,
        note: _noteCtrl.text.trim(),
        at: DateTime.now().toUtc(),
      );
      return 'اعتُمدت إجازة ${leave.type.labelAr} ${leave.days} يوم '
          '${leave.type == LeaveType.annual ? "وخُصمت من الرصيد السنوي" : ""}';
    });
    widget.onDone(result.message, result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final remaining =
        widget.state.hrService.remainingAnnualLeave(widget.employeeId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final t in LeaveType.values)
              ChoiceChip(
                key: ValueKey('hr-leave-type-${t.name}'),
                selected: _type == t,
                label: Text(t.labelAr, style: const TextStyle(fontSize: 12)),
                onSelected: (_) => setState(() => _type = t),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => _pick(isFrom: true),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'من تاريخ',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.calendar_month, size: 18),
                  ),
                  child: Text(
                    '${_from.year}-${_from.month.toString().padLeft(2, '0')}-${_from.day.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: () => _pick(isFrom: false),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'إلى تاريخ',
                    border: OutlineInputBorder(),
                    suffixIcon: Icon(Icons.calendar_month, size: 18),
                  ),
                  child: Text(
                    '${_to.year}-${_to.month.toString().padLeft(2, '0')}-${_to.day.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withOpacity(0.4),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              Text('عدد الأيام: $_days يوم',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              if (_type == LeaveType.annual)
                Text('الرصيد السنوي المتبقي: $remaining يوم',
                    style: const TextStyle(fontSize: 13)),
              if (_type == LeaveType.unpaid)
                const Text('بدون راتب — تُخصم أيامها من مسير الرواتب',
                    style: TextStyle(fontSize: 13)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _noteCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'ملاحظة / السبب (اختياري)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('hr-leave-approve'),
          onPressed: _approve,
          icon: const Icon(Icons.check_circle, size: 18),
          label: const Text('اعتماد الإجازة'),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// نافذة صرف السلفة — الصندوق برصيده وخطة السداد والمتبقي
// ═══════════════════════════════════════════════════════════════════════

class _AdvanceSheet extends StatefulWidget {
  final AppState state;
  final String employeeId;
  final void Function(String message, bool ok) onDone;

  const _AdvanceSheet({
    required this.state,
    required this.employeeId,
    required this.onDone,
  });

  @override
  State<_AdvanceSheet> createState() => _AdvanceSheetState();
}

class _AdvanceSheetState extends State<_AdvanceSheet> {
  final _amountCtrl = TextEditingController();
  final _memoCtrl = TextEditingController();
  String? _registerId;
  String _plan = 'full'; // full | installments
  int _months = 3;

  /// نافذة التنفيذ (7.3.0+77): «صرف السلفة» معطل بصرياً وفعلياً 150
  /// مللي ثانية أثناء التنفيذ — SemanticsFlag.isEnabled=false نمط
  /// «تنفيذ البيع» حرفاً بحرف، بلا نقرة مزدوجة ولا سلفة مكررة.
  bool _busy = false;

  @override
  void dispose() {
    _amountCtrl.dispose();
    _memoCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_busy) return;
    setState(() => _busy = true);
    // نافذة 150 مللي ثانية يرسم فيها الزر معطلاً فعلاً ثم تُصرف السلفة
    // مرة واحدة — بلا أي تغيير على مسار التنفيذ نفسه.
    unawaited(Future<void>.delayed(const Duration(milliseconds: 150))
        .then((_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _submitNow();
    }));
  }

  void _submitNow() {
    if (_amountCtrl.text.trim().isEmpty) {
      widget.onDone('أدخل قيمة السلفة — المبلغ إلزامي', false);
      return;
    }
    final result = widget.state.runOp('hr-advance-give', () {
      final amount = MoneyInput.parseToMinor(_amountCtrl.text) ?? 0;
      if (amount <= 0) {
        throw ArgumentError('قيمة السلفة رقم موجب أكبر من صفر');
      }
      final adv = widget.state.hrService.giveAdvance(
        session: widget.state.session,
        employeeId: widget.employeeId,
        registerId: _registerId!,
        amountMinor: amount,
        memo: _memoCtrl.text.trim().isEmpty ? 'سلفة موظف' : _memoCtrl.text.trim(),
        at: DateTime.now().toUtc(),
        installments: _plan == 'full' ? 1 : _months,
      );
      return 'صُرفت السلفة ${adv.id} (${formatMinorGrouped(adv.amountMinor)}) '
          'من الصندوق ${adv.registerId} — خطة السداد: '
          '${adv.installments == 1 ? "خصم كامل في المسيور القادم" : "تقسيط على ${adv.installments} أشهر"}';
    });
    widget.onDone(result.message, result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final registers = widget.state.registers;
    if (_registerId == null && registers.isNotEmpty) {
      _registerId = registers.first.id;
    }
    final outstanding =
        widget.state.hrService.advanceOutstanding(widget.employeeId);
    final employee = widget.state.db.employees[widget.employeeId];
    final currency = employee?.currency ?? 'SYP';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'رصيد سلف الموظف الحالي: ${fmtMoney(outstanding, currency)}',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _registerId,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'الصندوق (يظهر رصيده)',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final r in registers)
              DropdownMenuItem(
                value: r.id,
                child: Text(
                  '${r.name} — ${formatMinorGrouped(r.balanceMinor)} ${currencyLabelAr(r.currencyCode)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
          onChanged: (v) => setState(() => _registerId = v),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('hr-adv-amount'),
          controller: _amountCtrl,
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'قيمة السلفة (${currencyLabelAr(currency)})',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _memoCtrl,
          decoration: const InputDecoration(
            labelText: 'السبب / البيان',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Text('خطة السداد:', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            ChoiceChip(
              selected: _plan == 'full',
              label: const Text('خصم كامل الشهر القادم',
                  style: TextStyle(fontSize: 12)),
              onSelected: (_) => setState(() => _plan = 'full'),
            ),
            ChoiceChip(
              selected: _plan == 'installments',
              label: Text('تقسيط على $_months أشهر',
                  style: const TextStyle(fontSize: 12)),
              onSelected: (_) => setState(() => _plan = 'installments'),
            ),
            if (_plan == 'installments')
              for (final m in const [2, 3, 6, 12])
                ChoiceChip(
                  key: ValueKey('hr-adv-months-$m'),
                  selected: _months == m,
                  label: Text('$m شهر', style: const TextStyle(fontSize: 12)),
                  onSelected: (_) => setState(() => _months = m),
                ),
          ],
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('hr-adv-submit'),
          onPressed: (_busy || _registerId == null) ? null : _submit,
          icon: const Icon(Icons.payments, size: 18),
          label: const Text('صرف السلفة'),
        ),
        const SizedBox(height: 4),
        Text(
          'السلفة تُسحب من الصندوق بقيد متوازن، وقسطها الشهري يُخصم تلقائياً '
          'من مسير الرواتب حسب الخطة.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// نافذة تشغيل مسير الرواتب — شهر بصيغة مرئية + معاينة + اعتماد ذرّي
// ═══════════════════════════════════════════════════════════════════════

class _PayrollSheet extends StatefulWidget {
  final AppState state;
  final void Function(String message, bool ok) onDone;

  const _PayrollSheet({required this.state, required this.onDone});

  @override
  State<_PayrollSheet> createState() => _PayrollSheetState();
}

class _PayrollSheetState extends State<_PayrollSheet> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String? _registerId;

  /// نافذة التنفيذ (7.3.0+77): تُرفع لحظة الضغط على «اعتماد وتشغيل المسير»
  /// وتظل 150 مللي ثانية قابلة للقياس فالزر معطل بصرياً وفعلياً
  /// (onPressed = null ⇒ SemanticsFlag.isEnabled=false) — لا نقرة مزدوجة
  /// ولا تكرار مسيور، نمط «تنفيذ البيع» في نقطة البيع حرفاً بحرف.
  bool _busy = false;

  String get _period =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  void _shiftMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta, 1);
    });
  }

  ({int net, int cash, int advance, int count}) get _totals {
    final rows = widget.state.hrService.payrollPreview(_month);
    var net = 0;
    var cash = 0;
    var advance = 0;
    for (final r in rows) {
      cash += r.netMinor;
      advance += r.advanceInstallmentMinor;
      net += r.baseMinor +
          r.allowancesMinor -
          r.fixedDeductionsMinor -
          r.unpaidLeaveDeductionMinor;
    }
    return (net: net, cash: cash, advance: advance, count: rows.length);
  }

  void _runBatch() {
    if (_busy) return;
    setState(() => _busy = true);
    // نافذة 150 مللي ثانية يرسم فيها الزر معطلاً فعلاً ثم يُنفّذ المسير
    // مرة واحدة — بلا أي تغيير على مسار التنفيذ نفسه.
    unawaited(Future<void>.delayed(const Duration(milliseconds: 150))
        .then((_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _runBatchNow();
    }));
  }

  void _runBatchNow() {
    final alreadyPaid =
        widget.state.hrService.alreadyPaidEmployees(_month);
    if (alreadyPaid.isNotEmpty) {
      widget.onDone(
          'مسير شهر $_period صادر مسبقاً — لا يمكن التكرار', false);
      return;
    }
    final totals = _totals;
    if (totals.count == 0) {
      widget.onDone('لا موظفين نشطين لتشغيل المسير — سجّل موظفاً أولاً',
          false);
      return;
    }
    final result = widget.state.runOp('hr-payroll-batch', () {
      final batch = widget.state.hrService.runPayrollBatch(
        session: widget.state.session,
        periodMonth: _month,
        registerId: _registerId!,
        at: DateTime.now().toUtc(),
      );
      return 'نُفّذ مسير شهر ${batch.period} لعدد ${batch.employeeCount} '
          'موظفين — الإجمالي ${formatMinorGrouped(batch.totalNetMinor)}، '
          'سلف مسددة ${formatMinorGrouped(batch.totalAdvanceMinor)}، '
          'نقدي مصروف ${formatMinorGrouped(batch.totalCashMinor)}';
    });
    widget.onDone(result.message, result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final registers = widget.state.registers;
    if (_registerId == null && registers.isNotEmpty) {
      _registerId = registers.first.id;
    }
    final rows = widget.state.hrService.payrollPreview(_month);
    final alreadyPaid =
        widget.state.hrService.alreadyPaidEmployees(_month);
    final totals = _totals;
    final register =
        registers.where((r) => r.id == _registerId).firstOrNull;
    final insufficient =
        register != null && register.balanceMinor < totals.cash;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('hr-month-prev'),
              onPressed: () => _shiftMonth(-1),
              icon: const Icon(Icons.chevron_right),
            ),
            Expanded(
              child: Center(
                child: Text('شهر المسيور: $_period',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
            IconButton(
              key: const ValueKey('hr-month-next'),
              onPressed: () => _shiftMonth(1),
              icon: const Icon(Icons.chevron_left),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _registerId,
          isExpanded: true,
          isDense: true,
          decoration: const InputDecoration(
            labelText: 'صندوق الصرف (يظهر رصيده)',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final r in registers)
              DropdownMenuItem(
                value: r.id,
                child: Text(
                  '${r.name} — ${formatMinorGrouped(r.balanceMinor)} ${currencyLabelAr(r.currencyCode)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
          ],
          onChanged: (v) => setState(() => _registerId = v),
        ),
        const SizedBox(height: 8),
        if (alreadyPaid.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'تنبيه: مسير شهر $_period صادر مسبقاً لعدد '
              '${alreadyPaid.length} موظفين — لا يمكن التكرار، اختر شهراً آخر.',
              style: TextStyle(fontSize: 12, color: Colors.orange.shade900),
            ),
          ),
        if (insufficient)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'رصيد الصندوق لا يكفي: المتاح '
              '${formatMinorGrouped(register.balanceMinor)} والمطلوب '
              '${formatMinorGrouped(totals.cash)} — زد الرصيد أو اختر صندوقاً آخر.',
              style: TextStyle(fontSize: 12, color: Colors.red.shade900),
            ),
          ),
        const SizedBox(height: 8),
        Text('المعاينة قبل التنفيذ:',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        if (rows.isEmpty)
          const Text('لا موظفين نشطين — سجّل موظفاً أولاً',
              style: TextStyle(fontSize: 13))
        else
          ...rows.map((r) => Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest
                      .withOpacity(0.4),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${r.employee.name} (${r.employee.id})',
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      children: [
                        Text(
                            'الأساسي: ${formatMinorGrouped(r.baseMinor)}',
                            style: const TextStyle(fontSize: 12)),
                        if (r.allowancesMinor > 0)
                          Text('بدلات: ${formatMinorGrouped(r.allowancesMinor)}',
                              style: const TextStyle(fontSize: 12)),
                        if (r.fixedDeductionsMinor > 0)
                          Text(
                              'خصم ثابت: ${formatMinorGrouped(r.fixedDeductionsMinor)}',
                              style: const TextStyle(fontSize: 12)),
                        if (r.unpaidLeaveDays > 0)
                          Text(
                              'إجازة بلا راتب: ${r.unpaidLeaveDays} يوم (${formatMinorGrouped(r.unpaidLeaveDeductionMinor)})',
                              style: const TextStyle(fontSize: 12)),
                        if (r.advanceInstallmentMinor > 0)
                          Text(
                              'قسط السلفة: ${formatMinorGrouped(r.advanceInstallmentMinor)}',
                              style: const TextStyle(fontSize: 12)),
                      ],
                    ),
                    Text(
                        'الصافي: ${formatMinorGrouped(r.netMinor)}',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary)),
                  ],
                ),
              )),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withOpacity(0.4),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              Text('عدد الموظفين: ${totals.count}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              Text('الإجمالي: ${formatMinorGrouped(totals.net)}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              if (totals.advance > 0)
                Text('سلف مسددة: ${formatMinorGrouped(totals.advance)}',
                    style: const TextStyle(fontSize: 13)),
              Text('النقدي المطلوب: ${formatMinorGrouped(totals.cash)}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('hr-payroll-run'),
          onPressed:
              (_busy ||
                      rows.isEmpty ||
                      alreadyPaid.isNotEmpty ||
                      _registerId == null)
                  ? null
                  : _runBatch,
          icon: const Icon(Icons.play_circle, size: 18),
          label: const Text('اعتماد وتشغيل المسير'),
        ),
        const SizedBox(height: 4),
        Text(
          'كل الموظفين النشطين يُصرف رواتبهم بمعاملة واحدة: قيد متوازن لكل '
          'موظف، خصم أقساط السلف، ولا تكرار لنفس الشهر، ويُرفض الشهر '
          'المقفل محاسبياً.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// سجل المسيرات السابقة — قائمة وتفاصيل وقسائم
// ═══════════════════════════════════════════════════════════════════════

class _PayrollHistorySheet extends StatelessWidget {
  final AppState state;
  final void Function(PayrollResult r) onOpenPayslip;
  final void Function(PayrollBatchState b) onOpenBatch;

  const _PayrollHistorySheet({
    required this.state,
    required this.onOpenPayslip,
    required this.onOpenBatch,
  });

  @override
  Widget build(BuildContext context) {
    final batches = state.payrollBatches;
    if (batches.isEmpty) {
      return const Column(
        children: [
          Icon(Icons.history, size: 36),
          SizedBox(height: 8),
          Text('لا مسيرات سابقة — شغّل مسير الرواتب أول مرة',
              style: TextStyle(fontSize: 13)),
        ],
      );
    }
    return Column(
      children: [
        for (final b in batches)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              key: ValueKey('hr-batch-${b.id}'),
              onTap: () => onOpenBatch(b),
              title: Text(
                'مسير شهر ${b.period} — ${b.employeeCount} موظفين',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'الإجمالي ${formatMinorGrouped(b.totalNetMinor)} • '
                'سلف ${formatMinorGrouped(b.totalAdvanceMinor)} • '
                'نقدي ${formatMinorGrouped(b.totalCashMinor)} • '
                'الصندوق ${b.registerId} • ${b.statusAr}',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_left, size: 20),
            ),
          ),
      ],
    );
  }
}

class _PayrollBatchDetailSheet extends StatelessWidget {
  final AppState state;
  final PayrollBatchState batch;
  final void Function(PayrollResult r) onOpenPayslip;

  const _PayrollBatchDetailSheet({
    required this.state,
    required this.batch,
    required this.onOpenPayslip,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withOpacity(0.4),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              Text('الشهر: ${batch.period}',
                  style: const TextStyle(fontSize: 13)),
              Text('الموظفون: ${batch.employeeCount}',
                  style: const TextStyle(fontSize: 13)),
              Text('الإجمالي: ${formatMinorGrouped(batch.totalNetMinor)}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              Text('النقدي: ${formatMinorGrouped(batch.totalCashMinor)}',
                  style: const TextStyle(fontSize: 13)),
              Text('الحالة: ${batch.statusAr}',
                  style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        for (final r in batch.lines)
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            child: ListTile(
              key: ValueKey('hr-slip-${r.id}'),
              onTap: () => onOpenPayslip(r),
              title: Text(
                '${state.db.employees[r.employeeId]?.name ?? r.employeeId} — ${r.period}',
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.bold),
              ),
              // تفاصيل الموظف في المسير (7.1.0): الصافي + قسط السلفة
              // المستقطع + الحضور/الغياب + رابط قسيمة الراتب بالنقر.
              subtitle: Builder(builder: (ctx) {
                final period = r.period;
                final month = period.length == 7
                    ? DateTime(int.parse(period.substring(0, 4)),
                        int.parse(period.substring(5, 7)), 1)
                    : DateTime.now();
                final summary = state.hrService.monthlyAttendanceSummary(
                    r.employeeId, month);
                return Text(
                  'الصافي ${formatMinorGrouped(r.netMinor)} • نقدي مصروف '
                  '${formatMinorGrouped(r.cashPaidMinor)} • قسط السلفة '
                  'المستقطع ${formatMinorGrouped(r.advanceDeductionMinor)} • '
                  'حضور ${summary.presentDays} يوم / غياب '
                  '${summary.absentDays} يوم',
                  style: const TextStyle(fontSize: 12),
                );
              }),
              trailing: const Icon(Icons.receipt_long, size: 20),
            ),
          ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// قسيمة الراتب — تفاصيل كاملة ومشاركة نصية
// ═══════════════════════════════════════════════════════════════════════

class _PayslipSheet extends StatelessWidget {
  final AppState state;
  final PayrollResult result;
  final EmployeeState? employee;

  const _PayslipSheet({
    required this.state,
    required this.result,
    required this.employee,
  });

  String get _slipText {
    final currency = employee?.currency ?? 'SYP';
    final cur = currencyLabelAr(currency);
    final buffer = StringBuffer();
    buffer.writeln('قسيمة راتب — شهر ${result.period}');
    buffer.writeln('الموظف: ${employee?.name ?? result.employeeId} '
        '(${result.employeeId})');
    buffer.writeln('الراتب الأساسي: ${formatMinorGrouped(result.grossMinor)} $cur');
    if (result.allowancesMinor > 0) {
      buffer.writeln('البدلات: ${formatMinorGrouped(result.allowancesMinor)} $cur');
    }
    if (result.fixedDeductionsMinor > 0) {
      buffer.writeln('الخصومات الثابتة: ${formatMinorGrouped(result.fixedDeductionsMinor)} $cur');
    }
    if (result.unpaidLeaveDeductionMinor > 0) {
      buffer.writeln('خصم إجازة بدون راتب: ${formatMinorGrouped(result.unpaidLeaveDeductionMinor)} $cur');
    }
    if (result.advanceDeductionMinor > 0) {
      buffer.writeln('قسط السلفة المخصوم: ${formatMinorGrouped(result.advanceDeductionMinor)} $cur');
    }
    buffer.writeln('صافي الراتب المصروف: ${formatMinorGrouped(result.cashPaidMinor)} $cur');
    if (result.registerId != null) {
      final reg = state.db.cashRegisters[result.registerId];
      buffer.writeln('صندوق الصرف: ${reg?.name ?? result.registerId}');
    }
    final paid = result.paidAt;
    buffer.writeln('تاريخ الدفع: ${paid.year}-${paid.month.toString().padLeft(2, '0')}-${paid.day.toString().padLeft(2, '0')}');
    buffer.writeln('تُنشأ قسيمة الراتب تلقائياً من مسير الرواتب الموثّق.');
    return buffer.toString();
  }

  void _share(BuildContext context) {
    Clipboard.setData(ClipboardData(text: _slipText));
    showSnack(context, 'نُسخت قسيمة الراتب — الصقها في أي تطبيق لمشاركتها '
        'أو طباعتها', ok: true);
  }

  @override
  Widget build(BuildContext context) {
    final currency = employee?.currency ?? 'SYP';
    final cur = currencyLabelAr(currency);
    final paid = result.paidAt;
    final register =
        result.registerId == null ? null : state.db.cashRegisters[result.registerId];
    Widget row(String label, String value, {bool bold = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
            Text(value,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withOpacity(0.4),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${employee?.name ?? result.employeeId} (${result.employeeId})',
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 2),
              Text('شهر ${result.period}',
                  style: const TextStyle(fontSize: 13)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        row('الراتب الأساسي',
            '${formatMinorGrouped(result.grossMinor)} $cur'),
        if (result.allowancesMinor > 0)
          row('البدلات', '${formatMinorGrouped(result.allowancesMinor)} $cur'),
        if (result.fixedDeductionsMinor > 0)
          row('الخصومات الثابتة',
              '- ${formatMinorGrouped(result.fixedDeductionsMinor)} $cur'),
        if (result.unpaidLeaveDeductionMinor > 0)
          row('خصم إجازة بدون راتب',
              '- ${formatMinorGrouped(result.unpaidLeaveDeductionMinor)} $cur'),
        if (result.advanceDeductionMinor > 0)
          row('قسط السلفة المخصوم',
              '- ${formatMinorGrouped(result.advanceDeductionMinor)} $cur'),
        const Divider(height: 12),
        row('صافي الراتب المصروف',
            '${formatMinorGrouped(result.cashPaidMinor)} $cur',
            bold: true),
        row('صندوق الصرف',
            register == null ? '— (سُوّيت من السلفة)' : '${register.name} (${register.id})'),
        row('تاريخ الدفع',
            '${paid.year}-${paid.month.toString().padLeft(2, '0')}-${paid.day.toString().padLeft(2, '0')}'),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('hr-payslip-share'),
          onPressed: () => _share(context),
          icon: const Icon(Icons.share, size: 18),
          label: const Text('مشاركة / طباعة'),
        ),
        const SizedBox(height: 4),
        Text(
          'المشاركة تنسخ نص القسيمة كاملاً لتلصقه في أي تطبيق مراسلة أو '
          'طباعة — لا حزمة PDF خارجية مطلوبة.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// نافذة تسجيل الغياب بيوم وسبب
// ═══════════════════════════════════════════════════════════════════════

class _AbsenceSheet extends StatefulWidget {
  final AppState state;
  final EmployeeState employee;
  final void Function(String message, bool ok) onDone;

  const _AbsenceSheet({
    required this.state,
    required this.employee,
    required this.onDone,
  });

  @override
  State<_AbsenceSheet> createState() => _AbsenceSheetState();
}

class _AbsenceSheetState extends State<_AbsenceSheet> {
  DateTime _day = DateTime.now();
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_reasonCtrl.text.trim().isEmpty) {
      widget.onDone('سبب الغياب إلزامي — اكتب السبب', false);
      return;
    }
    final result = widget.state.runOp('hr-absence-record', () {
      final a = widget.state.hrService.recordAbsence(
        session: widget.state.session,
        employeeId: widget.employee.id,
        day: _day,
        reason: _reasonCtrl.text.trim(),
        at: DateTime.now().toUtc(),
      );
      return 'سُجّل غياب يوم ${a.day.year}-${a.day.month.toString().padLeft(2, '0')}-'
          '${a.day.day.toString().padLeft(2, '0')} للموظف ${widget.employee.name}';
    });
    widget.onDone(result.message, result.ok);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _day,
              firstDate: DateTime(2020),
              lastDate: DateTime.now().add(const Duration(days: 30)),
            );
            if (picked != null) setState(() => _day = picked);
          },
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'يوم الغياب',
              border: OutlineInputBorder(),
              suffixIcon: Icon(Icons.calendar_month, size: 18),
            ),
            child: Text(
              '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'سبب الغياب (إلزامي)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.event_busy, size: 18),
          label: const Text('حفظ الغياب'),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// نافذة تعطيل / إنهاء الخدمة — سبب وتاريخ ومعاينة تسوية مبسطة
// ═══════════════════════════════════════════════════════════════════════

class _DeactivateSheet extends StatefulWidget {
  final AppState state;
  final EmployeeState employee;
  final void Function(String message, bool ok) onDone;

  const _DeactivateSheet({
    required this.state,
    required this.employee,
    required this.onDone,
  });

  @override
  State<_DeactivateSheet> createState() => _DeactivateSheetState();
}

class _DeactivateSheetState extends State<_DeactivateSheet> {
  final _reasonCtrl = TextEditingController();
  DateTime _effective = DateTime.now();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (_reasonCtrl.text.trim().isEmpty) {
      widget.onDone('سبب التعطيل إلزامي — اكتب سبباً واضحاً', false);
      return;
    }
    final result = widget.state.runOp('hr-deactivate', () {
      final emp = widget.state.hrService.softDeleteEmployee(
        session: widget.state.session,
        employeeId: widget.employee.id,
        reason: _reasonCtrl.text.trim(),
        at: DateTime.now().toUtc(),
      );
      return 'عُطّل الموظف «${emp.name}» — يبقى بسجلاته وتقاريره كاملة '
          'ولا يدخل في المسيورات الجديدة';
    });
    widget.onDone(result.message, result.ok);
  }

  @override
  Widget build(BuildContext context) {
    final advanceDebt = widget.state.hrService
        .advanceOutstanding(widget.employee.id);
    final leaveRemaining = widget.state.hrService
        .remainingAnnualLeave(widget.employee.id);
    final currency = widget.employee.currency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _reasonCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'سبب التعطيل / إنهاء الخدمة (إلزامي)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _effective,
              firstDate: DateTime(2020),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) setState(() => _effective = picked);
          },
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'تاريخ السريان',
              border: OutlineInputBorder(),
              suffixIcon: Icon(Icons.calendar_month, size: 18),
            ),
            child: Text(
              '${_effective.year}-${_effective.month.toString().padLeft(2, '0')}-'
              '${_effective.day.toString().padLeft(2, '0')}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withOpacity(0.4),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('معاينة التسوية النهائية المبسطة:',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text('• رصيد الإجازة السنوية المتبقي: $leaveRemaining يوم',
                  style: const TextStyle(fontSize: 12)),
              Text(
                advanceDebt > 0
                    ? '• سلفة متبقية على الموظف: ${fmtMoney(advanceDebt, currency)} — يجب تسويتها أولاً'
                    : '• لا سلفة متبقية على الموظف',
                style: TextStyle(
                    fontSize: 12,
                    color: advanceDebt > 0
                        ? Colors.red.shade700
                        : Colors.green.shade700,
                    fontWeight: FontWeight.bold),
              ),
              const Text(
                '• المسيورات والحضور السابقة تبقى محفوظة كاملة في السجل',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          key: const ValueKey('hr-deactivate-submit'),
          onPressed: advanceDebt != 0 ? null : _submit,
          icon: const Icon(Icons.person_off, size: 18),
          style: FilledButton.styleFrom(
            backgroundColor:
                advanceDebt != 0 ? Colors.blueGrey : Colors.red.shade700,
          ),
          label: const Text('تعطيل الموظف'),
        ),
        const SizedBox(height: 4),
        Text(
          'الموظف المعطل يظهر في فلتر «معطل» ولا يدخل في المسيورات الجديدة، '
          'ويمكن تسوية سلفته من شاشة الصناديق قبل التعطيل.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// ملف الموظف — تبويبات: نظرة عامة | الحضور | الإجازات | السلف | الرواتب
// ═══════════════════════════════════════════════════════════════════════

class _ProfileSheet extends StatelessWidget {
  final AppState state;
  final String employeeId;
  final void Function(String message, bool ok) onAction;
  final VoidCallback onOpenForm;
  final VoidCallback onOpenAttendance;
  final VoidCallback onOpenLeave;
  final VoidCallback onOpenAdvance;
  final void Function(PayrollResult r) onOpenPayslip;

  const _ProfileSheet({
    required this.state,
    required this.employeeId,
    required this.onAction,
    required this.onOpenForm,
    required this.onOpenAttendance,
    required this.onOpenLeave,
    required this.onOpenAdvance,
    required this.onOpenPayslip,
  });

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13)),
        ),
      );

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label,
                style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: Text(value,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final employee = state.db.employees[employeeId];
    if (employee == null) {
      return const Center(
          child: Text('الموظف غير موجود — حدّث القائمة وأعد المحاولة'));
    }
    final hr = state.hrService;
    final contractAr = switch (employee.contractType) {
      'partTime' => 'دوام جزئي',
      'temporary' => 'مؤقت',
      _ => 'دوام كامل',
    };
    return DefaultTabController(
      length: 6,
      child: SizedBox(
        height: 420,
        child: Column(
          children: [
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: const [
                Tab(text: 'نظرة عامة'),
                Tab(text: 'الحضور'),
                Tab(text: 'الإجازات'),
                Tab(text: 'السلف'),
                Tab(text: 'الرواتب'),
                // بطاقة التتبع الموحدة (7.1.0): سجل الإجراءات كاملاً
                // (تعيين، تعديل راتب، حضور، إجازة، سلفة، مسير، تعطيل).
                Tab(text: 'السجل'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  // ── بطاقة سجل الإجراءات (التايملاين الموحد 7.1.0) ──
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(8),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: DocumentTimeline(
                          key: ValueKey('hr-timeline-${employee.id}'),
                          events: state.tracking.employeeEvents(employee.id),
                          title: 'سجل الإجراءات — ${employee.name}',
                        ),
                      ),
                    ),
                  ),
                  // ── نظرة عامة ──
                  ListView(
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _row('الاسم', employee.name),
                              _row('الرقم الوظيفي', employee.id),
                              _row('الوظيفة', employee.position),
                              _row('القسم', employee.department.isEmpty
                                  ? '—'
                                  : employee.department),
                              _row('الهاتف', employee.phone.isEmpty
                                  ? '—'
                                  : employee.phone),
                              _row('الهوية / الإقامة',
                                  employee.idNumber.isEmpty
                                      ? '—'
                                      : employee.idNumber),
                              _row('نوع العقد', contractAr),
                              _row('تاريخ التعيين',
                                  employee.hireDate == null
                                      ? '—'
                                      : '${employee.hireDate!.year}-${employee.hireDate!.month.toString().padLeft(2, '0')}-${employee.hireDate!.day.toString().padLeft(2, '0')}'),
                              _row('الراتب الأساسي',
                                  fmtMoney(employee.baseSalaryMinor, employee.currency)),
                              _row('البدلات',
                                  fmtMoney(employee.allowancesTotalMinor, employee.currency)),
                              _row('الخصومات الثابتة',
                                  fmtMoney(employee.fixedDeductionsMinor, employee.currency)),
                              _row('حالة الموظف',
                                  employee.isDeleted ? 'معطل' : 'نشط'),
                            ],
                          ),
                        ),
                      ),
                      if (!employee.isDeleted)
                        FilledButton.icon(
                          onPressed: onOpenForm,
                          icon: const Icon(Icons.edit, size: 18),
                          label: const Text('تعديل بيانات الموظف'),
                        ),
                    ],
                  ),
                  // ── الحضور ──
                  ListView(
                    children: [
                      Builder(builder: (ctx) {
                        final now = DateTime.now();
                        final summary = hr.monthlyAttendanceSummary(
                            employeeId,
                            DateTime(now.year, now.month, 1));
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: Theme.of(ctx)
                                .colorScheme
                                .surfaceContainerHighest
                                .withOpacity(0.4),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Wrap(
                            spacing: 14,
                            runSpacing: 4,
                            children: [
                              Text('هذا الشهر:',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold)),
                              Text('حضور ${summary.presentDays} يوم',
                                  style: const TextStyle(fontSize: 12)),
                              Text('تأخير ${summary.lateDays} يوم',
                                  style: const TextStyle(fontSize: 12)),
                              Text('غياب ${summary.absentDays} يوم',
                                  style: const TextStyle(fontSize: 12)),
                              Text(
                                  'مجموع الساعات ${summary.totalMinutes ~/ 60}س ${summary.totalMinutes % 60}د',
                                  style: const TextStyle(fontSize: 12)),
                            ],
                          ),
                        );
                      }),
                      if (!employee.isDeleted)
                        OutlinedButton.icon(
                          onPressed: onOpenAttendance,
                          icon: const Icon(Icons.access_time, size: 18),
                          label: const Text('تسجيل حضور جديد'),
                        ),
                      const SizedBox(height: 8),
                      ...hr.attendanceOf(employeeId).map((r) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              title: Text(
                                '${r.day.year}-${r.day.month.toString().padLeft(2, '0')}-${r.day.day.toString().padLeft(2, '0')}',
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(
                                r.isOngoing
                                    ? 'حضور ${fmtTimeOfDay(r.checkInMinutes)} — بانتظار الانصراف'
                                    : 'داخل ${fmtTimeOfDay(r.checkInMinutes)} • خارج ${fmtTimeOfDay(r.checkOutMinutes!)} • ${r.workedMinutes ~/ 60}س ${r.workedMinutes % 60}د${r.isLate() ? ' • متأخر' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          )),
                      if (hr.attendanceOf(employeeId).isEmpty)
                        _empty('لا سجلات حضور بعد — سجّل الحضور بضغطة '
                            '«حضور الآن»'),
                    ],
                  ),
                  // ── الإجازات ──
                  ListView(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withOpacity(0.4),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'رصيد الإجازة السنوية المتبقي: '
                          '${hr.remainingAnnualLeave(employeeId)} يوم',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (!employee.isDeleted)
                        OutlinedButton.icon(
                          onPressed: onOpenLeave,
                          icon: const Icon(Icons.event_available, size: 18),
                          label: const Text('اعتماد إجازة جديدة'),
                        ),
                      const SizedBox(height: 8),
                      ...hr.leavesOf(employeeId).map((l) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              title: Text(
                                '${l.type.labelAr} — ${l.days} يوم (${l.statusAr})',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: l.cancelled
                                        ? Colors.blueGrey
                                        : null),
                              ),
                              subtitle: Text(
                                'من ${l.from.year}-${l.from.month.toString().padLeft(2, '0')}-${l.from.day.toString().padLeft(2, '0')}'
                                '${l.toDate == null ? '' : ' إلى ${l.toDate!.year}-${l.toDate!.month.toString().padLeft(2, '0')}-${l.toDate!.day.toString().padLeft(2, '0')}'}'
                                '${l.note.isEmpty ? '' : ' • ${l.note}'}'
                                '${l.unpaid ? ' • تُخصم من المسير' : ''}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          )),
                      if (hr.leavesOf(employeeId).isEmpty)
                        _empty('لا إجازات بعد — اعتمد أول إجازة من الزر أعلاه'),
                    ],
                  ),
                  // ── السلف ──
                  ListView(
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withOpacity(0.4),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'إجمالي رصيد السلف المتبقي: '
                          '${fmtMoney(hr.advanceOutstanding(employeeId), employee.currency)}',
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (!employee.isDeleted)
                        OutlinedButton.icon(
                          onPressed: onOpenAdvance,
                          icon: const Icon(Icons.payments, size: 18),
                          label: const Text('صرف سلفة جديدة'),
                        ),
                      const SizedBox(height: 8),
                      ...hr.advancesOf(employeeId).map((a) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              title: Text(
                                '${a.id} — ${formatMinorGrouped(a.amountMinor)} '
                                '(المتبقي ${formatMinorGrouped(a.remainingMinor)})',
                                style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(
                                '${a.installments == 1 ? "خصم كامل في المسيور القادم" : "تقسيط على ${a.installments} أشهر (القسط ${formatMinorGrouped(a.monthlyInstallmentMinor)})"}'
                                '${a.memo.isEmpty ? '' : ' • ${a.memo}'}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          )),
                      if (hr.advancesOf(employeeId).isEmpty)
                        _empty('لا سلف على الموظف'),
                    ],
                  ),
                  // ── الرواتب ──
                  ListView(
                    children: [
                      ...state.db.payrollRuns.values
                          .where((r) => r.employeeId == employeeId)
                          .toList()
                          .map((r) => Card(
                                margin: const EdgeInsets.only(bottom: 6),
                                child: ListTile(
                                  dense: true,
                                  onTap: () => onOpenPayslip(r),
                                  title: Text(
                                    'مسيور ${r.period} — صافي '
                                    '${formatMinorGrouped(r.cashPaidMinor)}',
                                    style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  subtitle: Text(
                                    'سلفة مخصومة '
                                    '${formatMinorGrouped(r.advanceDeductionMinor)} • '
                                    'نقدي ${formatMinorGrouped(r.cashPaidMinor)}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  trailing: const Icon(Icons.receipt_long,
                                      size: 18),
                                ),
                              )),
                      if (state.db.payrollRuns.values
                          .where((r) => r.employeeId == employeeId)
                          .isEmpty)
                        _empty('لا مسيورات بعد — شغّل مسير الرواتب'),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════
// تقارير الموارد البشرية — ملخص شهر + كشف حضور + أرصدة سلف وإجازات
// ═══════════════════════════════════════════════════════════════════════

class _ReportsSheet extends StatefulWidget {
  final AppState state;

  const _ReportsSheet({required this.state});

  @override
  State<_ReportsSheet> createState() => _ReportsSheetState();
}

class _ReportsSheetState extends State<_ReportsSheet> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String? _reportEmployeeId;

  String get _period =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  String get _reportText {
    final hr = widget.state.hrService;
    final buffer = StringBuffer();
    buffer.writeln('تقرير الموارد البشرية — شهر $_period');
    final runs = widget.state.db.payrollRuns.values
        .where((r) => r.period == _period)
        .toList();
    var net = 0;
    var advance = 0;
    var cash = 0;
    buffer.writeln('— ملخص مسير الرواتب: ${runs.length} مسيوب');
    for (final r in runs) {
      net += r.netMinor;
      advance += r.advanceDeductionMinor;
      cash += r.cashPaidMinor;
    }
    buffer.writeln('الإجمالي ${formatMinorGrouped(net)}، سلف مسددة '
        '${formatMinorGrouped(advance)}، نقدي مصروف ${formatMinorGrouped(cash)}');
    buffer.writeln('— أرصدة السلف المتبقية:');
    for (final e in hr.activeEmployees()) {
      final debt = hr.advanceOutstanding(e.id);
      if (debt > 0) {
        buffer.writeln('${e.name} (${e.id}): ${formatMinorGrouped(debt)}');
      }
    }
    buffer.writeln('— أرصدة الإجازات السنوية:');
    for (final e in hr.activeEmployees()) {
      buffer.writeln('${e.name} (${e.id}): '
          '${hr.remainingAnnualLeave(e.id)} يوم');
    }
    final empId = _reportEmployeeId;
    if (empId != null) {
      final summary = hr.monthlyAttendanceSummary(empId, _month);
      buffer.writeln('— كشف حضور ${hr.db.employees[empId]?.name ?? empId}: '
          'حضور ${summary.presentDays}، تأخير ${summary.lateDays}، '
          'غياب ${summary.absentDays}، ساعات ${summary.totalMinutes ~/ 60}:${summary.totalMinutes % 60}');
    }
    return buffer.toString();
  }

  void _share() {
    Clipboard.setData(ClipboardData(text: _reportText));
    showSnack(context, 'نُسخ التقرير — الصقه في أي تطبيق لمشاركته', ok: true);
  }

  @override
  Widget build(BuildContext context) {
    final hr = widget.state.hrService;
    final employees = hr.activeEmployees();
    final runs = widget.state.db.payrollRuns.values
        .where((r) => r.period == _period)
        .toList();
    var net = 0;
    var advance = 0;
    var cash = 0;
    for (final r in runs) {
      net += r.netMinor;
      advance += r.advanceDeductionMinor;
      cash += r.cashPaidMinor;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () =>
                  setState(() => _month = DateTime(_month.year, _month.month - 1, 1)),
              icon: const Icon(Icons.chevron_right),
            ),
            Expanded(
              child: Center(
                child: Text('شهر $_period',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ),
            IconButton(
              onPressed: () =>
                  setState(() => _month = DateTime(_month.year, _month.month + 1, 1)),
              icon: const Icon(Icons.chevron_left),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('ملخص مسير الرواتب لهذا الشهر:',
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  runs.isEmpty
                      ? 'لا مسيورات صادرة لهذا الشهر'
                      : '${runs.length} مسيوب — الإجمالي ${formatMinorGrouped(net)} • '
                          'سلف مسددة ${formatMinorGrouped(advance)} • '
                          'نقدي مصروف ${formatMinorGrouped(cash)}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('كشف حضور شهري لموظف محدد:',
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: _reportEmployeeId,
                  isExpanded: true,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'اختر الموظف',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem(
                        value: null, child: Text('— بدون —')),
                    for (final e in employees)
                      DropdownMenuItem(
                          value: e.id,
                          child: Text('${e.name} (${e.id})',
                              style: const TextStyle(fontSize: 12))),
                  ],
                  onChanged: (v) => setState(() => _reportEmployeeId = v),
                ),
                if (_reportEmployeeId != null) ...[
                  const SizedBox(height: 6),
                  Builder(builder: (ctx) {
                    final summary = hr.monthlyAttendanceSummary(
                        _reportEmployeeId!, _month);
                    return Text(
                      'حضور ${summary.presentDays} يوم • تأخير ${summary.lateDays} • '
                      'غياب ${summary.absentDays} • مجموع الساعات '
                      '${summary.totalMinutes ~/ 60}س ${summary.totalMinutes % 60}د',
                      style: const TextStyle(fontSize: 12),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('أرصدة السلف المتبقية لكل الموظفين:',
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                if (hr
                    .activeEmployees()
                    .every((e) => hr.advanceOutstanding(e.id) == 0))
                  const Text('لا سلف متبقية على أي موظف',
                      style: TextStyle(fontSize: 12))
                else
                  ...hr.activeEmployees()
                      .where((e) => hr.advanceOutstanding(e.id) > 0)
                      .map((e) => Text(
                          '${e.name}: ${fmtMoney(hr.advanceOutstanding(e.id), e.currency)}',
                          style: const TextStyle(fontSize: 12))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('أرصدة الإجازات السنوية:',
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                ...hr.activeEmployees().map((e) => Text(
                    '${e.name}: ${hr.remainingAnnualLeave(e.id)} يوم متبقي',
                    style: const TextStyle(fontSize: 12))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _share,
          icon: const Icon(Icons.share, size: 18),
          label: const Text('مشاركة التقرير (نسخ نصي)'),
        ),
      ],
    );
  }
}
