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
import '../core/permissions/permission_service.dart';
import '../diagnostics.dart' show kDiagnosticsVisible;
import '../widgets/app_ui.dart';

class GovernanceScreen extends StatelessWidget {
  final AppState state;

  /// خدمة الأذونات المحقونة — للاختبارات وكيلاً وهمياً بلا جهاز؛
  /// null يعني الوكيل الحقيقي فوق المنصة.
  final AppPermissionService? permissionService;

  const GovernanceScreen({super.key, required this.state, this.permissionService});

  /// تغذية راجعة موحدة — نجاح أخضر ورفض أحمر، والإشعار السابق المعلّق
  /// يُخفى فوراً فلا يبقى خطأ أحمر قديماً بعد نجاح لاحق.
  void _notify(BuildContext context, ({bool ok, String message}) result) {
    showSnack(context, result.message, ok: result.ok);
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

  /// ضمان إذن الملفات قبل مسار التصدير/الاستعادة — عبر الخدمة الموحدة:
  /// الرفض المؤقت يعطي SnackBar مع «إعادة المحاولة»، والرفض الدائم
  /// يفتح إعدادات النظام برسالة عربية — وفي الحالتين يستمر البديل
  /// اليدوي الحالي (عرض JSON داخل Bottom Sheet للنسخ اليدوي).
  Future<void> _ensureFilesPermission(BuildContext context) async {
    await (permissionService ?? const AppPermissionService())
        .ensure(AppPermission.files, context: context);
    if (!context.mounted) return;
  }

  /// تصدير نسخة JSON وعرضها في نافذة قابلة للتحديد والنسخ.
  Future<void> _exportBackup(BuildContext context) async {
    await _ensureFilesPermission(context);
    if (!context.mounted) return;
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
    await _ensureFilesPermission(context);
    if (!context.mounted) return;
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

  // ── نوافذ الحوكمة 2026 ──

  /// حالة ZATCA — عرض فقط داخل نافذة.
  void _showZatcaSheet(BuildContext context, ZatcaStatus zatca) {
    AppSheet.show<void>(
      context,
      title: 'حالة الفوترة الإلكترونية (ZATCA)',
      initialHeight: 0.5,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'المرحلة: ${zatca.phase.ar}\n'
            'فواتير البيع: ${zatca.salesInvoicesCount}\n'
            'الإشعارات الدائنة: ${zatca.creditNotesCount}',
            style: const TextStyle(fontSize: 13, height: 1.6),
          ),
          const SizedBox(height: 6),
          Text(zatca.message, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }

  /// النسخ الاحتياطي والاستعادة — Sheet فيها «تصدير نسخة» و«استعادة»؛
  /// الاستعادة تفتح Dialog تأكيد + حقل لصق JSON (المدير حصراً من النواة).
  void _showBackupSheet(BuildContext context) {
    AppSheet.show<void>(
      context,
      title: 'النسخ الاحتياطي والاستعادة',
      initialHeight: 0.45,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('backup-export-tile'),
            leading: const Icon(Icons.file_download),
            title: const Text('تصدير نسخة'),
            subtitle: const Text('نص JSON قابل للنسخ والحفظ'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () {
              Navigator.pop(ctx);
              _exportBackup(context);
            },
          ),
          ListTile(
            key: const ValueKey('backup-restore-tile'),
            leading: const Icon(Icons.restore),
            title: const Text('استعادة'),
            subtitle: const Text('لصق نسخة JSON مع تأكيد صريح'),
            trailing: const Icon(Icons.chevron_left),
            onTap: () {
              Navigator.pop(ctx);
              _restoreBackup(context);
            },
          ),
        ],
      ),
    );
  }

  /// سجل التدقيق — نافذة قابلة للتمرير مع فلتر نصي حي.
  void _showAuditSheet(BuildContext context) {
    final filterCtrl = TextEditingController();
    AppSheet.show<void>(
      context,
      title: 'سجل التدقيق — سلسلة الهاش',
      initialHeight: 0.8,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final query = filterCtrl.text.trim().toLowerCase();
          final rows = state.db.audit.rows
              .where((r) =>
                  query.isEmpty ||
                  r.actor.toLowerCase().contains(query) ||
                  r.action.toLowerCase().contains(query) ||
                  r.docRef.toLowerCase().contains(query))
              .toList()
              .reversed
              .toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: filterCtrl,
                onChanged: (_) => setSheetState(() {}),
                decoration: const InputDecoration(
                  labelText: 'فلترة بالمستخدم أو الإجراء أو المستند',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.5,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (rows.isEmpty)
                        const Text('لا صفوف مطابقة.',
                            style: TextStyle(fontSize: 11)),
                      for (final row in rows)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '#${row.seq} ${row.actor} — ${row.action} (${row.docRef})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, fontFamily: 'monospace'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('إغلاق'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// الأدوار والصلاحيات — المصفوفة داخل نافذة.
  void _showRolesSheet(BuildContext context) {
    AppSheet.show<void>(
      context,
      title: 'الأدوار والصلاحيات',
      initialHeight: 0.6,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final role in Role.values)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                role == state.session.role
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off,
                size: 18,
              ),
              title: Text(role.ar, style: const TextStyle(fontSize: 13)),
              trailing: Text(
                '${Rbac.permissionsOf(role).length} صلاحية',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }

  /// المستخدمون والإدارة (RBAC UI) — للمدير حصراً: الجلسة الحالية
  /// وتبديل الأدوار ومرجع المصفوفة.
  void _showUsersSheet(BuildContext context) {
    if (state.session.role != Role.manager) {
      _notify(context, (
        ok: false,
        message: 'إدارة المستخدمين والأدوار للمدير حصراً',
      ));
      return;
    }
    AppSheet.show<void>(
      context,
      title: 'المستخدمون والإدارة',
      initialHeight: 0.55,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.account_circle),
              title: Text('${state.session.userId}'),
              subtitle: Text(
                'الدور: ${state.session.role.ar} — الفرع ${state.session.branchId}',
              ),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'تبديل الدور الحالي — يظهر سلوك RBAC فوراً على كل الشاشات '
            '(الرفض النهائي من طبقة الخدمة):',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final role in Role.values)
                ChoiceChip(
                  label: Text(role.ar, style: const TextStyle(fontSize: 12)),
                  selected: state.session.role == role,
                  onSelected: (_) {
                    state.switchRole(role);
                    Navigator.pop(ctx);
                    _notify(context, (
                      ok: true,
                      message: 'سُجّل الدخول بدور ${role.ar}',
                    ));
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إغلاق'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zatca = ZatcaStatusService(state.db).status();
    final chainOk = state.db.audit.verify();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        children: [
          Text('الحوكمة والنسخ',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          // قائمة ListTiles — كل بطاقة تفتح نافذتها المخصصة بدل
          // بطاقات متراصة تملأ الشاشة بمحتواها الكامل.
          Card(
            child: ListTile(
              key: const ValueKey('gov-zatca-tile'),
              leading: const Icon(Icons.receipt_long),
              title: const Text('حالة الفوترة الإلكترونية (ZATCA)'),
              subtitle: Text('المرحلة: ${zatca.phase.ar}'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => _showZatcaSheet(context, zatca),
            ),
          ),
          Card(
            child: ListTile(
              key: const ValueKey('gov-backup-tile'),
              leading: const Icon(Icons.backup_outlined),
              title: const Text('النسخ الاحتياطي والاستعادة'),
              subtitle: const Text('تصدير نسخة JSON أو استعادتها'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => _showBackupSheet(context),
            ),
          ),
          Card(
            child: ListTile(
              key: const ValueKey('gov-audit-tile'),
              leading: const Icon(Icons.history),
              title: const Text('سجل التدقيق'),
              subtitle: Text(
                '${state.db.audit.rows.length} صف — بسلسلة هاش متحققة',
              ),
              trailing: Icon(
                chainOk ? Icons.verified : Icons.gpp_bad,
                color: chainOk ? Colors.green : Colors.red,
              ),
              onTap: () => _showAuditSheet(context),
            ),
          ),
          Card(
            child: ListTile(
              key: const ValueKey('gov-roles-tile'),
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('الأدوار والصلاحيات'),
              subtitle: const Text('المصفوفة الكاملة لكل دور'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => _showRolesSheet(context),
            ),
          ),
          Card(
            child: ListTile(
              key: const ValueKey('gov-users-tile'),
              leading: const Icon(Icons.manage_accounts),
              title: const Text('المستخدمون والإدارة'),
              subtitle: const Text('إدارة الجلسة والأدوار — للمدير حصراً'),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => _showUsersSheet(context),
            ),
          ),
          const SizedBox(height: 8),
          // بطاقة قواعد الحوكمة الثابتة (فاحص الأسرار، الحزم الموثوقة،
          // صانع/مدقق، سيادة البيانات) — **داخل «تشخيص متقدم» حصراً**:
          // مصطلحات تطويرية لا تخص التاجر، فلا تظهر له إطلاقاً افتراضياً،
          // وتبقى متاحة للمطوّر من مفتاح الإعدادات أو الضغط المطول.
          // (الوظيفة محفوظة كاملة — فقط مخفية عن واجهة التاجر.)
          ValueListenableBuilder<bool>(
            valueListenable: kDiagnosticsVisible,
            builder: (context, visible, _) => visible
                ? Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('قواعد الحوكمة الثابتة (تشخيص متقدم)',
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
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: ElevatedButton.icon(
                              onPressed: () => _scanSecrets(context),
                              icon: const Icon(Icons.search, size: 18),
                              label: const Text('فحص نص بالفاحص'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}
