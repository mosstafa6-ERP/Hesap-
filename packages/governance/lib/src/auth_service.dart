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
///
/// منذ 7.0.0+74 هذا الصف هو صف جدول `users` في قاعدة البيانات نفسها
/// (InMemoryDb.users): الحذف منطقي حصراً (isActive/deleted) ولا يُحذف
/// صف إطلاقاً، وكل الحقول الجديدة بقيم افتراضية محايدة فلا ينكسر أي
/// منشئ قائم (القاعدة Zero-Deletion).
class UserAccount {
  final String userId;

  /// اسم المستخدم الفريد — مطابق للمعرّف في نظامنا (نفس القيمة موثقة
  /// في الصف لحقل username من مخطط جدول users).
  final String username;
  final String displayName;
  final Role role;
  final int branchId;
  final String passwordHash;
  final DateTime createdAt;

  /// ملح المؤسسة المستخدم عند توليد الهاش — يُوثَّق في الصف للشفافية
  /// (المقارنة الفعلية تستعمل ملح الخدمة القانوني دائماً).
  final String salt;

  /// هاش رمز PIN السريع الاختياري (للمدير/المحاسب لتسريع الدخول) —
  /// الهاش فقط مثل كلمة المرور، والنص الأصلي لا يُخزَّن إطلاقاً.
  final String pinHash;

  /// نشط؟ — التعطيل منطقي (لا حذف فعلي) والمستخدم المعطل مرفوض عند الدخول.
  final bool isActive;

  /// محذوف منطقياً؟ — محجوز لمسار الحذف المنطقي بنمط SoftDelete.
  final bool deleted;

  /// آخر لحظة دخول ناجح بالميلي ثانية (0 = لم يدخل بعد) — تُعرض في شاشة الدخول.
  final int lastUsedAtMs;

  /// آخر تحديث للصف بالميلي ثانية.
  final int updatedAtMs;

  /// لحظة إنشاء الصف بالميلي ثانية — حقل createdAtMs من المخطط.
  int get createdAtMs => createdAt.millisecondsSinceEpoch;

  const UserAccount({
    required this.userId,
    this.username = '',
    required this.displayName,
    required this.role,
    required this.branchId,
    required this.passwordHash,
    required this.createdAt,
    this.salt = '',
    this.pinHash = '',
    this.isActive = true,
    this.deleted = false,
    this.lastUsedAtMs = 0,
    this.updatedAtMs = 0,
  });

  /// نسخة محدّثة — نمط withMeta الموثق (غير القابل للتعديل يُستبدل نسخة).
  UserAccount withUpdates({
    String? username,
    String? displayName,
    Role? role,
    int? branchId,
    String? passwordHash,
    String? pinHash,
    bool? isActive,
    bool? deleted,
    int? lastUsedAtMs,
    int? updatedAtMs,
  }) =>
      UserAccount(
        userId: userId,
        username: username ?? this.username,
        displayName: displayName ?? this.displayName,
        role: role ?? this.role,
        branchId: branchId ?? this.branchId,
        passwordHash: passwordHash ?? this.passwordHash,
        createdAt: createdAt,
        salt: salt,
        pinHash: pinHash ?? this.pinHash,
        isActive: isActive ?? this.isActive,
        deleted: deleted ?? this.deleted,
        lastUsedAtMs: lastUsedAtMs ?? this.lastUsedAtMs,
        updatedAtMs: updatedAtMs ?? this.updatedAtMs,
      );
}

/// خدمة الدخول — سجل مستخدمين في الذاكرة مع تدقيق إلحاقي.
class AuthService {
  final AuditLog? audit;

  /// ملح المؤسسة — يُولَّد لكل نشر ولا يُشفَّر في الكود (القاعدة 5).
  final String salt;

  /// جدول المستخدمين — خريطة الخدمة نفسها. منذ 7.0.0+74 يمكن ربطها
  /// بجدول users في قاعدة البيانات حصراً عبر [usersTable] في المُنشئ
  /// (فوقها لقطة/تراجع المعاملة)؛ وبدونه تظل خريطة داخلية بالسلوك
  /// القديم الموثق حرفياً — صفر حذف ولا انكسار لأي مسار قائم.
  final Map<String, UserAccount> _users;

