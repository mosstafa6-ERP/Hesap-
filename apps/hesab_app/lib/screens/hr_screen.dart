/// شاشة الموارد البشرية — مفعّلة كاملة 6.2.1+60: تسجيل الموظفين، الحضور،
/// الإجازات، السلف، مسير الرواتب، وتعطيل الموظف — كلها فوق خدمة
/// [HrService] الفعلية (إدارة بصلاحية manageHr والرفض من طبقة الخدمة).
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

/// شاشة الموارد البشرية الكاملة.
class HrScreen extends StatefulWidget {
  /// حالة التطبيق المحقونة.
  final AppState state;

  const HrScreen({super.key, required this.state});

  @override
  State<HrScreen> createState() => _HrScreenState();
}

class _HrScreenState extends State<HrScreen> {
  String _feedback = '';

  void _showFeedback(String message, {bool ok = true}) {
    setState(() => _feedback = message);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(message), backgroundColor: Colors.red.shade700),
      );
    }
  }

  ({bool ok, String message}) _run(String opName, String Function() body) =>
      widget.state.runOp(opName, body);

  // ─────────────────────────────── تسجيل موظف ───────────────────────────────

  void _openAddDialog() {
    final nameCtrl = TextEditingController();
    final positionCtrl = TextEditingController();
    final salaryCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تسجيل موظف جديد'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'اسم الموظف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: positionCtrl,
                decoration: const InputDecoration(
                  labelText: 'المسمى الوظيفي',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: salaryCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'الراتب الأساسي (ل.س)',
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
                final result = _run('hr-add', () {
                  final salary = MoneyInput.parseToMinor(salaryCtrl.text) ?? 0;
                  final emp = widget.state.hrService.createEmployee(
                    session: widget.state.session,
                    name: nameCtrl.text.trim(),
                    position: positionCtrl.text.trim(),
                    baseSalaryMinor: salary,
                    currency: 'SYP',
                    at: DateTime.now().toUtc(),
                  );
                  return 'سُجّل الموظف «${emp.name}» (${emp.id})';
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

  // ─────────────────────────────── تسجيل حضور ───────────────────────────────

  /// تسجيل حضور موظف لليوم: ساعة الدخول والخروج بدقائق 0–1439.
  void _openAttendanceDialog(String employeeId) {
    final inCtrl = TextEditingController();
    final outCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تسجيل حضور'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('الموظف: $employeeId',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              TextField(
                controller: inCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'دقيقة الدخول (0–1439) — مثال 480 للثامنة',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: outCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'دقيقة الخروج (0–1439) — مثال 1020',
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
                final result = _run('hr-attendance', () {
                  final checkIn =
                      int.tryParse(inCtrl.text.trim()) ?? -1;
                  final checkOut =
                      int.tryParse(outCtrl.text.trim()) ?? -1;
                  final rec = widget.state.hrService.recordAttendance(
                    session: widget.state.session,
                    employeeId: employeeId,
                    day: DateTime.now().toUtc(),
                    checkInMinutes: checkIn,
                    checkOutMinutes: checkOut,
                    at: DateTime.now().toUtc(),
                  );
                  final hours = rec.workedMinutes ~/ 60;
                  final minutes = rec.workedMinutes % 60;
                  return 'سُجّل حضور ${rec.id} — ${hours}س ${minutes}د عمل';
                });
                Navigator.of(ctx).pop();
                _showFeedback(result.message, ok: result.ok);
              },
              icon: const Icon(Icons.access_time),
              label: const Text('تسجيل'),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────── اعتماد إجازة ──────────────────────────────

  /// اعتماد إجازة موظف: عدد الأيام ودفعها أو بلا راتب وتاريخ بدايتها.
  void _openLeaveDialog(String employeeId) {
    final daysCtrl = TextEditingController(text: '1');
    final fromCtrl = TextEditingController();
    var unpaid = false;
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('اعتماد إجازة'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('الموظف: $employeeId',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                TextField(
                  controller: daysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'عدد الأيام',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: fromCtrl,
                  decoration: const InputDecoration(
                    labelText: 'تاريخ البداية (YYYY-MM-DD)',
                    border: OutlineInputBorder(),
                  ),
                ),
                CheckboxListTile(
                  value: unpaid,
                  onChanged: (v) => setDialogState(() => unpaid = v ?? false),
                  title: const Text('إجازة بلا راتب (تخصم من المسير)'),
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
                  final result = _run('hr-leave', () {
                    final parts = fromCtrl.text.trim().split('-');
                    final DateTime from;
                    if (parts.length == 3) {
                      from = DateTime.utc(
                        int.parse(parts[0]),
                        int.parse(parts[1]),
                        int.parse(parts[2]),
                      );
                    } else {
                      from = DateTime.now().toUtc();
                    }
                    final leave = widget.state.hrService.approveLeave(
                      session: widget.state.session,
                      employeeId: employeeId,
                      days: int.tryParse(daysCtrl.text.trim()) ?? 0,
                      unpaid: unpaid,
                      from: from,
                      at: DateTime.now().toUtc(),
                    );
                    return 'اعتُمدت الإجازة ${leave.id} — '
                        '${leave.days} يوم ${unpaid ? "بلا راتب" : "براتب"}';
                  });
                  Navigator.of(ctx).pop();
                  _showFeedback(result.message, ok: result.ok);
                },
                icon: const Icon(Icons.event_available),
                label: const Text('اعتماد'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────── صرف سلفة ──────────────────────────────────

  /// صرف سلفة نقدية من صندوق على حساب الموظف.
  void _openAdvanceDialog(String employeeId) {
    final amountCtrl = TextEditingController();
    final memoCtrl = TextEditingController();
    String? registerId;
    final registers = widget.state.registers;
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
            title: const Text('صرف سلفة من الصندوق'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('الموظف: $employeeId',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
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
                              child: Text('${r.id}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12)),
                            ))
                        .toList(),
                    onChanged: (v) => setDialogState(() => registerId = v),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'قيمة السلفة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: memoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'السبب / البيان',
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
                  final result = _run('hr-advance', () {
                    final amount =
                        MoneyInput.parseToMinor(amountCtrl.text) ?? 0;
                    final adv = widget.state.hrService.giveAdvance(
                      session: widget.state.session,
                      employeeId: employeeId,
                      registerId: registerId ?? 'R-SYP',
                      amountMinor: amount,
                      memo: memoCtrl.text.trim(),
                      at: DateTime.now().toUtc(),
                    );
                    return 'صُرفت السلفة ${adv.id} — '
                        '${MoneyInput.format(adv.amountMinor)} من ${adv.registerId}';
                  });
                  Navigator.of(ctx).pop();
                  _showFeedback(result.message, ok: result.ok);
                },
                icon: const Icon(Icons.payments),
                label: const Text('صرف'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────── مسير رواتب ────────────────────────────────

  /// تشغيل مسير رواتب الموظف لشهر محدد — يصرف الصافي من الصندوق ويخصم
  /// الإجازات غير المدفوعة ويسدد جزءاً من السلفة القائمة.
  void _openPayrollDialog(String employeeId) {
    final monthCtrl = TextEditingController();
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
          title: const Text('تشغيل مسير رواتب'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('الموظف: $employeeId',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  isDense: true,
                  style: const TextStyle(fontSize: 12),
                  value: registerId,
                  decoration: const InputDecoration(
                    labelText: 'صندوق الصرف',
                    border: OutlineInputBorder(),
                  ),
                  items: registers
                      .map((r) => DropdownMenuItem(
                            value: r.id,
                            child: Text('${r.id}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12)),
                          ))
                      .toList(),
                  onChanged: (v) => setDialogState(() => registerId = v),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: monthCtrl,
                decoration: const InputDecoration(
                  labelText: 'الشهر (YYYY-MM) — فارغ يعني الشهر الحالي',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'الصافي = الراتب − إجازات بلا راتب − سداد جزء من السلفة، '
                'ويُصرف نقدياً من صندوق الليرة.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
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
                final result = _run('hr-payroll', () {
                  final now = DateTime.now().toUtc();
                  var periodMonth = DateTime.utc(now.year, now.month, 1);
                  final parts = monthCtrl.text.trim().split('-');
                  if (parts.length == 2) {
                    periodMonth = DateTime.utc(
                        int.parse(parts[0]), int.parse(parts[1]), 1);
                  }
                  final payroll = widget.state.hrService.runPayroll(
                    session: widget.state.session,
                    employeeId: employeeId,
                    periodMonth: periodMonth,
                    registerId: registerId,
                    at: now,
                  );
                  return 'المسير ${payroll.id} (${payroll.period}) — '
                      'الراتب ${MoneyInput.format(payroll.grossMinor)}، '
                      'صافي ${MoneyInput.format(payroll.netMinor)}، '
                      'سلفة مسددة ${MoneyInput.format(payroll.advanceDeductionMinor)}، '
                      'نقدي مصروف ${MoneyInput.format(payroll.cashPaidMinor)}';
                });
                Navigator.of(ctx).pop();
                _showFeedback(result.message, ok: result.ok);
              },
              icon: const Icon(Icons.request_quote),
              label: const Text('تشغيل'),
            ),
          ],
        ),
      ),
      ),
    );
  }

  // ─────────────────────────────── تعطيل موظف ────────────────────────────────

  /// تعطيل موظف (حذف منطقي) — يُرفض ما دامت عليه سلفة غير مسددة.
  void _openDeactivateDialog(String employeeId) {
    final reasonCtrl = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تعطيل موظف'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('الموظف: $employeeId',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'سبب التعطيل (إلزامي)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'الحذف منطقي — يبقى الموظف بسجلاته وتقاريره، ويُرفض التعطيل '
                'ما دامت عليه سلفة غير مسددة.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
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
                final result = _run('hr-deactivate', () {
                  final emp = widget.state.hrService.softDeleteEmployee(
                    session: widget.state.session,
                    employeeId: employeeId,
                    reason: reasonCtrl.text.trim(),
                    at: DateTime.now().toUtc(),
                  );
                  return 'عُطّل الموظف «${emp.name}» حذفاً منطقياً';
                });
                Navigator.of(ctx).pop();
                _showFeedback(result.message, ok: result.ok);
              },
              icon: const Icon(Icons.person_off),
              label: const Text('تعطيل'),
            ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────── الواجهة ───────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final employees = widget.state.employees;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('الموارد البشرية',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'الموظفون والحضور والإجازات والسلف ومسيور الرواتب — الصلاحية: '
              'المدير والمحاسب ودور الموارد البشرية (رفض الخدمة لغيرهم).',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _openAddDialog,
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: const Text('تسجيل موظف'),
            ),
            const SizedBox(height: 8),
            if (_feedback.isNotEmpty) Text(_feedback, style: const TextStyle(fontSize: 12)),
            if (employees.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(Icons.badge_outlined, size: 40),
                      const SizedBox(height: 8),
                      const Text('لا موظفين مسجلين بعد',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(
                        'سجّل موظفيك لتفعيل الحضور والإجازات والسلف '
                        'ومسيور الرواتب الشهرية.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              ...employees.map(
                (e) => Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.badge_outlined),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${e.name} (${e.id})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${e.position} • راتب أساسي: '
                          '${MoneyInput.format(e.baseSalaryMinor)} ${e.currency}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.access_time, size: 16),
                              label: const Text('حضور'),
                              onPressed: () => _openAttendanceDialog(e.id),
                            ),
                            ActionChip(
                              avatar:
                                  const Icon(Icons.event_available, size: 16),
                              label: const Text('إجازة'),
                              onPressed: () => _openLeaveDialog(e.id),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.payments, size: 16),
                              label: const Text('سلفة'),
                              onPressed: () => _openAdvanceDialog(e.id),
                            ),
                            ActionChip(
                              avatar:
                                  const Icon(Icons.request_quote, size: 16),
                              label: const Text('مسير رواتب'),
                              onPressed: () => _openPayrollDialog(e.id),
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.person_off, size: 16),
                              label: const Text('تعطيل'),
                              onPressed: () => _openDeactivateDialog(e.id),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
