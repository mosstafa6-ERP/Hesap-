/// الموارد البشرية — بطاقة T15 (موظفون، حضور، إجازات، سلف من الصندوق، مسيوب أجور).
///
/// البند الإلزامي 7: تسجيل الموظفين، حضورهم، إجازاتهم، السلف من الصناديق
/// النقدية على حساب الموظف `employee-advance-<id>` (مدين = دين على الموظف)،
/// ومسيوب الأجور التلقائي بقيد متوازن بالبناء:
/// مدين expense-salary بالصافي / دائن حساب سلفة الموظف بما يُخصم منه
/// / دائن صندوق الصرف بالباقي نقدياً.
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - الإجازة غير المدفوعة تخفض المصروف نفسه قبل القيد (لا قيد بجزء غير مسدد).
/// - مسيوب واحد حصراً لكل موظف في الشهر (مفتاح empId:YYYY-MM).
/// - الصلاحية: manageHr (المدير والمحاسب) — الرفض في طبقة الخدمة (البند 9).
/// - كل عملية ذرّية داخل [InMemoryDb.run] مع سطر تدقيق (القاعدة 8).
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';

/// حالة موظف — غير قابلة للتعديل، تُستبدل بنسخة عند كل تحديث.
class EmployeeState {
  final String id;
  final String name;
  final String position;

