/// إدارة المستخدمين — الحوكمة ← «المستخدمون والإدارة» (7.0.0+74).
///
/// للمدير حصراً (Rbac.check manageUsers من الخدمة والواجهة معاً):
/// قائمة كل المستخدمين (الاسم، username، الدور، الحالة نشط/معطل)،
/// «+ إضافة موظف» بنافذة سفلية (اسم، username فريد، دور، كلمة مرور
/// أو PIN للأدوار التشغيلية، الفرع 1 افتراضياً)، وتعديل الاسم/الدور،
/// وإعادة تعيين كلمة المرور/PIN، والتعطيل/التفعيل منطقياً (لا حذف فعلي)
/// مع حماية آخر مدير نشط برسالة عربية من الخدمة.
///
/// كل النوافذ عبر AppSheet الموحد — تمرير داخلي وRTL ووعي باللوحة
/// فصفر Overflow على 360×800.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';

import '../app_state.dart';
import '../widgets/app_ui.dart';

/// نافذة الإدارة الرئيسية — تفتحها بطاقة «المستخدمون والإدارة».
class UserAdminSheet {
  UserAdminSheet._();

  static void show(BuildContext context, AppState state) {
    // حاجز الواجهة — الرفض النهائي في طبقة الخدمة (Rbac) دائماً.
    if (!state.canManageUsers) {
      showSnack(context, 'إدارة المستخدمين للمدير حصراً', ok: false);
      return;
    }
    AppSheet.show<void>(
      context,
      title: 'المستخدمون والإدارة',
      initialHeight: 0.85,
      builder: (ctx) => _UserAdminBody(state: state),
    );
  }
}

class _UserAdminBody extends StatelessWidget {
  final AppState state;

  const _UserAdminBody({required this.state});

