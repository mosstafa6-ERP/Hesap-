import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  final periods = <FiscalPeriod>[
    FiscalPeriod(
      id: 1,
      name: 'Q1-2026',
      startDate: DateTime.utc(2026, 1, 1),
      endDate: DateTime.utc(2026, 4, 1),
      status: PeriodStatus.closed,
    ),
    FiscalPeriod(
      id: 2,
      name: 'Q2-2026',
      startDate: DateTime.utc(2026, 4, 1),
      endDate: DateTime.utc(2026, 7, 1),
      status: PeriodStatus.open,
    ),
    FiscalPeriod(
      id: 3,
      name: 'Q3-2026',
      startDate: DateTime.utc(2026, 7, 1),
      endDate: DateTime.utc(2026, 10, 1),
      status: PeriodStatus.locked,
    ),
  ];

  UserSession manager() => const UserSession(
        userId: 1,
        role: Role.manager,
        deviceId: 'd',
        shiftId: 1,
        branchId: 1,
      );
  UserSession accountant() => const UserSession(
        userId: 4,
        role: Role.accountant,
        deviceId: 'd',
        shiftId: 1,
        branchId: 1,
      );
  UserSession cashier() => const UserSession(
        userId: 8,
        role: Role.cashier,
        deviceId: 'd',
        shiftId: 1,
        branchId: 1,
      );

  group('PeriodLockingService.assertEditable', () {
    test('تاريخ في فترة مفتوحة — مسموح', () {
      expect(
        () => PeriodLockingService.assertEditable(
          date: DateTime.utc(2026, 5, 15),
          periods: periods,
          session: cashier(),
          operation: 'createInvoice',
        ),
        returnsNormally,
      );
    });

    test('تاريخ في فترة مقفلة (closed) — يُرفض', () {
      expect(
        () => PeriodLockingService.assertEditable(
          date: DateTime.utc(2026, 2, 10),
          periods: periods,
          session: accountant(),
          operation: 'createInvoice',
        ),
        throwsA(isA<ClosedPeriodException>()),
      );
    });

    test('تاريخ في فترة مقفلة (locked) — يُرفض', () {
      expect(
        () => PeriodLockingService.assertEditable(
          date: DateTime.utc(2026, 8, 20),
          periods: periods,
          session: accountant(),
          operation: 'createInvoice',
        ),
        throwsA(isA<ClosedPeriodException>()),
      );
    });

    test('حتى المدير لا ينشئ فاتورة عادية في فترة مقفلة — يُرفض', () {
      expect(
        () => PeriodLockingService.assertEditable(
          date: DateTime.utc(2026, 2, 10),
          periods: periods,
          session: manager(),
          operation: 'createInvoice',
        ),
        throwsA(isA<ClosedPeriodException>()),
      );
    });

    test('المدير يُنشئ قيد تسوية في فترة مقفلة — مسموح', () {
      expect(
        () => PeriodLockingService.assertEditable(
          date: DateTime.utc(2026, 2, 10),
          periods: periods,
          session: manager(),
          isSettlementEntry: true,
          operation: 'postSettlement',
        ),
        returnsNormally,
      );
    });

    test('المحاسب لا يُنشئ قيد تسوية في فترة مقفلة — AccessDenied', () {
      expect(
        () => PeriodLockingService.assertEditable(
          date: DateTime.utc(2026, 2, 10),
          periods: periods,
          session: accountant(),
          isSettlementEntry: true,
          operation: 'postSettlement',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('تاريخ خارج كل الفترات — مسموح', () {
      expect(
        () => PeriodLockingService.assertEditable(
          date: DateTime.utc(2025, 6, 1),
          periods: periods,
          session: cashier(),
          operation: 'createInvoice',
        ),
        returnsNormally,
      );
    });
  });

  group('PeriodLockingService.isEditable (لين)', () {
    test('فترة مفتوحة → true', () {
      expect(
        PeriodLockingService.isEditable(DateTime.utc(2026, 5, 1), periods),
        isTrue,
      );
    });
    test('فترة مقفلة → false', () {
      expect(
        PeriodLockingService.isEditable(DateTime.utc(2026, 2, 1), periods),
        isFalse,
      );
    });
  });

  group('PeriodLockingService.closePeriod', () {
    test('المدير يغلق فترة', () {
      final open = FiscalPeriod(
        id: 5,
        name: 'Q4-2026',
        startDate: DateTime.utc(2026, 10, 1),
        endDate: DateTime.utc(2027, 1, 1),
        status: PeriodStatus.open,
      );
      final closed = PeriodLockingService.closePeriod(open, manager());
      expect(closed.status, PeriodStatus.closed);
    });

    test('المحاسب لا يغلق فترة — AccessDenied', () {
      final open = FiscalPeriod(
        id: 5,
        name: 'Q4-2026',
        startDate: DateTime.utc(2026, 10, 1),
        endDate: DateTime.utc(2027, 1, 1),
        status: PeriodStatus.open,
      );
      expect(
        () => PeriodLockingService.closePeriod(open, accountant()),
        throwsA(isA<AccessDeniedException>()),
      );
    });
  });
}
