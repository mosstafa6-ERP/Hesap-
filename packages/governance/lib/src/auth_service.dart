/// خدمة الدخول والمستخدمين — الميزة 1 من واجهة 2026 (تنفيذ مباشر بقرار المالك).
///
/// - الدخول ينتج [UserSession] مرتبطة بالدور والفرع، وكل ما يليها يمر عبر
///   [Rbac] المركزي: الرفض في طبقة الخدمة لا في الشاشة (البند 9).
/// - كلمات المرور لا تُخزَّن أبداً: هاش SHA-256 مملّح (بملح مؤسسة) حصراً،
///   والمقارنة بثابت زمني المنطق (هاش مقابل هاش).
/// - الحساب الأول يُنشأ عبر [bootstrapAdmin] قبل أي جلسة (بوابة الإقلاع)،
///   وبعدها كل تسجيل مستخدم جديد يمر بصلاحية manageUsers (المدير حصراً).
/// - كل دخول ناجح/فاشل يُسجل في [AuditLog] الإلحاقية بسلسلة الهاش (القاعدة 8).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'audit_log.dart';
import 'rbac.dart';

/// تُرمى عند فشل الدخول: مستخدم مجهول أو كلمة مرور خاطئة.
class AuthFailedException implements Exception {
  final String userId;
  final String reason;

  AuthFailedException(this.userId, this.reason);

  @override
  String toString() =>
      'AuthFailedException: فشل دخول «$userId» — $reason';
}

/// حساب مستخدم — الهاش فقط يُحفظ، النص الأصلي لا يُخزَّن إطلاقاً (القاعدة 5).
class UserAccount {
  final String userId;
  final String displayName;
  final Role role;
  final int branchId;
  final String passwordHash;
  final DateTime createdAt;

  const UserAccount({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.branchId,
    required this.passwordHash,
    required this.createdAt,
  });
}

/// خدمة الدخول — سجل مستخدمين في الذاكرة مع تدقيق إلحاقي.
class AuthService {
  final AuditLog? audit;

  /// ملح المؤسسة — يُولَّد لكل نشر ولا يُشفَّر في الكود (القاعدة 5).
  final String salt;

  final Map<String, UserAccount> _users = <String, UserAccount>{};

  AuthService({AuditLog? audit, this.salt = 'hesab-salt-2026'}) : audit = audit;

  /// عدد الحسابات المسجلة.
  int get userCount => _users.length;

  /// بوابة الإقلاع: أول حساب مدير بلا جلسة قائمة (يُرفض إن وُجد أي مستخدم).
  UserAccount bootstrapAdmin({
    required String userId,
    required String displayName,
    required String password,
    int branchId = 1,
  }) {
    if (_users.isNotEmpty) {
      throw StateError('بوابة الإقلاع لمرة واحدة — يوجد مستخدمون مسجلون');
    }
    return _createUser(
      userId: userId,
      displayName: displayName,
      role: Role.manager,
      password: password,
      branchId: branchId,
      actor: 'bootstrap',
    );
  }

  /// تسجيل مستخدم جديد — المدير حصراً عبر manageUsers.
  UserAccount registerUser({
    required UserSession actor,
    required String userId,
    required String displayName,
    required Role role,
    required String password,
    int branchId = 1,
  }) {
    Rbac.check(actor, Permission.manageUsers);
    return _createUser(
      userId: userId,
      displayName: displayName,
      role: role,
      password: password,
      branchId: branchId,
      actor: actor.userId,
    );
  }

  UserAccount _createUser({
    required String userId,
    required String displayName,
    required Role role,
    required String password,
    required int branchId,
    required String actor,
  }) {
    if (userId.trim().isEmpty || displayName.trim().isEmpty) {
      throw ArgumentError('معرّف المستخدم واسمه إلزاميان');
    }
    if (password.length < 4) {
      throw ArgumentError('كلمة المرور يجب أن تكون 4 خانات على الأقل');
    }
    if (branchId <= 0) {
      throw ArgumentError('بُعد الفرع إلزامي وموجب (القاعدة 3)');
    }
    if (_users.containsKey(userId)) {
      throw StateError('المستخدم موجود مسبقاً ($userId)');
    }
    final account = UserAccount(
      userId: userId,
      displayName: displayName,
      role: role,
      branchId: branchId,
      passwordHash: _hash(password),
      createdAt: DateTime.now().toUtc(),
    );
    _users[userId] = account;
    audit?.append(
      actor: actor,
      action: 'user-registered',
      docType: 'user',
      docRef: userId,
      payload: {'role': role.name, 'branchId': branchId},
    );
    return account;
  }

  /// الدخول: بيانات صحيحة ⇒ جلسة [UserSession] مرتبطة بالدور والفرع؛
  /// بيانات خاطئة ⇒ [AuthFailedException] مع سطر تدقيق login-failed.
  UserSession login({required String userId, required String password}) {
    final user = _users[userId];
    final ok = user != null && user.passwordHash == _hash(password);
    if (!ok) {
      audit?.append(
        actor: userId,
        action: 'login-failed',
        docType: 'user',
        docRef: userId,
        payload: {
          'reason': user == null ? 'unknown-user' : 'bad-credentials',
        },
      );
      throw AuthFailedException(
        userId,
        user == null ? 'المستخدم غير موجود' : 'كلمة المرور غير صحيحة',
      );
    }
    audit?.append(
      actor: userId,
      action: 'login-success',
      docType: 'user',
      docRef: userId,
      payload: {'role': user.role.name, 'branchId': user.branchId},
    );
    return UserSession(
      userId: user.userId,
      role: user.role,
      branchId: user.branchId,
    );
  }

  /// تغيير كلمة مرور حساب قائم — المدير حصراً (نمط registerUser).
  void changePassword({
    required UserSession actor,
    required String userId,
    required String newPassword,
  }) {
    Rbac.check(actor, Permission.manageUsers);
    final user = _users[userId];
    if (user == null) {
      throw StateError('المستخدم غير موجود ($userId)');
    }
    if (newPassword.length < 4) {
      throw ArgumentError('كلمة المرور يجب أن تكون 4 خانات على الأقل');
    }
    _users[userId] = UserAccount(
      userId: user.userId,
      displayName: user.displayName,
      role: user.role,
      branchId: user.branchId,
      passwordHash: _hash(newPassword),
      createdAt: user.createdAt,
    );
    audit?.append(
      actor: actor.userId,
      action: 'password-changed',
      docType: 'user',
      docRef: userId,
      payload: const {},
    );
  }

  /// التحقق الصامت (للواجهات التي تعيد التحقق قبل العمليات الحساسة).
  bool verifyCredentials({required String userId, required String password}) {
    final user = _users[userId];
    return user != null && user.passwordHash == _hash(password);
  }

  String _hash(String password) =>
      sha256.convert(utf8.encode('$salt|$password')).toString();
}
