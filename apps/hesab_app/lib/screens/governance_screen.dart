/// شاشة الحوكمة والنسخ — بطاقة T19: الأدوار والصلاحيات، سجل التدقيق،
/// حالة ZATCA (عرض فقط)، والنسخ الاحتياطي/الاستعادة (المدير حصراً).
///
/// جودة الهاتف: ListView ممرّر بلا أي صف ثابت عريض — صفر RenderFlex
/// Overflow على 360px، وRTL كامل عبر Directionality الجذر.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import '../app_state.dart';

class GovernanceScreen extends StatelessWidget {
  final AppState state;

  const GovernanceScreen({super.key, required this.state});

  void _notify(BuildContext context, ({bool ok, String message}) result) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.ok ? Colors.green.shade700 : Colors.red.shade700,
      ),
    );
  }

  /// فحص نص ملصوق بحثاً عن أسرار — القاعدة 5 من الميثاق (T19).
  Future<void> _scanSecrets(BuildContext context) async {
    final ctrl = TextEditingController();
    final findings = <String>[];
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('فاحص الأسرار', style: TextStyle(fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('الصق نصاً أو كوداً لفحصه قبل أي استخدام — '
                    'القاعدة 5: صفر أسرار في أي ملف.',
                    style: TextStyle(fontSize: 11)),
                const SizedBox(height: 8),
                TextField(
                  controller: ctrl,
                  maxLines: 5,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
            FilledButton(
              onPressed: () {
                findings
                  ..clear()
                  ..addAll(SecretScanner.scan(ctrl.text)
                      .map((f) => f.toString()));
                Navigator.pop(ctx);
                showDialog<void>(
                  context: context,
                  builder: (ctx2) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: AlertDialog(
                      title: const Text('نتيجة الفحص',
                          style: TextStyle(fontSize: 16)),
                      content: Text(findings.isEmpty
                          ? 'صفر أسرار — النص سليم (القاعدة 5).'
                          : findings.take(10).join('\n')),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx2),
                          child: const Text('إغلاق'),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: const Text('فحص'),
            ),
          ],
        ),
      ),
    );
  }

  /// تصدير نسخة JSON وعرضها في نافذة قابلة للتحديد والنسخ.
  Future<void> _exportBackup(BuildContext context) async {
    final result = state.runOp('backup-export', () {
      final json = BackupService(state.db)
          .exportBackup(session: state.session);
      return json;
    });
    if (!context.mounted) return;
    if (!result.ok) {
      _notify(context, result);
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('نسخة الاحتياطي (JSON)',
                          style: TextStyle(fontWeight: FontWeight.bold))),
                      IconButton(
                        icon: const Icon(Icons.copy),
                        tooltip: 'نسخ إلى الحافظة',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: result.message));
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('تم النسخ إلى الحافظة')),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        result.message,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 10),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// استعادة من نص JSON ملصوق في الحقل — مع تأكيد صريح قبل التنفيذ.
  Future<void> _restoreBackup(BuildContext context) async {
    final jsonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('استعادة نسخة احتياطية'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('الصق نص النسخة JSON كاملاً — الاستبدال شامل '
                    'وسلسلة الهاش تُتحقق قبل أي كتابة.'),
                const SizedBox(height: 8),
                TextField(
                  controller: jsonCtrl,
                  maxLines: 6,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 10),
                  decoration: const InputDecoration(
                    hintText: '{"version":1, ...}',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('استعادة'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    final result = state.runOp('backup-restore', () {
      return BackupService(state.db).restoreBackup(
        session: state.session,
        json: jsonCtrl.text.trim(),
      );
    });
    _notify(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final zatca = ZatcaStatusService(state.db).status();
    final auditRows = state.db.audit.rows.reversed.take(12).toList();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('الحوكمة والنسخ', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          // بطاقة حالة ZATCA — عرض فقط بلا أي اتصال.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('حالة الفوترة الإلكترونية (ZATCA)',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text('المرحلة: ${zatca.phase.ar}'),
                  Text('فواتير البيع: ${zatca.salesInvoicesCount}'),
                  Text('الإشعارات الدائنة: ${zatca.creditNotesCount}'),
                  Text(zatca.message,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // بطاقة النسخ الاحتياطي والاستعادة — المدير حصراً من طبقة الخدمة.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('النسخ الاحتياطي والاستعادة',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text('نسخة JSON كاملة لكل الجداول — الاستعادة تتحقق '
                      'من سلسلة الهاش قبل أي كتابة (المدير حصراً).',
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: () => _exportBackup(context),
                        icon: const Icon(Icons.download),
                        label: const Text('تصدير نسخة'),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => _restoreBackup(context),
                        icon: const Icon(Icons.restore),
                        label: const Text('استعادة'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // بطاقة سجل التدقيق — آخر 12 صفاً.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text('سجل التدقيق (آخر الصفوف)',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      Icon(
                        state.db.audit.verify() ? Icons.verified : Icons.error,
                        color: state.db.audit.verify()
                            ? Colors.green.shade700
                            : Colors.red.shade700,
                        size: 18,
                      ),
                      const SizedBox(width: 4),
                      Text(state.db.audit.verify() ? 'السلسلة سليمة' : 'سلسلة مكسورة!',
                          style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final row in auditRows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '#${row.seq} ${row.actor} — ${row.action} (${row.docRef})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                      ),
                    ),
                  if (auditRows.isEmpty)
                    const Text('لا صفوف بعد', style: TextStyle(fontSize: 11)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // بطاقة الأدوار والصلاحيات — المصفوفة الثابتة.
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('الأدوار والصلاحيات',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  for (final role in Role.values)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '${role.ar}: ${Rbac.permissionsOf(role).length} صلاحية',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          // بطاقة قواعد الحوكمة الثابتة — فاحص الأسرار والحزم الموثوقة
          // وصانع/مدقق وسيادة البيانات (T19 كامل).
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('قواعد الحوكمة الثابتة',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text('فاحص الأسرار: 4 قواعد (مفاتيح ورموز AWS وStripe '
                      'ومفاتيح خاصة) — القاعدة 5: صفر أسرار في أي ملف.',
                      style: const TextStyle(fontSize: 12)),
                  Text('الحزم الموثوقة: ${TrustedPackages.allowed.join('، ')} '
                      '— كل حزمة خارج القائمة مرفوضة.',
                      style: const TextStyle(fontSize: 12)),
                  Text('صانع/مدقق: الاعتماد الذاتي مرفوض — المعتمِر مختلف '
                      'عن الصانع إلزاماً في كل قرار يتطلب اعتماداً.',
                      style: const TextStyle(fontSize: 12)),
                  Text('سيادة البيانات: أي تصدير خارجي يتطلب موافقة موثقة '
                      'وسبباً غير فارغ ومقصداً صريحاً — وإلا حجب.',
                      style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    onPressed: () => _scanSecrets(context),
                    icon: const Icon(Icons.search, size: 18),
                    label: const Text('فحص نص بالفاحص'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
