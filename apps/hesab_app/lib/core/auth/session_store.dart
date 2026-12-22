/// مخزن الجلسة المحفوظة — التخزين الآمن على الجهاز (7.0.0+74).
///
/// **موافقة مالك 2026-12-23**: حزمة flutter_secure_storage هي التخزين
/// الآمن المعتمد لحفظ جلسة الدخول على الجهاز (النص صرّح بها حرفياً في
/// مهمة 7.0.0+74) — ومضمونها في TrustedPackages بنفس القرار. لا تُكتب
/// فيه أبداً كلمة مرور أو PIN أو أي سر: معرّف المستخدم فقط لحالة الجلسة.
///
/// الواجهة [SecureKv] تفصل المخزن عن الاستعمال: الذاكرة [MemoryKv]
/// للاختبارات والبيئات بلا منصة، والتخزين الآمن [SecureStorageKv]
/// للجهاز الحقيقي — وكل نداءاته مغلفة فلا تُسقط الواجهة أبداً.
library;

import 'dart:io' show Platform;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// واجهة القيم الآمنة — قراءة/كتابة/مسح نصي بمفتاح.
abstract class SecureKv {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// مخزن ذاكرة — للاختبارات والمسارات بلا منصة (سلوك حتمي ومحصور).
class MemoryKv implements SecureKv {
  final Map<String, String> _map = <String, String>{};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async {
    _map[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _map.remove(key);
  }
}

/// المخزن الآمن الحقيقي فوق flutter_secure_storage — كل نداء مغلف:
/// أي فشل منصة يعود فارغاً/يتجاهل حصراً فلا يُسقط الإقلاع ولا الدخول.
class SecureStorageKv implements SecureKv {
  SecureStorageKv([FlutterSecureStorage? storage])
      : _storage = storage ?? FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      // الفشل الصامت مقصود: الجلسة المحفوظة تحسين لا شرط — غيابها
      // يعيد شاشة الدخول في الإقلاع القادم ولا يعطل أي شيء.
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // نفس المنطق — لا استثناءات تصل الواجهة من مسار الحفظ أبداً.
    }
  }
}

/// المخزن الافتراضي للجلسة: ذاكرة حصراً داخل إطار الاختبار (FLUTTER_TEST)
/// والتخزين الآمن الحقيقي على الجهاز — نفس القاعدة الموثقة في التشخيص.
SecureKv defaultSecureKv() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return MemoryKv();
  }
  return SecureStorageKv();
}

/// نقاط الجلسة المحفوظة — معرف المستخدم وحالة حارس المحاولات.
class SessionStore {
  SessionStore._();

  /// مفتاح معرف المستخدم للجلسة المحفوظة.
  static const String kUserIdKey = 'hesab.session.userId';

  /// مفتاح حالة حارس محاولات الدخول (العدّ لحظة القفل الأُسّي).
  static const String kGuardKey = 'hesab.auth.guard';

  /// قراءة معرف المستخدم المحفوظ — null إن لا جلسة.
  static Future<String?> loadUserId(SecureKv kv) => kv.read(kUserIdKey);

  /// حفظ معرف المستخدم بعد دخول ناجح.
  static Future<void> saveUserId(SecureKv kv, String userId) =>
      kv.write(kUserIdKey, userId);

  /// مسح الجلسة وحارس المحاولات معاً — مسار تسجيل الخروج.
  static Future<void> clear(SecureKv kv) async {
    await kv.delete(kUserIdKey);
    await kv.delete(kGuardKey);
  }
}

/// حالة حارس المحاولات المُخزّنة — ترميز نصي مضغوط: «عدد|لحظة القفل».
class GuardKvState {
  GuardKvState._();

  static String encode(int failures, int lockedUntilMs) =>
      '$failures|$lockedUntilMs';

  /// (عدد المحاولات، لحظة نهاية القفل بالميلي ثانية) — null للترميز الفاسد.
  static (int, int)? decode(String raw) {
    final parts = raw.split('|');
    if (parts.length != 2) return null;
    final failures = int.tryParse(parts[0]);
    final lockedUntilMs = int.tryParse(parts[1]);
    if (failures == null || lockedUntilMs == null) return null;
    return (failures, lockedUntilMs);
  }
}
