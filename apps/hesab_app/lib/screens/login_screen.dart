/// شاشة الدخول الحقيقية — بوابة المستخدمين داخل الجهاز (7.0.0+74).
///
/// تظهر عند بدء التطبيق إن وُجد مستخدمون وبلا جلسة محفوظة: بطاقات
/// المستخدمين المحليين (الاسم + الدور + آخر استخدام) وقسم «دخول بحساب
/// آخر» بحقلَي username وpassword/PIN. التحقق عبر [AppState.loginWithCredentials]
/// (AuthService + العدّ والقفل الأُسّي)، والرسائل كلها عربية، والتمرير
/// الكامل مع وعي بلوحة المفاتيح فلا Overflow على 360×800 ولا حقل محجوب.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';

import '../app_state.dart';
import '../version.dart' show kAppName;
import '../widgets/app_ui.dart';

/// شاشة الدخول — حالة تُدار محلياً للحقول فقط؛ نجاح الدخول يغيّر
/// [AppState.authPhase] فيبني الجذر اللوحة تلقائياً عبر الإشعارات.
class LoginScreen extends StatefulWidget {
  final AppState state;

  const LoginScreen({super.key, required this.state});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usernameCtrl = TextEditingController();
  final _secretCtrl = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  /// نص آخر استخدام بالعربية — «لم يدخل بعد» أو تاريخ اليوم/التاريخ.
  String _lastUsedAr(int ms) {
    if (ms <= 0) return 'لم يدخل بعد';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    final sameDay =
        d.year == now.year && d.month == now.month && d.day == now.day;
    final two = (int v) => v.toString().padLeft(2, '0');
    final hm = '${two(d.hour)}:${two(d.minute)}';
    return sameDay
        ? 'آخر استخدام اليوم $hm'
        : 'آخر استخدام ${d.year}-${two(d.month)}-${two(d.day)} $hm';
  }

  Future<void> _submit() async {
    if (_busy) return;
    final username = _usernameCtrl.text.trim();
    final secret = _secretCtrl.text;
    if (username.isEmpty || secret.isEmpty) {
      showSnack(context, 'أدخل اسم المستخدم وكلمة المرور/PIN', ok: false);
      return;
    }
    setState(() => _busy = true);
    final result = await widget.state.loginWithCredentials(
      username: username,
      secret: secret,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      showSnack(context, result.message, ok: false);
    }
    // النجاح يغيّر authPhase فيبني الجذر اللوحة تلقائياً — لا تنقل يدوي.
  }

  void _prefill(String userId) {
    setState(() {
      _usernameCtrl.text = userId;
    });
    // التركيز على حقل السر مباشرة — اختيار البطاقة يسرّع الدخول.
  }

  @override
  Widget build(BuildContext context) {
    // المستخدمون النشطون حصراً على شاشة الدخول — المعطل لا يُعرض له
    // بطاقة إطلاقاً (الدخول مرفوض من الخدمة، والبطاقة مضللة).
    final users = widget.state.usersList
        .where((u) => u.isActive && !u.deleted)
        .toList();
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
                const Icon(Icons.account_balance_wallet,
                    color: Colors.white, size: 44),
                const SizedBox(height: 8),
                const Text(
                  kAppName,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'سجّل الدخول للمتابعة',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 20),
                if (users.isNotEmpty) ...[
                  const Text(
                    'المستخدمون المسجلون',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final u in users.take(6))
                    _UserCard(
                      key: ValueKey('login-user-card-${u.userId}'),
                      displayName: u.displayName,
                      userId: u.userId,
                      roleAr: u.role.ar,
                      lastUsedAr: _lastUsedAr(u.lastUsedAtMs),
                      onTap: () => _prefill(u.userId),
                    ),
                  const SizedBox(height: 16),
                ],
                const Text(
                  'دخول بحساب آخر',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('login-username-field'),
                  controller: _usernameCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'اسم المستخدم',
                    prefixIcon: Icon(Icons.person_outline),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('login-secret-field'),
                  controller: _secretCtrl,
                  obscureText: true,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور أو رمز PIN',
                    prefixIcon: Icon(Icons.lock_outline),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  key: const ValueKey('login-submit-button'),
                  onPressed: _busy ? null : _submit,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login),
                  label: const Text('دخول'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'خمس محاولات خاطئة متتالية تقفل الدخول مؤقتاً على هذا الجهاز',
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
}

/// بطاقة مستخدم محلي — الاسم المعروض + المعرّف + الدور + آخر استخدام.
class _UserCard extends StatelessWidget {
  final String displayName;
  final String userId;
  final String roleAr;
  final String lastUsedAr;
  final VoidCallback onTap;

  const _UserCard({
    super.key,
    required this.displayName,
    required this.userId,
    required this.roleAr,
    required this.lastUsedAr,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF1E293B),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: const Color(0xFF2563EB),
          child: Text(
            displayName.isEmpty ? '?' : displayName.characters.first,
            style: const TextStyle(color: Colors.white),
          ),
        ),
        title: Text(
          displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          '$userId — $roleAr',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 12),
        ),
        trailing: Text(
          lastUsedAr,
          style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 10),
        ),
      ),
    );
  }
}
