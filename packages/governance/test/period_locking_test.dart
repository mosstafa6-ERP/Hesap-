// قفل الفترات المالية — بما فيها سلوك fail-open الموثق (ق7).
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  test('فترة مقفلة → رفض الكتابة', () {
    final p = PeriodLockingService();
    p.closePeriod('2026-12');
    expect(
      () => p.assertEditable(DateTime.utc(2026, 12, 6)),
      throwsA(isA<PeriodClosedException>()),
    );
    expect(p.isClosed(DateTime.utc(2026, 12, 1)), isTrue);
  });

  test('فترة مفتوحة تسمح', () {
    final p = PeriodLockingService();
    p.closePeriod('2026-11');
    expect(() => p.assertEditable(DateTime.utc(2026, 12, 6)), returnsNormally);
  });

  test('fail-open الموثق: تاريخ خارج كل الفترات مقبول افتراضياً (ق7)', () {
    final p = PeriodLockingService(); // لا فترات مسجلة أصلاً
    expect(() => p.assertEditable(DateTime.utc(2026, 12, 6)), returnsNormally);
    // توثيق القرار المطلوب: تحويل fail-open إلى fail-closed بقرار المالك.
  });

  test('إعادة فتح فترة مقفلة', () {
    final p = PeriodLockingService();
    p.closePeriod('2026-12');
    p.openPeriod('2026-12');
    expect(() => p.assertEditable(DateTime.utc(2026, 12, 6)), returnsNormally);
  });
}
