/// حارس محاولات الدخول — العدّ والقفل الأُسّي على نفس الجهاز (7.0.0+74).
///
/// بعد 5 أخطاء متتالية على نفس الجهاز يُقفل مسار الدخول مؤقتاً بقفل
/// أُسّي يتضاعف مع كل جولة: 30 ثانية، ثم 60، ثم 120… — والنجاح يصفّر
/// العدّ. الحالة تُحفظ في التخزين الآمن نفسه فلا تُفرَّغ بإعادة تشغيل
/// التطبيق (على نفس الجهاز كما تتطلب المهمة).
library;

import 'session_store.dart';

/// حارس المحاولات — عدّاد أخطاء متتالية + لحظة نهاية القفل الحالية.
class LoginAttemptGuard {
  /// أخطاء متتالية مسموحة قبل أول قفل.
  static const int maxConsecutiveFailures = 5;

  /// أساس القفل بالثواني — يتضاعف أُسّياً مع كل جولة (30، 60، 120…).
  static const int baseLockSeconds = 30;

  LoginAttemptGuard({this.persistence});

  /// مخزن الحالة على الجهاز — null يعني ذاكرة الجلسة الحالية فقط.
  final SecureKv? persistence;

  int _failures = 0;
  int _lockRound = 0;
  DateTime? _lockedUntil;
  bool _restored = false;

  /// عدد الأخطاء المتتالية الحالية — يظهر في رسائل الرفض.
  int get consecutiveFailures => _failures;

  /// المحاولات الباقية قبل أول قفل — 0 عند القفل النشط.
  int get remainingBeforeLock =>
      _failures >= maxConsecutiveFailures ? 0 : maxConsecutiveFailures - _failures;

  /// هل القفل نشط الآن؟
  bool get isLocked {
    final until = _lockedUntil;
    if (until == null) return false;
    if (DateTime.now().isBefore(until)) return true;
    // انتهى القفل: العدّ يبدأ من جديد والجولة تبقى للتضاعف القادم.
    _lockedUntil = null;
    _failures = 0;
    return false;
  }

  /// الثواني الباقية حتى نهاية القفل — 0 إن لم يكن مقفلاً.
  int get remainingLockSeconds {
    final until = _lockedUntil;
    if (until == null) return 0;
    final left = until.difference(DateTime.now()).inSeconds;
    return left < 0 ? 0 : left;
  }

  /// استعادة الحالة المحفوظة من التخزين الآمن — مرة واحدة في الإقلاع.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final kv = persistence;
    if (kv == null) return;
    final raw = await kv.read(SessionStore.kGuardKey);
    if (raw == null) return;
    final decoded = GuardKvState.decode(raw);
    if (decoded == null) return;
    _failures = decoded.$1;
    final untilMs = decoded.$2;
    _lockedUntil =
        untilMs > 0 ? DateTime.fromMillisecondsSinceEpoch(untilMs) : null;
    if (_failures >= maxConsecutiveFailures && _lockedUntil == null) {
      // حالة محفوظة وصلت لحد الأخطاء دون قفل (عملية قُطعت) — اقفل الآن.
      await recordFailure();
    }
  }

  /// تسجيل فشل دخول — يزيد العدّ ويُشعل القفل عند الحد الأقصى.
  Future<void> recordFailure() async {
    _failures++;
    if (_failures >= maxConsecutiveFailures) {
      _lockRound++;
      final seconds = baseLockSeconds * (1 << (_lockRound - 1));
      _lockedUntil = DateTime.now().add(Duration(seconds: seconds));
      _failures = 0;
    }
    await _persist();
  }

  /// نجاح دخول — تصفير العدّ والقفل (الجولة تبقى للتضاعف القادم فقط
  /// بعد سلسلة أخطاء جديدة كاملة).
  Future<void> reset() async {
    _failures = 0;
    _lockedUntil = null;
    await _persist();
  }

  Future<void> _persist() async {
    final kv = persistence;
    if (kv == null) return;
    await kv.write(
      SessionStore.kGuardKey,
      GuardKvState.encode(
        _failures,
        _lockedUntil?.millisecondsSinceEpoch ?? 0,
      ),
    );
  }
}