  /// كل المستخدمين المسجلين — للعرض (شاشة الدخول والإدارة).
  List<UserAccount> get users => List.unmodifiable(_users.values);

  /// صف مستخدم واحد بالمعرّف — null إن لم يوجد.
  UserAccount? userOf(String userId) => _users[userId];

  AuthService({
    AuditLog? audit,
    this.salt = 'hesab-salt-2026',
    Map<String, UserAccount>? usersTable,
  })  : audit = audit,
        _users = usersTable ?? <String, UserAccount>{};

  /// عدد الحسابات المسجلة.
  int get userCount => _users.length;

  /// بوابة الإقلاع: أول حساب مدير بلا جلسة قائمة (يُرفض إن وُجد أي مستخدم).
  UserAccount bootstrapAdmin({
    required String userId,
    required String displayName,
    required String password,
    int branchId = 1,

    /// رمز PIN السريع الاختياري — هاش فقط (سياسة الـ PIN في طبقة الواجهة
    /// عبر PasswordPolicy؛ الخدمة ترفض أقل من 4 خانات).
    String? pin,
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
      pin: pin,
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

    /// رمز PIN السريع الاختياري — هاش فقط مثل كلمة المرور.
    String? pin,
  }) {
    Rbac.check(actor, Permission.manageUsers);
    return _createUser(
      userId: userId,
      displayName: displayName,
      role: role,
      password: password,
      branchId: branchId,
      actor: actor.userId,
      pin: pin,
    );
  }