  /// الراتب الشهري الأساسي بالوحدة المصغرة (int حصراً).
  final int baseSalaryMinor;
  final String currency;
  final int branchId;
  final int warehouseId;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  const EmployeeState({
    required this.id,
    required this.name,
    required this.position,
    required this.baseSalaryMinor,
    required this.currency,
    required this.branchId,
    required this.warehouseId,
    required this.createdAt,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  /// حساب دين السلفة على الموظف — مدين بطبيعته.
  String get advanceAccount => 'employee-advance-$id';

  /// الأجر اليومي: الراتب الشهري ÷ 30 بتقريب نصف وحدة لأعلى (د2).
  int get dailyRateMinor => IntAudit.roundHalfUpDiv(baseSalaryMinor, 30);

  EmployeeState withDeletion(SoftDeleteState newState) => EmployeeState(
        id: id,
        name: name,
        position: position,
        baseSalaryMinor: baseSalaryMinor,
        currency: currency,
        branchId: branchId,
        warehouseId: warehouseId,
        createdAt: createdAt,
        deletion: newState,
      );
}

/// سجل حضور ليوم واحد — دقائق الدخول والخروج منذ منتصف الليل.
class AttendanceRecord {
  final String id;
  final String employeeId;
  final DateTime day;

  /// الدقائق منذ منتصف الليل — int حصراً.
  final int checkInMinutes;
  final int checkOutMinutes;
  final DateTime recordedAt;

  const AttendanceRecord({
    required this.id,
    required this.employeeId,
    required this.day,
    required this.checkInMinutes,
    required this.checkOutMinutes,
    required this.recordedAt,
  });

  int get workedMinutes => checkOutMinutes - checkInMinutes;
}

/// إجازة معتمدة — بدون راتب عند [unpaid].
class LeaveState {
  final String id;
  final String employeeId;

  /// عدد الأيام — int موجب حصراً.
  final int days;
  final bool unpaid;
  final DateTime from;
  final String approvedBy;
  final DateTime at;

  const LeaveState({
    required this.id,
    required this.employeeId,
    required this.days,
    required this.unpaid,
    required this.from,
    required this.approvedBy,
    required this.at,
  });
}

/// سلفة نقدية من الصندوق على حساب الموظف.
class AdvanceState {
  final String id;
  final String employeeId;
  final String registerId;
  final int amountMinor;
  final String memo;
  final String actor;
  final DateTime at;

  const AdvanceState({
    required this.id,
    required this.employeeId,
    required this.registerId,
    required this.amountMinor,
    required this.memo,
    required this.actor,
    required this.at,
  });
}

/// نتيجة مسيوب راتب — القيد وأثره على الموظف والصندوق.
class PayrollResult {
  final String id;
  final String employeeId;
  final String period;

  /// الراتب الأساسي قبل الخصومات.
  final int grossMinor;

  /// خصم الإجازات غير المدفوعة.
  final int unpaidLeaveDeductionMinor;

  /// الصافي بعد الإجازات: gross − unpaidLeaveDeduction.
  final int netMinor;

  /// الجزء المسدَّد من السلفة القائمة (يخفض دين الموظف).
  final int advanceDeductionMinor;

  /// الجزء النقدي المصروف من الصندوق.
  final int cashPaidMinor;
  final String? registerId;

  const PayrollResult({
    required this.id,
    required this.employeeId,
    required this.period,
    required this.grossMinor,
    required this.unpaidLeaveDeductionMinor,
    required this.netMinor,
    required this.advanceDeductionMinor,
    required this.cashPaidMinor,
    required this.registerId,
  });
}

/// خدمة الموارد البشرية — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class HrService {
  final InMemoryDb db;
  final CashRegisterService cash;

  HrService(this.db, this.cash);

  // ── الموظفون ──

  /// تسجيل موظف جديد بترقيم EMP-XXXXXX — بصلاحية manageHr.
  EmployeeState createEmployee({
    required UserSession session,
    required String name,
    required String position,
    required int baseSalaryMinor,
    required String currency,
    int branchId = 1,
    int warehouseId = 1,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    IntAudit.requirePositive(baseSalaryMinor, name: 'baseSalaryMinor');
    if (name.trim().isEmpty || position.trim().isEmpty) {
      throw ArgumentError('اسم الموظف ومسماه الوظيفي إلزاميان');
    }
    if (currency.trim().isEmpty) {
      throw ArgumentError('عملة الراتب إلزامية');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    final id = 'EMP-${db.nextSequence('employee').toString().padLeft(6, '0')}';
    final employee = EmployeeState(
      id: id,
      name: name.trim(),
      position: position.trim(),
      baseSalaryMinor: baseSalaryMinor,
      currency: currency.trim(),
      branchId: branchId,
      warehouseId: warehouseId,
      createdAt: at,
    );
    db.employees[id] = employee;
    db.audit.append(
      actor: session.userId,
      action: 'employee-created',
      docType: 'employee',
      docRef: id,
      payload: {
        'name': name.trim(),
        'position': position.trim(),
        'baseSalaryMinor': baseSalaryMinor,
        'currency': currency.trim(),
      },
      at: at,
    );
    return employee;
  }

  /// تعطيل موظف (حذف منطقي — القاعدة 2) — يُرفض وعلى الموظف سلفة قائمة.
  EmployeeState softDeleteEmployee({
    required UserSession session,
    required String employeeId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    final employee = _requireActive(employeeId);
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب التعطيل إلزامي');
    }
    final advanceDebt = advanceOutstanding(employeeId);
    if (advanceDebt != 0) {
      throw StateError('لا يُعطَّل موظف عليه دين سلفة قائم ($advanceDebt) — سدّد أولاً');
    }
    final updated = employee.withDeletion(SoftDeleteState.deleted(
      deletedAt: at,
      deletedBy: session.userId,
      deletedReason: reason,
    ));
    db.employees[employeeId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'employee-deactivated',
      docType: 'employee',
      docRef: employeeId,
      payload: {'reason': reason},
      at: at,
    );
    return updated;
  }

  /// الموظفون النشطون (للواجهات).
  List<EmployeeState> activeEmployees() {
    final list = db.employees.values.where((e) => !e.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// دين السلفة القائم على الموظف من القيود حصراً (د10).
  int advanceOutstanding(String employeeId) {
    final tb = TrialBalance.of(db.journalEntries);
    return tb.balanceOf('employee-advance-$employeeId');
  }

  // ── الحضور ──

  /// تسجيل حضور يوم واحد — الدقائق بين 0 و 1439 والخروج بعد الدخول.
  AttendanceRecord recordAttendance({
    required UserSession session,
    required String employeeId,
    required DateTime day,
    required int checkInMinutes,
    required int checkOutMinutes,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    _requireActive(employeeId);
    if (checkInMinutes < 0 || checkInMinutes > 1439) {
      throw ArgumentError('دقيقة الدخول بين 0 و 1439');
    }
    if (checkOutMinutes < 0 || checkOutMinutes > 1439) {
      throw ArgumentError('دقيقة الخروج بين 0 و 1439');
    }
    if (checkOutMinutes <= checkInMinutes) {
      throw ArgumentError('الخروج يجب أن يكون بعد الدخول');
    }
    final dayKey = _dayKeyOf(day);
    final duplicate = db.attendance.any(
        (r) => r.employeeId == employeeId && _dayKeyOf(r.day) == dayKey);
    if (duplicate) {
      throw StateError('حضور يوم $dayKey مسجّل مسبقاً للموظف $employeeId');
    }
    final record = AttendanceRecord(
      id: 'ATT-${db.nextSequence('attendance')}',
      employeeId: employeeId,
      day: DateTime.utc(day.year, day.month, day.day),
      checkInMinutes: checkInMinutes,
      checkOutMinutes: checkOutMinutes,
      recordedAt: at,
    );
    db.attendance.add(record);
    db.audit.append(
      actor: session.userId,
      action: 'attendance-recorded',
      docType: 'attendance',
      docRef: record.id,
      payload: {
        'employeeId': employeeId,
        'day': dayKey,
        'workedMinutes': record.workedMinutes,
      },
      at: at,
    );
    return record;
  }

  // ── الإجازات ──

  /// اعتماد إجازة — بدون راتب عند [unpaid] وتدخل في خصم المسيوب إن وقعت
  /// داخل الشهر المسيوب.
  LeaveState approveLeave({
    required UserSession session,
    required String employeeId,
    required int days,
    required bool unpaid,
    required DateTime from,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    _requireActive(employeeId);
    IntAudit.requirePositive(days, name: 'days');
    final leave = LeaveState(
      id: 'LV-${db.nextSequence('leave')}',
      employeeId: employeeId,
      days: days,
      unpaid: unpaid,
      from: DateTime.utc(from.year, from.month, from.day),
      approvedBy: session.userId,
      at: at,
    );
    db.leaves.add(leave);
    db.audit.append(
      actor: session.userId,
      action: 'leave-approved',
      docType: 'leave',
      docRef: leave.id,
      payload: {
        'employeeId': employeeId,
        'days': days,
        'unpaid': unpaid,
        'from': leave.from.toIso8601String(),
      },
      at: at,
    );
    return leave;
  }

  // ── السلف من الصندوق ──

  /// سلفة من صندوق نقدٍ على حساب الموظف: قيد متوازن مدين
  /// `employee-advance-<id>` / دائن الصندوق، مع خفض رصيد الصندوق وتسجيل
  /// الدفعة الصادرة (عبر [CashRegisterService.withdraw] بحساب الموظف).
  AdvanceState giveAdvance({
    required UserSession session,
    required String employeeId,
    required String registerId,
    required int amountMinor,
    required String memo,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    final employee = _requireActive(employeeId);
    // الحد الأقصى للسلفة: ثلاثة أضعاف الراتب الشهري — حدود عادلة موثقة.
    final cap = employee.baseSalaryMinor * 3;
    if (amountMinor > cap) {
      throw StateError('السلفة $amountMinor تتجاوز الحد الأقصى $cap '
          '(ثلاثة أضعاف راتب ${employee.id})');
    }
    final register = db.cashRegisters[registerId];
    if (register == null || register.isDeleted) {
      throw StateError('الصندوق «$registerId» غير موجود أو معطل');
    }
    if (register.currencyCode != employee.currency) {
      throw StateError('عملة الصندوق ${register.currencyCode} تخالف عملة '
          'راتب الموظف ${employee.currency}');
    }
    // القيد والخفض الذري عبر المسحوب بحساب الموظف (يفرض الرصيد الكافي).
    cash.withdraw(
      session: session,
      registerId: registerId,
      amountMinor: amountMinor,
      memo: 'سلفة للموظف ${employee.id}: $memo',
      at: at,
      account: employee.advanceAccount,
    );
    final advance = AdvanceState(
      id: 'ADV-${db.nextSequence('advance')}',
      employeeId: employeeId,
      registerId: registerId,
      amountMinor: amountMinor,
      memo: memo,
      actor: session.userId,
      at: at,
    );
    db.advances.add(advance);
    db.audit.append(
      actor: session.userId,
      action: 'employee-advance-given',
      docType: 'advance',
      docRef: advance.id,
      payload: {
        'employeeId': employeeId,
        'registerId': registerId,
        'amountMinor': amountMinor,
        'memo': memo,
      },
      at: at,
    );
    return advance;
  }

  // ── مسيوب الأجور التلقائي ──

  /// مسيوب راتب شهر لموظف واحد بقيد متوازن واحد:
  /// الصافي = الراتب − (أيام الإجازات غير المدفوعة داخل الشهر × الأجر اليومي).
  /// السلفة القائمة تُخصم من الصافي حصراً (تخفض دين الموظف)، والباقي نقدياً
  /// من الصندوق. مسيوب واحد لكل موظف في الشهر — التكرار يرفض.
  PayrollResult runPayroll({
    required UserSession session,
    required String employeeId,
    required DateTime periodMonth,
    String? registerId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    final employee = _requireActive(employeeId);
    final period =
        '${periodMonth.year}-${periodMonth.month.toString().padLeft(2, '0')}';
    final key = '$employeeId:$period';
    if (db.payrollRuns.containsKey(key)) {
      throw StateError('مسيوب $period للموظف $employeeId صادر مسبقاً '
          '(${db.payrollRuns[key]!.id}) — لا تكرار');
    }

    // الإجازات غير المدفوعة داخل شهر المسيوب.
    var unpaidDays = 0;
    for (final leave in db.leaves) {
      if (leave.employeeId != employeeId || !leave.unpaid) continue;
      if (leave.from.year == periodMonth.year &&
          leave.from.month == periodMonth.month) {
        unpaidDays += leave.days;
      }
    }
    final unpaidDeduction = unpaidDays * employee.dailyRateMinor;
    final net = employee.baseSalaryMinor - unpaidDeduction;
    if (net <= 0) {
      throw StateError('صافي راتب $employeeId عن $period صفر أو سالب بعد '
          'خصم $unpaidDays يوم إجازة ($unpaidDeduction) — لا مسيوب بقيمة صفر');
    }

    // السلفة القائمة تُخصم من الصافي حصراً.
    final advanceDebt = advanceOutstanding(employeeId);
    final advanceDeduction =
        advanceDebt > 0 ? (advanceDebt < net ? advanceDebt : net) : 0;
    final cashPaid = net - advanceDeduction;
    if (cashPaid > 0) {
      if (registerId == null || registerId.trim().isEmpty) {
        throw ArgumentError('صندوق الصرف إلزامي عند وجود جزء نقدي');
      }
      final register = db.cashRegisters[registerId];
      if (register == null || register.isDeleted) {
        throw StateError('الصندوق «$registerId» غير موجود أو معطل');
      }
      if (register.currencyCode != employee.currency) {
        throw StateError('عملة الصندوق ${register.currencyCode} تخالف عملة '
            'راتب الموظف ${employee.currency}');
      }
      if (register.balanceMinor < cashPaid) {
        throw StateError('رصيد الصندوق $registerId لا يكفي المسيوب النقدي '
            '$cashPaid — المتاح ${register.balanceMinor}');
      }
    }

    final id = 'PAY-${db.nextSequence('payroll')}';
    final lines = <JournalLine>[
      JournalLine(
        account: 'expense-salary',
        debitMinor: net,
        branchId: employee.branchId,
        warehouseId: employee.warehouseId,
        memo: 'مسيوب راتب $period للموظف $employeeId (صافي بعد $unpaidDays يوم إجازة)',
      ),
      if (advanceDeduction > 0)
        JournalLine(
          account: employee.advanceAccount,
          creditMinor: advanceDeduction,
          branchId: employee.branchId,
          warehouseId: employee.warehouseId,
          memo: 'خصم سلفة من مسيوب $employeeId',
        ),
      if (cashPaid > 0)
        JournalLine(
          account: 'cash-${employee.currency}-$registerId',
          creditMinor: cashPaid,
          branchId: employee.branchId,
          warehouseId: employee.warehouseId,
          memo: 'صرف نقدي من الصندوق $registerId',
        ),
    ];
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'payroll',
      docId: id,
      lines: lines,
    ));
    if (cashPaid > 0) {
      final register = db.cashRegisters[registerId!]!;
      db.cashRegisters[registerId] =
          register.withBalance(register.balanceMinor - cashPaid);
      db.audit.append(
        actor: session.userId,
        action: 'payment-outgoing',
        docType: 'payment',
        docRef: 'PAYROLL-$id',
        payload: {
          'registerId': registerId,
          'amountMinor': cashPaid,
          'currencyCode': register.currencyCode,
          'memo': 'مسيوب $employeeId عن $period',
        },
        at: at,
      );
    }
    final result = PayrollResult(
      id: id,
      employeeId: employeeId,
      period: period,
      grossMinor: employee.baseSalaryMinor,
      unpaidLeaveDeductionMinor: unpaidDeduction,
      netMinor: net,
      advanceDeductionMinor: advanceDeduction,
      cashPaidMinor: cashPaid,
      registerId: cashPaid > 0 ? registerId : null,
    );
    db.payrollRuns[key] = result;
    db.audit.append(
      actor: session.userId,
      action: 'payroll-run',
      docType: 'payroll',
      docRef: id,
      payload: {
        'employeeId': employeeId,
        'period': period,
        'grossMinor': result.grossMinor,
        'unpaidLeaveDays': unpaidDays,
        'unpaidLeaveDeductionMinor': unpaidDeduction,
        'netMinor': net,
        'advanceDeductionMinor': advanceDeduction,
        'cashPaidMinor': cashPaid,
      },
      at: at,
    );
    return result;
  }

  String _dayKeyOf(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  EmployeeState _requireActive(String employeeId) {
    final employee = db.employees[employeeId];
    if (employee == null) {
      throw StateError('الموظف غير موجود ($employeeId) — سجّله أولاً');
    }
    if (employee.isDeleted) {
      throw DeletedEntityException(
          'employee', employeeId, employee.deletion.deletedReason ?? '');
    }
    return employee;
  }
}
