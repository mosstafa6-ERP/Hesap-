/// الميزة 13 — الموارد البشرية (بطاقة T15): موظفون، حضور، إجازات، سلف من
/// الصندوق على حساب الموظف، ومسيوب أجور تلقائي بقيد متوازن.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('تسجيل موظف بترقيم EMP-000001 مع حجب الكاشير عن إدارة HR', () {
    final h = Harness()..seedRegisters();
    final employee = h.db.run('emp', (db) {
      return h.hr.createEmployee(
        session: h.manager,
        name: 'أحمد المحاسب',
        position: 'محاسب',
        baseSalaryMinor: 3000000,
        currency: 'SYP',
        at: Harness.t,
      );
    });
    expect(employee.id, 'EMP-000001');
    expect(employee.baseSalaryMinor, 3000000);
    expect(employee.advanceAccount, 'employee-advance-EMP-000001');
    // الأجر اليومي: 3000000 ÷ 30 = 100000 بالضبط.
    expect(employee.dailyRateMinor, 100000);
    // الكاشير محجوب (manageHr للمدير والمحاسب حصراً).
    expect(
      () => h.db.run('rbac', (db) {
        h.hr.createEmployee(
          session: h.cashier,
          name: 'ممنوع',
          position: 'كاشير',
          baseSalaryMinor: 100000,
          currency: 'SYP',
          at: Harness.t,
        );
      }),
      throwsA(isA<PermissionDeniedException>()),
    );
    // الراتب الصفري أو السالب يرفض.
    expect(
      () => h.db.run('zero-salary', (db) {
        h.hr.createEmployee(
          session: h.manager,
          name: 'بلا راتب',
          position: 'متدرب',
          baseSalaryMinor: 0,
          currency: 'SYP',
          at: Harness.t,
        );
      }),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('الحضور: تسجيل يوم واحد بدقائق صحيحة ورفض التكرار والخروج قبل الدخول', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.hr.createEmployee(
        session: h.manager,
        name: 'أمين الصندوق',
        position: 'كاشير',
        baseSalaryMinor: 1500000,
        currency: 'SYP',
        at: Harness.t,
      );
    });
    final record = h.db.run('att', (db) {
      return h.hr.recordAttendance(
        session: h.accountant,
        employeeId: 'EMP-000001',
        day: DateTime.utc(2026, 12, 14),
        checkInMinutes: 540,
        checkOutMinutes: 1020,
        at: Harness.t,
      );
    });
    expect(record.workedMinutes, 480);
    expect(h.db.attendance.length, 1);
    // تكرار نفس اليوم يرفض.
    expect(
      () => h.db.run('att-dup', (db) {
        h.hr.recordAttendance(
          session: h.accountant,
          employeeId: 'EMP-000001',
          day: DateTime.utc(2026, 12, 14),
          checkInMinutes: 600,
          checkOutMinutes: 900,
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('مسجّل مسبقاً'))),
    );
    // الخروج قبل الدخول يرفض.
    expect(
      () => h.db.run('att-bad', (db) {
        h.hr.recordAttendance(
          session: h.accountant,
          employeeId: 'EMP-000001',
          day: DateTime.utc(2026, 12, 15),
          checkInMinutes: 600,
          checkOutMinutes: 500,
          at: Harness.t,
        );
      }),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('السلفة من الصندوق: خفض الرصيد وقيد مدين حساب الموظف ورفض التجاوز', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.hr.createEmployee(
        session: h.manager,
        name: 'موظف السلف',
        position: 'بائع',
        baseSalaryMinor: 2000000,
        currency: 'SYP',
        at: Harness.t,
      );
    });
    final before = h.db.cashRegisters['R-SYP']!.balanceMinor;
    h.db.run('adv', (db) {
      h.hr.giveAdvance(
        session: h.accountant,
        employeeId: 'EMP-000001',
        registerId: 'R-SYP',
        amountMinor: 1500000,
        memo: 'سلفة ظرفية',
        at: Harness.t,
      );
    });
    // الصندوق خفض بمقدار السلفة.
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, before - 1500000);
    // دين الموظف = 1500000 من القيود حصراً.
    expect(
      h.db.run('debt', (db) => h.hr.advanceOutstanding('EMP-000001')),
      1500000,
    );
    // قيد المسحوب متوازن على حساب الموظف.
    final tb = TrialBalance.of(h.db.journalEntries);
    expect(tb.balanceOf('employee-advance-EMP-000001'), 1500000);
    // السلفة فوق ثلاثة أضعاف الراتب ترفض قبل أي كتابة.
    expect(
      () => h.db.run('adv-cap', (db) {
        h.hr.giveAdvance(
          session: h.accountant,
          employeeId: 'EMP-000001',
          registerId: 'R-SYP',
          amountMinor: 2000000 * 3 + 1,
          memo: 'مبالغ فيها',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('الحد الأقصى'))),
    );
    // سلفة داخل السقف لكنها تتجاوز رصيد صندوق صغير → رفض الرصيد الكافي.
    h.db.run('small-register', (db) {
      h.cash.createRegister(
        session: h.manager,
        id: 'R-SMALL',
        name: 'صندوق صغير',
        currencyCode: 'SYP',
        openingBalanceMinor: 1000000,
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    expect(
      () => h.db.run('adv-insufficient', (db) {
        h.hr.giveAdvance(
          session: h.accountant,
          employeeId: 'EMP-000001',
          registerId: 'R-SMALL',
          amountMinor: 5000000,
          memo: 'داخل السقف وأكبر من الرصيد',
          at: Harness.t,
        );
      }),
      throwsA(isA<InsufficientCashException>()),
    );
  });

  test('مسيوب الأجور التلقائي: قيد متوازن يخصم السلفة من الصافي ويصرف النقدي والتكرار يرفض', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.hr.createEmployee(
        session: h.manager,
        name: 'موظف المسيوب',
        position: 'بائع',
        baseSalaryMinor: 2000000,
        currency: 'SYP',
        at: Harness.t,
      );
      h.hr.giveAdvance(
        session: h.accountant,
        employeeId: 'EMP-000001',
        registerId: 'R-SYP',
        amountMinor: 800000,
        memo: 'سلفة قبل المسيوب',
        at: Harness.t,
      );
    });
    final before = h.db.cashRegisters['R-SYP']!.balanceMinor;
    final result = h.db.run('payroll', (db) {
      return h.hr.runPayroll(
        session: h.manager,
        employeeId: 'EMP-000001',
        periodMonth: DateTime.utc(2026, 12, 1),
        registerId: 'R-SYP',
        at: Harness.t,
      );
    });
    // الصافي = 2000000، الخصم من السلفة = 800000، النقدي = 1200000.
    expect(result.grossMinor, 2000000);
    expect(result.netMinor, 2000000);
    expect(result.advanceDeductionMinor, 800000);
    expect(result.cashPaidMinor, 1200000);
    expect(result.registerId, 'R-SYP');
    // دين السلفة صفر بعد الخصم.
    expect(h.hr.advanceOutstanding('EMP-000001'), 0);
    // الصندوق: خفض السلفة سابقاً ثم خفض المسيوب النقدي.
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, before - 1200000);
    // القيد متوازن: مدين expense-salary 2000000 / دائن السلفة 800000 + النقدي 1200000.
    final entry = h.db.journalEntries
        .lastWhere((e) => e.docType == 'payroll' && e.docId == result.id);
    expect(entry.totalDebitMinor, entry.totalCreditMinor);
    expect(entry.totalDebitMinor, 2000000);
    // التكرار في نفس الشهر يرفض.
    expect(
      () => h.db.run('payroll-dup', (db) {
        h.hr.runPayroll(
          session: h.manager,
          employeeId: 'EMP-000001',
          periodMonth: DateTime.utc(2026, 12, 15),
          registerId: 'R-SYP',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('مسبقاً'))),
    );
  });

  test('الإجازة غير المدفوعة تُخصم من المسيوب + الذرّية: فشل المعاملة يترك صفر أثر', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.hr.createEmployee(
        session: h.manager,
        name: 'موظف الإجازة',
        position: 'بائع',
        baseSalaryMinor: 2100000,
        currency: 'SYP',
        at: Harness.t,
      );
      h.hr.approveLeave(
        session: h.manager,
        employeeId: 'EMP-000001',
        days: 3,
        unpaid: true,
        from: DateTime.utc(2026, 12, 10),
        at: Harness.t,
      );
    });
    // الأجر اليومي: 2100000 ÷ 30 = 70000 بالضبط.
    expect(h.db.employees['EMP-000001']!.dailyRateMinor, 70000);
    final result = h.db.run('payroll-leave', (db) {
      return h.hr.runPayroll(
        session: h.manager,
        employeeId: 'EMP-000001',
        periodMonth: DateTime.utc(2026, 12, 1),
        registerId: 'R-SYP',
        at: Harness.t,
      );
    });
    // الصافي = 2100000 − 3 × 70000 = 1890000.
    expect(result.unpaidLeaveDeductionMinor, 210000);
    expect(result.netMinor, 1890000);
    expect(result.advanceDeductionMinor, 0);
    expect(result.cashPaidMinor, 1890000);
    // ميزان المراجعة متوازن بعد كل القيود.
    TrialBalance.of(h.db.journalEntries).assertBalanced();
    // تعطيل موظف عليه دين سلفة يرفض.
    h.db.run('adv2', (db) {
      h.hr.giveAdvance(
        session: h.accountant,
        employeeId: 'EMP-000001',
        registerId: 'R-SYP',
        amountMinor: 500000,
        memo: 'سلفة جديدة',
        at: Harness.t,
      );
    });
    expect(
      () => h.db.run('deactivate-in-debt', (db) {
        h.hr.softDeleteEmployee(
          session: h.manager,
          employeeId: 'EMP-000001',
          reason: 'إنهاء خدمة',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('دين سلفة'))),
    );
    // الذرّية: مسيوب بنقد يفوق رصيد الصندوق داخل معاملة مع إجازة جديدة —
    // كله يتراجع بلا أثر على الجداول أو التدقيق.
    final journalLen = h.db.journalEntries.length;
    final auditLen = h.db.audit.length;
    expect(
      () => h.db.run('atomic-payroll', (db) {
        h.hr.approveLeave(
          session: h.manager,
          employeeId: 'EMP-000001',
          days: 1,
          unpaid: true,
          from: DateTime.utc(2027, 1, 5),
          at: Harness.t,
        );
        h.hr.runPayroll(
          session: h.manager,
          employeeId: 'EMP-000001',
          periodMonth: DateTime.utc(2027, 1, 1),
          registerId: 'R-SYP',
          at: Harness.t,
        );
        // رمي فوري لإجبار التراجع بعد نجاح المسيوب الظاهري.
        throw StateError('إجبار التراجع');
      }),
      throwsA(isA<StateError>()),
    );
    expect(h.db.journalEntries.length, journalLen);
    expect(h.db.audit.length, auditLen);
    expect(h.db.audit.verify(), isTrue);
    expect(h.db.payrollRuns.containsKey('EMP-000001:2027-01'), isFalse);
    expect(h.db.leaves.length, 1);
  });
}
