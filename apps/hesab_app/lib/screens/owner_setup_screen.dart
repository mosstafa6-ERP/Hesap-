/// شاشة إنشاء حساب المالك — أول تشغيل حصراً (7.0.0+74).
///
/// تظهر تلقائياً إن كان جدول المستخدمين فارغاً (لا يُنشأ «مالك-النظام»
/// تلقائياً إطلاقاً بعد الآن): اسم العرض، username فريد، كلمة مرور
/// (6+ أحرف للمدير) وتأكيدها، وPIN اختياري لتسريع الدخول. زر «إنشاء
/// وبدء» ينشئ المستخدم بدور مدير وفرع 1 عبر [AppState.createOwnerAccount]
/// ثم ينتقل إلى onboarding الدولة الموجود (بطاقة أول تشغيل) — وبعد
/// النجاح لا تُعاد هذه الشاشة أبداً ما دام المستخدمون موجودين.
library;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../version.dart';
import '../widgets/app_ui.dart';

class OwnerSetupScreen extends StatefulWidget {
  final AppState state;

  const OwnerSetupScreen({super.key, required this.state});

  @override
  State<OwnerSetupScreen> createState() => _OwnerSetupScreenState();
}

class _OwnerSetupScreenState extends State<OwnerSetupScreen> {
  final _nameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  /// التحقق المحلي قبل نداء الحالة — رسائل عربية قصيرة مفهومة.
  String? _validate() {
    if (_nameCtrl.text.trim().isEmpty) {
      return 'أدخل اسم العرض (اسمك أو اسم المتجر)';
    }
    if (_usernameCtrl.text.trim().isEmpty) {
      return 'أدخل اسم المستخدم (username)';
    }
    if (_passwordCtrl.text.trim().length < 6) {
      return 'كلمة مرور المالك: 6 أحرف على الأقل';
    }
    if (_passwordCtrl.text != _confirmCtrl.text) {
      return 'كلمة المرور والتأكيد غير متطابقين';
    }
    final pin = _pinCtrl.text.trim();
    if (pin.isNotEmpty && !RegExp(r'^\d{4,8}$').hasMatch(pin)) {
      return 'رمز PIN الاختياري: من 4 إلى 8 أرقام حصراً';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final error = _validate();
    if (error != null) {
      showSnack(context, error, ok: false);
      return;
    }
    setState(() => _busy = true);
    final result = await widget.state.createOwnerAccount(
      displayName: _nameCtrl.text,
      username: _usernameCtrl.text,
      password: _passwordCtrl.text,
      pin: _pinCtrl.text.trim().isEmpty ? null : _pinCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      showSnack(context, result.message, ok: false);
      return;
    }
    // النجاح: الجلسة جاهزة والبذرة شغّالة — الجذر يبني onboarding اللوحة
    // (بطاقة أول تشغيل الموجودة) تلقائياً عبر تغيّر authPhase.
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.workspace_premium,
                    color: Colors.white, size: 44),
                const SizedBox(height: 8),
                const Text(
                  'إنشاء حساب المالك',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'أنت أول من يستخدم $kAppName على هذا الجهاز — أنشئ حسابك '
                  'ثم أضف موظفيك بأدوارهم. بياناتك كلها تبقى داخل الجهاز.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 12,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 20),
                _field(
                  key: 'owner-name-field',
                  ctrl: _nameCtrl,
                  label: 'اسم العرض',
                  icon: Icons.badge_outlined,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                _field(
                  key: 'owner-username-field',
                  ctrl: _usernameCtrl,
                  label: 'اسم المستخدم (username) — فريد',
                  icon: Icons.person_outline,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                _field(
                  key: 'owner-password-field',
                  ctrl: _passwordCtrl,
                  label: 'كلمة المرور (6 أحرف على الأقل)',
                  icon: Icons.lock_outline,
                  obscure: true,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                _field(
                  key: 'owner-confirm-field',
                  ctrl: _confirmCtrl,
                  label: 'تأكيد كلمة المرور',
                  icon: Icons.lock_outline,
                  obscure: true,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                _field(
                  key: 'owner-pin-field',
                  ctrl: _pinCtrl,
                  label: 'رمز PIN السريع (اختياري — 4 إلى 8 أرقام)',
                  icon: Icons.pin_outlined,
                  obscure: true,
                  textInputAction: TextInputAction.done,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  key: const ValueKey('owner-create-button'),
                  onPressed: _busy ? null : _submit,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.rocket_launch_outlined),
                  label: const Text('إنشاء وبدء'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'كلمة المرور تُخزَّن هاشاً SHA-256 بملح المؤسسة — النص '
                  'الأصلي لا يُحفظ إطلاقاً',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.55),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required String key,
    required TextEditingController ctrl,
    required String label,
    required IconData icon,
    bool obscure = false,
    TextInputAction? textInputAction,
  }) {
    return TextField(
      key: ValueKey(key),
      controller: ctrl,
      obscureText: obscure,
      textInputAction: textInputAction,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        filled: true,
        fillColor: Colors.white,
        border: const OutlineInputBorder(),
      ),
    );
  }
}