  @override
  Widget build(BuildContext context) {
    final users = state.usersList;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'كل المستخدمين (${users.length}) — الحذف منطقي حصراً ولا يُحذف '
          'صف إطلاقاً، ولا يُعطّل آخر مدير نشط',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const ValueKey('user-admin-add-button'),
          onPressed: () => _showAddEmployeeSheet(context),
          icon: const Icon(Icons.person_add_alt),
          label: const Text('+ إضافة موظف'),
        ),
        const SizedBox(height: 8),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: users.length,
            itemBuilder: (ctx, i) {
              final u = users[i];
              final isCurrent = u.userId == state.session.userId;
              return Card(
                margin: const EdgeInsets.symmetric(vertical: 4),
                child: ListTile(
                  key: ValueKey('user-row-${u.userId}'),
                  leading: CircleAvatar(
                    backgroundColor:
                        u.isActive ? const Color(0xFF2563EB) : Colors.grey,
                    child: Text(
                      u.displayName.isEmpty ? '?' : u.displayName.characters.first,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  title: Text(
                    u.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  subtitle: Text(
                    '${u.userId} — ${u.role.ar}${isCurrent ? ' (أنت)' : ''} — '
                    '${u.isActive ? 'نشط' : 'معطل'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: IconButton(
                    key: ValueKey('user-actions-${u.userId}'),
                    tooltip: 'إجراءات',
                    icon: const Icon(Icons.more_vert),
                    onPressed: () =>
                        _showUserActionsSheet(context, u.userId, u.isActive),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ── إضافة موظف ──

  void _showAddEmployeeSheet(BuildContext context) {
    final nameCtrl = TextEditingController();
    final usernameCtrl = TextEditingController();
    final secretCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    Role selectedRole = Role.cashier;
    AppSheet.show<void>(
      context,
      title: '+ إضافة موظف',
      initialHeight: 0.85,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isOperational =
              PasswordPolicy.operationalRoles.contains(selectedRole);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('emp-name-field'),
                controller: nameCtrl,
                decoration:
                    const InputDecoration(labelText: 'اسم العرض'),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('emp-username-field'),
                controller: usernameCtrl,
                decoration: const InputDecoration(
                    labelText: 'اسم المستخدم (username) — فريد'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<Role>(
                key: const ValueKey('emp-role-dropdown'),
                value: selectedRole,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'الدور'),
                items: [
                  for (final role in Role.values)
                    DropdownMenuItem(value: role, child: Text(role.ar)),
                ],
                onChanged: (role) {
                  if (role != null) setSheetState(() => selectedRole = role);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('emp-secret-field'),
                controller: secretCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: isOperational
                      ? 'رمز PIN (4–8 أرقام — لا 1234/0000/تسلسل)'
                      : 'كلمة المرور (6 أحرف على الأقل)',
                ),
              ),
              const SizedBox(height: 8),
              if (!isOperational)
                TextField(
                  key: const ValueKey('emp-pin-field'),
                  controller: pinCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'رمز PIN السريع (اختياري)',
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'الفرع: 1 (الافتراضي)',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const ValueKey('emp-save-button'),
                onPressed: () async {
                  final result = state.registerEmployee(
                    displayName: nameCtrl.text,
                    username: usernameCtrl.text,
                    role: selectedRole,
                    secret: secretCtrl.text,
                    pin: pinCtrl.text,
                  );
                  if (!context.mounted) return;
                  Navigator.of(ctx).pop();
                  showSnack(context, result.message, ok: result.ok);
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('حفظ الموظف'),
              ),
            ],
          );
        },
      ),
    );
  }

  // ── إجراءات مستخدم ──

  void _showUserActionsSheet(
      BuildContext context, String userId, bool isActive) {
    AppActionMenu.show(
      context,
      title: 'إجراءات: $userId',
      actions: [
        AppAction(
          'تعديل الاسم والدور',
          icon: Icons.edit_outlined,
          onTap: () => _showEditUserSheet(context, userId),
        ),
        AppAction(
          'إعادة تعيين كلمة المرور/PIN',
          icon: Icons.password_outlined,
          onTap: () => _showResetCredentialSheet(context, userId),
        ),
        AppAction(
          isActive ? 'تعطيل المستخدم' : 'إعادة تفعيل المستخدم',
          icon: isActive ? Icons.block_outlined : Icons.check_circle_outline,
          color: isActive ? Colors.red.shade700 : Colors.green.shade700,
          onTap: () async {
            if (!isActive) {
              final r = state.setUserActive(username: userId, active: true);
              if (context.mounted) {
                showSnack(context, r.message, ok: r.ok);
              }
              return;
            }
            // التعطيل عملية حساسة — تأكيد صريح أولاً (نمط الحذف المنطقي).
            final confirmed = await AppConfirmDialog.show(
              context,
              title: 'تعطيل المستخدم',
              message: 'سيُعطّل المستخدم «$userId» ولن يستطيع الدخول بعد '
                  'ذلك. التعطيل منطقي ويمكن إعادة تفعيله لاحقاً.',
              confirmLabel: 'تعطيل',
              danger: true,
            );
            if (!confirmed) return;
            final r = state.setUserActive(username: userId, active: false);
            if (context.mounted) {
              showSnack(context, r.message, ok: r.ok);
            }
          },
        ),
      ],
    );
  }

  // ── تعديل الاسم والدور ──

  void _showEditUserSheet(BuildContext context, String userId) {
    final user = state.db.users[userId];
    if (user == null) return;
    final nameCtrl = TextEditingController(text: user.displayName);
    Role selectedRole = user.role;
    AppSheet.show<void>(
      context,
      title: 'تعديل: $userId',
      initialHeight: 0.6,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('edit-name-field'),
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'اسم العرض'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Role>(
              key: const ValueKey('edit-role-dropdown'),
              value: selectedRole,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'الدور'),
              items: [
                for (final role in Role.values)
                  DropdownMenuItem(value: role, child: Text(role.ar)),
              ],
              onChanged: (role) {
                if (role != null) setSheetState(() => selectedRole = role);
              },
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('edit-save-button'),
              onPressed: () {
                final result = state.updateUserProfile(
                  username: userId,
                  displayName: nameCtrl.text.trim(),
                  role: selectedRole,
                );
                Navigator.of(ctx).pop();
                showSnack(context, result.message, ok: result.ok);
              },
              icon: const Icon(Icons.save_outlined),
              label: const Text('حفظ التعديل'),
            ),
          ],
        ),
      ),
    );
  }

  // ── إعادة تعيين بيانات الدخول ──

  void _showResetCredentialSheet(BuildContext context, String userId) {
    final passwordCtrl = TextEditingController();
    final pinCtrl = TextEditingController();
    AppSheet.show<void>(
      context,
      title: 'إعادة تعيين بيانات الدخول — $userId',
      initialHeight: 0.6,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('reset-password-field'),
            controller: passwordCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'كلمة مرور جديدة (اتركها فارغة لعدم التغيير)',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('reset-pin-field'),
            controller: pinCtrl,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'رمز PIN جديد (اختياري — 4 إلى 8 أرقام)',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('reset-save-button'),
            onPressed: () {
              final result = state.resetUserCredential(
                username: userId,
                newPassword: passwordCtrl.text,
                newPin: pinCtrl.text,
              );
              Navigator.of(ctx).pop();
              showSnack(context, result.message, ok: result.ok);
            },
            icon: const Icon(Icons.password_outlined),
            label: const Text('حفظ بيانات الدخول'),
          ),
        ],
      ),
    );
  }
}
