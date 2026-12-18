/// شاشة الموارد البشرية — الموظفون والرواتب (إدارة بصلاحية manageHr).
library;

import 'package:flutter/material.dart';

import '../app_state.dart';

class HrScreen extends StatefulWidget {
  final AppState state;

  const HrScreen({super.key, required this.state});

  @override
  State<HrScreen> createState() => _HrScreenState();
}

class _HrScreenState extends State<HrScreen> {
  String _feedback = '';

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
                final result = widget.state.runOp('hr-add', () {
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
                setState(() => _feedback = result.message);
                if (!result.ok) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content: Text(result.message),
                        backgroundColor: Colors.red.shade700),
                  );
                }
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
              'الموظفون والحضور والإجازات والسلف والمسيوب — الصلاحية: '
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
                        'سجّل موظفيك لتفعيل الحضور والسلف والمسيوب الشهري.',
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
                  child: ListTile(
                    leading: const Icon(Icons.badge_outlined),
                    title: Text('${e.name} (${e.id})'),
                    subtitle: Text(
                      '${e.position} • راتب أساسي: '
                      '${MoneyInput.format(e.baseSalaryMinor)} ${e.currency}',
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