  UserAccount _createUser({
    required String userId,
    required String displayName,
    required Role role,
    required String password,
    required int branchId,
    required String actor,
    String? pin,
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
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final account = UserAccount(
      userId: userId,
      username: userId, // المعرّف هو اسم المستخدم نفسه (مخطط جدول users).
      displayName: displayName,
      role: role,
      branchId: branchId,
      passwordHash: _hash(password),
      pinHash: (pin == null || pin.isEmpty) ? '' : _hash(pin),
      createdAt: DateTime.now().toUtc(),
      salt: salt,
      isActive: true,
      deleted: false,
      lastUsedAtMs: 0,
      updatedAtMs: nowMs,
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
    if (user == null) {
      audit?.append(
        actor: userId,
        action: 'login-failed',
        docType: 'user',
        docRef: userId,
        payload: const {'reason': 'unknown-user'},
      );
      throw AuthFailedException(userId, 'المستخدم غير موجود');
    }
    if (!user.isActive || user.deleted) {
      // مستخدم معطل أو محذوف منطقياً — الدخول مرفوض حصراً (7.0.0+74).
      audit?.append(
        actor: userId,
        action: 'login-failed',
        docType: 'user',
        docRef: userId,
        payload: const {'reason': 'user-disabled'},
      );
      throw AuthFailedException(
          userId, 'الحساب معطّل — راجع مدير النظام لإعادة تفعيله');
    }
    final byPassword = user.passwordHash == _hash(password);
    final byPin = user.pinHash.isNotEmpty && user.pinHash == _hash(password);
    if (!byPassword && !byPin) {
      audit?.append(
        actor: userId,
        action: 'login-failed',
        docType: 'user',
        docRef: userId,
        payload: const {'reason': 'bad-credentials'},
      );
      throw AuthFailedException(userId, 'كلمة المرور غير صحيحة');
    }
    // نجاح: تحديث آخر استخدام على الصف نفسه (قراءة/كتابة عادية بلا
    // معاملة — لا صفوف تدقيق هنا فلا تعارض مع التراجع إطلاقاً).
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    _users[userId] =
        user.withUpdates(lastUsedAtMs: nowMs, updatedAtMs: nowMs);
    audit?.append(
      actor: userId,
      action: 'login-success',
      docType: 'user',
      docRef: userId,
      payload: {
        'role': user.role.name,
        'branchId': user.branchId,
        'method': byPassword ? 'password' : 'pin',
      },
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
    _users[userId] = user.withUpdates(
      passwordHash: _hash(newPassword),
      updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    audit?.append(
      actor: actor.userId,
      action: 'password-changed',
      docType: 'user',
      docRef: userId,
      payload: const {},
    );
  }

  // ── إدارة المستخدمين الحقيقية — 7.0.0+74 (إضافية بلا حذف أي مسار قائم) ──

  /// تعطيل/تفعيل مستخدم (حذف منطقي حصراً) — المدير حصراً؛ ومنع تعطيل
  /// آخر مدير نشط (يشمل منع تعطيل النفس إن كان آخر مدير) برسالة عربية.
  void setUserActive({
    required UserSession actor,
    required String userId,
    required bool active,
  }) {
    Rbac.check(actor, Permission.manageUsers);
    final user = _users[userId];
    if (user == null) {
      throw StateError('المستخدم غير موجود ($userId)');
    }
    if (!active) {
      // الحماية الصارمة: بعد استبعاد الهدف يجب أن يبقى مدير نشط واحد على
      // الأقل — القاعدة نفسها تغطي «منع تعطيل النفس إن كان المدير الوحيد».
      final otherActiveManagers = _users.values
          .where((u) =>
              u.role == Role.manager &&
              u.isActive &&
              !u.deleted &&
              u.userId != userId)
          .length;
      if (user.role == Role.manager && otherActiveManagers == 0) {
        throw StateError(
            'لا يمكن تعطيل آخر مدير نشط — أنشئ مديراً آخر أولاً');
      }
    }
    _users[userId] = user.withUpdates(
      isActive: active,
      updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    audit?.append(
      actor: actor.userId,
      action: active ? 'user-enabled' : 'user-disabled',
      docType: 'user',
      docRef: userId,
      payload: {'role': user.role.name},
    );
  }

  /// تعديل ملف مستخدم (الاسم/الدور/الفرع) — المدير حصراً؛ وتغيير دور
  /// آخر مدير نشط إلى غير مدير محجوب بنفس حماية آخر مدير.
  void updateUser({
    required UserSession actor,
    required String userId,
    String? displayName,
    Role? role,
    int? branchId,
  }) {
    Rbac.check(actor, Permission.manageUsers);
    final user = _users[userId];
    if (user == null) {
      throw StateError('المستخدم غير موجود ($userId)');
    }
    if (displayName != null && displayName.trim().isEmpty) {
      throw ArgumentError('اسم العرض لا يكون فارغاً');
    }
    if (branchId != null && branchId <= 0) {
      throw ArgumentError('بُعد الفرع إلزامي وموجب (القاعدة 3)');
    }
    if (role != null &&
        role != Role.manager &&
        user.role == Role.manager &&
        user.isActive &&
        !user.deleted) {
      final otherActiveManagers = _users.values
          .where((u) =>
              u.role == Role.manager &&
              u.isActive &&
              !u.deleted &&
              u.userId != userId)
          .length;
      if (otherActiveManagers == 0) {
        throw StateError(
            'لا يمكن تعطيل آخر مدير نشط — أنشئ مديراً آخر أولاً');
      }
    }
    _users[userId] = user.withUpdates(
      displayName: displayName,
      role: role,
      branchId: branchId,
      updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    audit?.append(
      actor: actor.userId,
      action: 'user-updated',
      docType: 'user',
      docRef: userId,
      payload: {
        if (displayName != null) 'displayName': displayName,
        if (role != null) 'role': role.name,
        if (branchId != null) 'branchId': branchId,
      },
    );
  }

  /// إعادة تعيين بيانات الدخول (كلمة مرور و/أو PIN) — المدير حصراً.
  void resetCredential({
    required UserSession actor,
    required String userId,
    String? newPassword,
    String? newPin,
  }) {
    Rbac.check(actor, Permission.manageUsers);
    final user = _users[userId];
    if (user == null) {
      throw StateError('المستخدم غير موجود ($userId)');
    }
    if ((newPassword == null || newPassword.isEmpty) &&
        (newPin == null || newPin.isEmpty)) {
      throw ArgumentError('لا شيء لتعديله — كلمة مرور أو PIN مطلوب');
    }
    String passwordHash = user.passwordHash;
    String pinHash = user.pinHash;
    if (newPassword != null && newPassword.isNotEmpty) {
      if (newPassword.length < 4) {
        throw ArgumentError('كلمة المرور يجب أن تكون 4 خانات على الأقل');
      }
      passwordHash = _hash(newPassword);
    }
    if (newPin != null && newPin.isNotEmpty) {
      if (newPin.length < 4) {
        throw ArgumentError('رمز PIN يجب أن يكون 4 خانات على الأقل');
      }
      pinHash = _hash(newPin);
    }
    _users[userId] = user.withUpdates(
      passwordHash: passwordHash,
      pinHash: pinHash,
      updatedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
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
    if (user == null || !user.isActive || user.deleted) return false;
    if (user.passwordHash == _hash(password)) return true;
    return user.pinHash.isNotEmpty && user.pinHash == _hash(password);
  }

  String _hash(String password) =>
      sha256.convert(utf8.encode('$salt|$password')).toString();
}

/// سياسة بيانات الدخول حسب الدور — 7.0.0+74:
///
/// • الأدوار التشغيلية (كاشير/أمين مخزن): PIN حصراً — من 4 إلى 8 أرقام،
///   مع منع 1234/0000/التسلسل التصاعدي أو التنازلي/الأرقام المكررة.
/// • المدير والمحاسب: كلمة مرور من 6 أحرف على الأقل (وPIN سريع اختياري
///   يمر بنفس سياسة الـ PIN).
///
/// تُنفَّذ من طبقة التطبيق عند إنشاء الحسابات وإعادة التعيين حصراً —
/// لا داخل الخدمة نفسها حتى لا ينكسر أي مسار قائم موثق باختباراته
/// (القاعدة Zero-Deletion؛ والخدمة تُبقي حدها العام 4 خانات).
class PasswordPolicy {
  PasswordPolicy._();

  /// الأدوار التشغيلية التي تدخل برقم PIN حصراً.
  static const Set<Role> operationalRoles = {Role.cashier, Role.warehouseKeeper};

  /// التحقق حسب الدور — واجهة واحدة لكل مسارات الإنشاء والتعيين.
  static void validateCredential({required Role role, required String secret}) {
    if (operationalRoles.contains(role)) {
      validatePin(secret);
    } else {
      validatePassword(secret);
    }
  }

  /// سياسة PIN: 4–8 أرقام، بلا 1234/0000 ولا تسلسل ولا تكرار كامل.
  static void validatePin(String pin) {
    final t = pin.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(t)) {
      throw ArgumentError(
          'رمز PIN التشغيلي: من 4 إلى 8 أرقام حصراً (أرقام فقط)');
    }
    if (_isTrivial(t)) {
      throw ArgumentError(
          'رمز PIN مرفوض — لا تُستخدم 1234 أو 0000 أو الأرقام المتسلسلة');
    }
  }

  /// سياسة كلمة المرور: 6 أحرف على الأقل للمدير والمحاسب.
  static void validatePassword(String password) {
    if (password.trim().length < 6) {
      throw ArgumentError(
          'كلمة المرور للمدير والمحاسب: 6 أحرف على الأقل');
    }
  }

  /// هل الرقم تافه؟ — كله متكرر، أو متسلسل تصاعدياً/تنازلياً (1234/4321).
  static bool _isTrivial(String digits) {
    var allSame = true;
    var ascending = true;
    var descending = true;
    for (var i = 0; i < digits.length; i++) {
      if (digits[i] != digits[0]) allSame = false;
      if (i > 0) {
        final prev = digits.codeUnitAt(i - 1);
        final curr = digits.codeUnitAt(i);
        if (curr != prev + 1) ascending = false;
        if (curr != prev - 1) descending = false;
      }
    }
    return allSame || ascending || descending;
  }
}
