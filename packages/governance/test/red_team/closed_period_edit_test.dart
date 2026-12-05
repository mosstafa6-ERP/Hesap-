// ===================================================================
// اختبار هجومي (Red Team) #2 — تعديل/إنشاء في فترة مقفلة
// الهجوم: محاسب يحاول إنشاء فاتورة بتاريخ داخل فترة مالية مقفلة
//         (لتلاعب بالأرقام بعد إقفال التقرير).
// التوقع: تُرفض بـ ClosedPeriodException.
// النتيجة: ✅ مرفوض
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  final periods = <FiscalPeriod>[
    FiscalPeriod(
      id: 1,
      name: 'Q1-2026-CLOSED',
      startDate: DateTime.utc(2026, 1, 1),
      endDate: DateTime.utc(2026, 4, 1),
      status: PeriodStatus.closed,
    ),
  ];

  // جلسة محاسب مشروعية.
  const accountant = UserSession(
    userId: 4,
    role: Role.accountant,
    deviceId: 'dev-acc',
    shiftId: 1,
    branchId: 1,
  );

  test('هجوم: محاسب ينشئ فاتورة بتاريخ في فترة مقفلة → مرفوض', () {
    expect(
      () => PeriodLockingService.assertEditable(
        date: DateTime.utc(2026, 3, 15), // داخل Q1 المقفلة
        periods: periods,
        session: accountant,
        operation: 'createInvoice',
      ),
      throwsA(isA<ClosedPeriodException>()),
      reason: 'لا فاتورة في فترة مقفلة — الفحص في بداية الدالة.',
    );
  });

  test('هجوم: حتى المدير ينشئ فاتورة عادية في فترة مقفلة → مرفوض', () {
    const manager = UserSession(
      userId: 1,
      role: Role.manager,
      deviceId: 'dev-mgr',
      shiftId: 1,
      branchId: 1,
    );
    expect(
      () => PeriodLockingService.assertEditable(
        date: DateTime.utc(2026, 3, 15),
        periods: periods,
        session: manager,
        operation: 'createInvoice',
      ),
      throwsA(isA<ClosedPeriodException>()),
      reason: 'قفل الفترة قاطع لكل العمليات العادية حتى للمدير.',
    );
  });

  test('هجوم: محاسب يدّعي قيد تسوية في فترة مقفلة → مرفوض', () {
    // المحاسب يحاول استغلال استثناء «قيد تسوية» لكنه ليس مديراً.
    expect(
      () => PeriodLockingService.assertEditable(
        date: DateTime.utc(2026, 3, 15),
        periods: periods,
        session: accountant,
        isSettlementEntry: true,
        operation: 'postSettlement',
      ),
      throwsA(isA<AccessDeniedException>()),
      reason: 'قيد التسوية في فترة مقفلة مدير فقط.',
    );
  });
}
