import 'data_class.dart';
import 'sovereignty_exceptions.dart';

/// **سجل الموافقات على مزامنة البيانات — ميثاق الحوكمة 2026.**
///
/// الميثاق: «المزامنة السحابية اختيارية Opt-in، ولا إرسال بيانات حساسة
/// دون موافقة». هذا السجل يتتبّع موافقة المستخدم لكل فئة بيانات:
///  - الموافقة **قابلة للإبطال** (revoke) في أي وقت.
///  - كل منحة/إبطال يُسجَّل بتوقيت (timestamp) للمراجعة.
///  - الفئة `restricted` لا يمكن منح موافقة عليها — ممنوعة قاطعاً.
///
/// التطبيق يُ persist هذا السجل في `flutter_secure_storage` (لا في الكود).
/// هنا نُوفّر منطق التحقق فقط فوق واجهة تخزين مجردة.
class ConsentRegistry {
  ConsentRegistry({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  /// الموافقات الحالية: فئة → توقيت المنحة (أو null إن لم تُمنح).
  final Map<DataClass, DateTime?> _granted = {};

  /// منح موافقة على فئة — يُرجع توقيت المنحة.
  ///
  /// إن كانت الفئة `restricted` يُرمى [ArgumentError] — لا موافقة على المقيد.
  DateTime grant(DataClass cls) {
    if (cls == DataClass.restricted) {
      throw ArgumentError(
        'لا يمكن منح موافقة على فئة restricted — البيانات المقيدة '
        'لا تُصدَّر مهما كانت الموافقة (ميثاق الحوكمة).',
      );
    }
    final at = _now();
    _granted[cls] = at;
    return at;
  }

  /// إبطال موافقة على فئة. يُرمي [ConsentNotGrantedException] إن لم تكن ممنوحة.
  DateTime revoke(DataClass cls) {
    if (!_granted.containsKey(cls) || _granted[cls] == null) {
      throw ConsentNotGrantedException(cls.labelAr);
    }
    final revokedAt = _now();
    _granted[cls] = null;
    return revokedAt;
  }

  /// هل الموافقة على فئة ممنوحة حالياً؟
  bool isGranted(DataClass cls) {
    final at = _granted[cls];
    return at != null;
  }

  /// منح/إبطال جماعي لفئات متعددة دفعة (للإعداد الأولي).
  void grantAll(Iterable<DataClass> classes) {
    for (final c in classes) {
      if (c != DataClass.restricted) grant(c);
    }
  }

  /// إبطال كل الموافقات (مثلاً عند تسجيل الخروج).
  void revokeAll() {
    for (final key in _granted.keys.toList()) {
      _granted[key] = null;
    }
  }

  /// عدد الفئات التي عليها موافقة حالية.
  int get grantedCount =>
      _granted.values.where((v) => v != null).length;

  /// لقطة الفئات الممنوحة حالياً.
  Set<DataClass> get currentlyGranted =>
      _granted.entries.where((e) => e.value != null).map((e) => e.key).toSet();
}
