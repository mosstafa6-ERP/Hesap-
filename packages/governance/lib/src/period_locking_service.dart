/// قفل الفترات المالية — assertEditable.
///
/// ⚠️ ملاحظة موثقة (ق7 من حزمة الاستئناف): التواريخ خارج كل الفترات المسجلة
/// مقبولة افتراضياً (fail-open) — سلوك سابق موثق، وتحويله إلى fail-closed
/// يحتاج قراراً صريحاً من مالك المنتج ولا يُغير هنا دون بطاقة.
library;

class PeriodClosedException implements Exception {
  final String period;

  PeriodClosedException(this.period);

  @override
  String toString() =>
      'PeriodClosedException: الفترة المالية «$period» مقفلة — لا كتابة عليها';
}

class PeriodLockingService {
  final Set<String> _closedPeriods = <String>{};

  /// الفترة بصيغة YYYY-MM.
  static String periodOf(DateTime at) =>
      '${at.year.toString().padLeft(4, '0')}-${at.month.toString().padLeft(2, '0')}';

  void closePeriod(String yearMonth) => _closedPeriods.add(yearMonth);

  void openPeriod(String yearMonth) => _closedPeriods.remove(yearMonth);

  bool isClosed(DateTime at) => _closedPeriods.contains(periodOf(at));

  Set<String> get closedPeriods => Set.unmodifiable(_closedPeriods);

  /// يفرض قابلية التعديل: التاريخ داخل فترة مقفلة → رفض.
  /// التاريخ خارج كل الفترات المسجلة → مقبول (fail-open الموثق أعلاه).
  void assertEditable(DateTime at) {
    final p = periodOf(at);
    if (_closedPeriods.contains(p)) {
      throw PeriodClosedException(p);
    }
  }
}
