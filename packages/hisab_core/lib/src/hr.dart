/// الموارد البشرية 2026 — بطاقة T15 (موظفون، حضور، إجازات، سلف من الصندوق،
/// مسير أجور بقسائم وسجل مسيرات).
///
/// البند الإلزامي 7: تسجيل الموظفين وتعديلهم، حضورهم بوقت حقيقي (دخول
/// لحظي + انصراف لاحق)، إجازات بأنواعها (سنوية/مرضية/طارئة/بدون راتب)
/// برصيد سنوي، السلف من الصناديق بخطة تقسيط على حساب الموظف
/// `employee-advance-<id>` (مدين = دين على الموظف)، ومسيوب الأجور
/// التلقائي بقيد متوازن بالبناء: مدين expense-salary بالصافي / دائن حساب
/// سلفة الموظف بما يُخصم منه / دائن صندوق الصرف بالباقي نقدياً.
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - الإجازة غير المدفوعة تخفض المصروف نفسه قبل القيد (لا قيد بجزء غير مسدد).
/// - مسيوب واحد حصراً لكل موظف في الشهر (مفتاح empId:YYYY-MM) ومسير كامل
///   للشهر لا يتكرر (سجل المسيورات).
/// - الصلاحية: manageHr (المدير والمحاسب ودور الموارد البشرية) — الرفض في
///   طبقة الخدمة، ورسائل الرفض كلها عربية وودّية بلا مصطلحات تقنية.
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

  /// بيانات التواصل والتعيين — كلها اختيارية (سلاسل فارغة عند الغياب).
  final String phone;
  final String idNumber;
  final String department;
  final DateTime? hireDate;

  /// نوع العقد: fullTime / partTime / temporary.
  final String contractType;

  /// البدلات الشهرية بالوحدة المصغرة — سكن ومواصلات وهاتف (int حصراً).
  final int housingAllowanceMinor;
  final int transportAllowanceMinor;
  final int phoneAllowanceMinor;

  /// الخصومات الثابتة الشهرية بالوحدة المصغرة.
  final int fixedDeductionsMinor;

  /// رصيد الإجازة السنوية الممنوح سنوياً (أيام int — الافتراضي 21).
  final int annualLeaveDays;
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
    this.phone = '',
    this.idNumber = '',
    this.department = '',
    this.hireDate,
    this.contractType = 'fullTime',
    this.housingAllowanceMinor = 0,
    this.transportAllowanceMinor = 0,
    this.phoneAllowanceMinor = 0,
    this.fixedDeductionsMinor = 0,
    this.annualLeaveDays = 21,
    required this.branchId,
    required this.warehouseId,
    required this.createdAt,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  /// حساب دين السلفة على الموظف — مدين بطبيعته.
  String get advanceAccount => 'employee-advance-$id';

  /// مجموع البدلات الشهرية — int حصراً.
  int get allowancesTotalMinor =>
      housingAllowanceMinor + transportAllowanceMinor + phoneAllowanceMinor;

  /// الأجر اليومي: الراتب الشهري ÷ 30 بتقريب نصف وحدة لأعلى (د2).
  int get dailyRateMinor => IntAudit.roundHalfUpDiv(baseSalaryMinor, 30);

  /// الأجر اليومي الكامل بالبدلات — أساس خصم الإجازة غير المدفوعة.
  int get fullDailyRateMinor =>
      IntAudit.roundHalfUpDiv(baseSalaryMinor + allowancesTotalMinor, 30);

  EmployeeState withDeletion(SoftDeleteState newState) => EmployeeState(
        id: id,
        name: name,
        position: position,
        baseSalaryMinor: baseSalaryMinor,
        currency: currency,
        phone: phone,
        idNumber: idNumber,
        department: department,
        hireDate: hireDate,
        contractType: contractType,
        housingAllowanceMinor: housingAllowanceMinor,
        transportAllowanceMinor: transportAllowanceMinor,
        phoneAllowanceMinor: phoneAllowanceMinor,
        fixedDeductionsMinor: fixedDeductionsMinor,
        annualLeaveDays: annualLeaveDays,
        branchId: branchId,
        warehouseId: warehouseId,
        createdAt: createdAt,
        deletion: newState,
      );

  /// نسخة معدّلة بحقول محددة — التعديل لا يلمس السجلات التاريخية
  /// (الحضور والرواتب السابقة مرتبطة بمعرّف الموظف لا بقيمه).
  EmployeeState withUpdate({
    String? name,
    String? position,
    int? baseSalaryMinor,
    String? phone,
    String? idNumber,
    String? department,
    DateTime? hireDate,
    bool clearHireDate = false,
    String? contractType,
    int? housingAllowanceMinor,
    int? transportAllowanceMinor,
    int? phoneAllowanceMinor,
    int? fixedDeductionsMinor,
    int? annualLeaveDays,
  }) =>
      EmployeeState(
        id: id,
        name: name ?? this.name,
        position: position ?? this.position,
        baseSalaryMinor: baseSalaryMinor ?? this.baseSalaryMinor,
        currency: currency,
        phone: phone ?? this.phone,
        idNumber: idNumber ?? this.idNumber,
        department: department ?? this.department,
        hireDate: clearHireDate ? null : (hireDate ?? this.hireDate),
        contractType: contractType ?? this.contractType,
        housingAllowanceMinor:
            housingAllowanceMinor ?? this.housingAllowanceMinor,
        transportAllowanceMinor:
            transportAllowanceMinor ?? this.transportAllowanceMinor,
        phoneAllowanceMinor: phoneAllowanceMinor ?? this.phoneAllowanceMinor,
        fixedDeductionsMinor: fixedDeductionsMinor ?? this.fixedDeductionsMinor,
        annualLeaveDays: annualLeaveDays ?? this.annualLeaveDays,
        branchId: branchId,
        warehouseId: warehouseId,
        createdAt: createdAt,
        deletion: deletion,
      );
}

/// نوع الإجازة — سنوية / مرضية / طارئة / بدون راتب.
enum LeaveType {
  annual,
  sick,
  emergency,
  unpaid;

  String get labelAr => switch (this) {
        LeaveType.annual => 'سنوية',
        LeaveType.sick => 'مرضية',
        LeaveType.emergency => 'طارئة',
        LeaveType.unpaid => 'بدون راتب',
      };
}

/// سجل حضور ليوم واحد — دقائق منذ منتصف الليل (int حصراً)، والخروج
/// اختياري: null يعني حضور جارٍ بانتظار الانصراف (تسجيل لحظي بضغطة واحدة).
class AttendanceRecord {
  final String id;
  final String employeeId;
  final DateTime day;

  /// الدقائق منذ منتصف الليل — int حصراً.
  final int checkInMinutes;

  /// الدقائق منذ منتصف الليل — null يعني «حضور جارٍ لم ينصرف بعد».
  final int? checkOutMinutes;
  final DateTime recordedAt;

  const AttendanceRecord({
    required this.id,
    required this.employeeId,
    required this.day,
    required this.checkInMinutes,
    required this.checkOutMinutes,
    required this.recordedAt,
  });

  bool get isOngoing => checkOutMinutes == null;

  /// الدقائق العاملة — صفر لحضور جارٍ لم يُسجَّل انصرافه بعد.
  int get workedMinutes =>
      checkOutMinutes == null ? 0 : checkOutMinutes! - checkInMinutes;

  /// هل تأخر الموظف عن بداية الدوام؟ — بداية الدوام الافتراضية 08:00.
  bool isLate({int workStartMinutes = 480}) => checkInMinutes > workStartMinutes;
}

/// غياب مسجّل بيوم محدد مع سبب — يحتسب في الملخص الشهري أيام الغياب.
class AbsenceRecord {
  final String id;
  final String employeeId;
  final DateTime day;
  final String reason;
  final DateTime at;

  const AbsenceRecord({
    required this.id,
    required this.employeeId,
    required this.day,
    required this.reason,
    required this.at,
  });
}

/// إجازة معتمدة — بنوعها (سنوية/مرضية/طارئة/بدون راتب) وعدد أيامها
/// وتاريخي بدايتها ونهايتها، وقابلة للإلغاء (حالة معتمدة/ملغاة).
class LeaveState {
  final String id;
  final String employeeId;
  final LeaveType type;

  /// عدد الأيام — int موجب حصراً.
  final int days;
  final bool unpaid;
  final DateTime from;
  final DateTime? toDate;
  final String note;
  final bool cancelled;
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
    this.type = LeaveType.annual,
    this.toDate,
    this.note = '',
    this.cancelled = false,
  });

  /// الحالة للعرض: معتمدة أو ملغاة — بلا نصوص تقنية.
  String get statusAr => cancelled ? 'ملغاة' : 'معتمدة';
}

/// سلفة نقدية من الصندوق على حساب الموظف — بخطة سداد تقسيطية.
class AdvanceState {
  final String id;
  final String employeeId;
  final String registerId;
  final int amountMinor;
  final String memo;
  final String actor;

  /// عدد أشهر التقسيط (int موجب — 1 يعني خصم كامل في المسير القادم).
  final int installments;

  /// المسدَّد حتى الآن من هذه السلفة عبر المسيورات (int حصراً).
  final int settledMinor;
  final DateTime at;

  const AdvanceState({
    required this.id,
    required this.employeeId,
    required this.registerId,
    required this.amountMinor,
    required this.memo,
    required this.actor,
    required this.at,
    this.installments = 1,
    this.settledMinor = 0,
  });

  /// المتبقي من السلفة — int حصراً.
  int get remainingMinor => amountMinor - settledMinor;

  /// القسط الشهري المخطط — تقريب نصف وحدة لأعلى.
  int get monthlyInstallmentMinor =>
      IntAudit.roundHalfUpDiv(amountMinor, installments);
}

/// نتيجة مسيوب راتب — القيد وأثره على الموظف والصندوق.
class PayrollResult {
  final String id;
  final String employeeId;
  final String period;

  /// الراتب الأساسي قبل البدلات والخصومات.
  final int grossMinor;

  /// البدلات المضافة (سكن ومواصلات وهاتف).
  final int allowancesMinor;

  /// الخصومات الثابتة.
  final int fixedDeductionsMinor;

  /// خصم الإجازات غير المدفوعة.
  final int unpaidLeaveDeductionMinor;

  /// الصافي بعد الإجازات والخصومات: gross + allowances − fixed − unpaid.
  final int netMinor;

  /// الجزء المسدَّد من السلفة القائمة (يخفض دين الموظف).
  final int advanceDeductionMinor;

  /// الجزء النقدي المصروف من الصندوق.
  final int cashPaidMinor;
  final String? registerId;
  final DateTime paidAt;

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
    required this.paidAt,
    this.allowancesMinor = 0,
    this.fixedDeductionsMinor = 0,
  });
}

/// مسير رواتب كامل لشهر — سجل تاريخي يفتح من قائمة المسيورات.
class PayrollBatchState {
  final String id;
  final String period;
  final String registerId;
  final int employeeCount;
  final int totalNetMinor;
  final int totalAdvanceMinor;
  final int totalCashMinor;
  final List<PayrollResult> lines;
  final String actor;
  final DateTime at;

  const PayrollBatchState({
    required this.id,
    required this.period,
    required this.registerId,
    required this.employeeCount,
    required this.totalNetMinor,
    required this.totalAdvanceMinor,
    required this.totalCashMinor,
    required this.lines,
    required this.actor,
    required this.at,
  });

  /// الحالة للعرض — المسير الصادر مدفوع.
  String get statusAr => 'مدفوع';
}

/// سطر معاينة مسير — لكل موظف نشط قبل التنفيذ (قراءة فقط بلا أي كتابة).
class PayrollPreviewRow {
  final EmployeeState employee;
  final int baseMinor;
  final int allowancesMinor;
  final int fixedDeductionsMinor;
  final int unpaidLeaveDays;
  final int unpaidLeaveDeductionMinor;
  final int advanceInstallmentMinor;
  final int netMinor;

  const PayrollPreviewRow({
    required this.employee,
    required this.baseMinor,
    required this.allowancesMinor,
    required this.fixedDeductionsMinor,
    required this.unpaidLeaveDays,
    required this.unpaidLeaveDeductionMinor,
    required this.advanceInstallmentMinor,
    required this.netMinor,
  });
}

/// ملخص حضور شهري لموظف — أرقام int حصراً.
class MonthlyAttendanceSummary {
  final int presentDays;
  final int lateDays;
  final int absentDays;
  final int ongoingDays;
  final int totalMinutes;

  const MonthlyAttendanceSummary({
    required this.presentDays,
    required this.lateDays,
    required this.absentDays,
    required this.ongoingDays,
    required this.totalMinutes,
  });
}

/// خدمة الموارد البشرية — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class HrService {
  final InMemoryDb db;
  final CashRegisterService cash;

  /// قفل الفترات — مسير الشهر المقفل محاسبياً يُرفض برسالة عربية واضحة.
  final PeriodLockingService periods;

  HrService(this.db, this.cash, {PeriodLockingService? periods})
      : periods = periods ?? PeriodLockingService();

  // ── الموظفون ──

  /// تسجيل موظف جديد بترقيم EMP-XXXXXX — بصلاحية manageHr.
  EmployeeState createEmployee({
    required UserSession session,
    required String name,
    required String position,
    required int baseSalaryMinor,
    required String currency,
    String phone = '',
    String idNumber = '',
    String department = '',
    DateTime? hireDate,
    String contractType = 'fullTime',
    int housingAllowanceMinor = 0,
    int transportAllowanceMinor = 0,
    int phoneAllowanceMinor = 0,
    int fixedDeductionsMinor = 0,
    int annualLeaveDays = 21,
    int branchId = 1,
    int warehouseId = 1,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    IntAudit.requirePositive(baseSalaryMinor, name: 'baseSalaryMinor');
    if (name.trim().isEmpty || position.trim().isEmpty) {
      throw ArgumentError('اسم الموظف ومسميه الوظيفي إلزاميان');
    }
    if (currency.trim().isEmpty) {
      throw ArgumentError('عملة الراتب إلزامية');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    _requireNonNegative(housingAllowanceMinor, 'بدل السكن');
    _requireNonNegative(transportAllowanceMinor, 'بدل المواصلات');
    _requireNonNegative(phoneAllowanceMinor, 'بدل الهاتف');
    _requireNonNegative(fixedDeductionsMinor, 'الخصم الثابت');
    if (annualLeaveDays < 0) {
      throw ArgumentError('رصيد الإجازة السنوية لا يكون سالباً');
    }
    final id = 'EMP-${db.nextSequence('employee').toString().padLeft(6, '0')}';
    final employee = EmployeeState(
      id: id,
      name: name.trim(),
      position: position.trim(),
      baseSalaryMinor: baseSalaryMinor,
      currency: currency.trim(),
      phone: phone.trim(),
      idNumber: idNumber.trim(),
      department: department.trim(),
      hireDate: hireDate == null
          ? null
          : DateTime.utc(hireDate.year, hireDate.month, hireDate.day),
      contractType: contractType,
      housingAllowanceMinor: housingAllowanceMinor,
      transportAllowanceMinor: transportAllowanceMinor,
      phoneAllowanceMinor: phoneAllowanceMinor,
      fixedDeductionsMinor: fixedDeductionsMinor,
      annualLeaveDays: annualLeaveDays,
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
        'department': department.trim(),
      },
      at: at,
    );
    return employee;
  }

  /// تعديل بيانات موظف قائم — السجلات التاريخية (الحضور والرواتب السابقة)
  /// لا تتأثر إطلاقاً لأنها مرتبطة بمعرّف الموظف لا بقيمه الحالية.
  EmployeeState updateEmployee({
    required UserSession session,
    required String employeeId,
    required DateTime at,
    String? name,
    String? position,
    int? baseSalaryMinor,
    String? phone,
    String? idNumber,
    String? department,
    DateTime? hireDate,
    bool clearHireDate = false,
    String? contractType,
    int? housingAllowanceMinor,
    int? transportAllowanceMinor,
    int? phoneAllowanceMinor,
    int? fixedDeductionsMinor,
    int? annualLeaveDays,
  }) {
    Rbac.check(session, Permission.manageHr);
    final current = _requireActive(employeeId);
    if (baseSalaryMinor != null) {
      IntAudit.requirePositive(baseSalaryMinor, name: 'baseSalaryMinor');
    }
    final newName = name?.trim() ?? current.name;
    if (newName.isEmpty) {
      throw ArgumentError('اسم الموظف لا يكون فارغاً');
    }
    if (annualLeaveDays != null && annualLeaveDays < 0) {
      throw ArgumentError('رصيد الإجازة السنوية لا يكون سالباً');
    }
    _requireNonNegative(housingAllowanceMinor, 'بدل السكن');
    _requireNonNegative(transportAllowanceMinor, 'بدل المواصلات');
    _requireNonNegative(phoneAllowanceMinor, 'بدل الهاتف');
    _requireNonNegative(fixedDeductionsMinor, 'الخصم الثابت');
    final updated = current.withUpdate(
      name: newName,
      position: position?.trim(),
      baseSalaryMinor: baseSalaryMinor,
      phone: phone?.trim(),
      idNumber: idNumber?.trim(),
      department: department?.trim(),
      hireDate: hireDate == null
          ? null
          : DateTime.utc(hireDate.year, hireDate.month, hireDate.day),
      clearHireDate: clearHireDate,
      contractType: contractType,
      housingAllowanceMinor: housingAllowanceMinor,
      transportAllowanceMinor: transportAllowanceMinor,
      phoneAllowanceMinor: phoneAllowanceMinor,
      fixedDeductionsMinor: fixedDeductionsMinor,
      annualLeaveDays: annualLeaveDays,
    );
    db.employees[employeeId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'employee-updated',
      docType: 'employee',
      docRef: employeeId,
      payload: {
        'name': updated.name,
        'position': updated.position,
        'baseSalaryMinor': updated.baseSalaryMinor,
        'department': updated.department,
      },
      at: at,
    );
    return updated;
  }

  /// تعطيل موظف (حذف منطقي — القاعدة 2) — يُرفض وعلى الموظف سلفة قائمة
  /// برسالة عربية توضح المبلغ المتبقي.
  EmployeeState softDeleteEmployee({
    required UserSession session,
    required String employeeId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    final employee = _requireActive(employeeId);
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب التعطيل إلزامي — اكتب سبباً واضحاً');
    }
    final advanceDebt = advanceOutstanding(employeeId);
    if (advanceDebt != 0) {
      throw StateError(
          'لا يمكن تعطيل «${employee.name}» قبل تسوية سلفته المتبقية '
          '(${_fmtMinor(advanceDebt)} ${employee.currency}) — سدّدها أولاً');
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

  /// كل الموظفون بما فيهم المعطلون — لقائمة «المعطلين» في الواجهة.
  List<EmployeeState> allEmployees() {
    final list = db.employees.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// دين السلفة القائم على الموظف من القيود حصراً (د10).
  int advanceOutstanding(String employeeId) {
    final tb = TrialBalance.of(db.journalEntries);
    return tb.balanceOf('employee-advance-$employeeId');
  }

  /// سلف الموظف مرتبة بالأحدث.
  List<AdvanceState> advancesOf(String employeeId) {
    final list =
        db.advances.where((a) => a.employeeId == employeeId).toList()
          ..sort((a, b) => b.id.compareTo(a.id));
    return List.unmodifiable(list);
  }

  // ── الحضور ──

  /// تسجيل حضور يوم كامل (دخول وخروج معاً) — الأوقات دقائق منذ منتصف
  /// الليل تُحوَّلها الواجهة من منتقي الوقت، والرسائل عربية وودّية.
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
      throw ArgumentError(
          'وقت الدخول غير صالح — اختر وقتاً بين 00:00 و 23:59');
    }
    if (checkOutMinutes < 0 || checkOutMinutes > 1439) {
      throw ArgumentError(
          'وقت الخروج غير صالح — اختر وقتاً بين 00:00 و 23:59');
    }
    if (checkOutMinutes <= checkInMinutes) {
      throw ArgumentError('وقت الخروج يجب أن يكون بعد وقت الدخول');
    }
    final dayKey = _dayKeyOf(day);
    final duplicate = db.attendance.any(
        (r) => r.employeeId == employeeId && _dayKeyOf(r.day) == dayKey);
    if (duplicate) {
      throw StateError(
          'حضور هذا اليوم مسجّل مسبقاً لهذا الموظف — لا تكرار في نفس اليوم');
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

  /// تسجيل الدخول لحظياً بضغطة واحدة — حضور جارٍ بانتظار الانصراف لاحقاً.
  AttendanceRecord checkInNow({
    required UserSession session,
    required String employeeId,
    required int minutes,
    required DateTime day,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    _requireActive(employeeId);
    if (minutes < 0 || minutes > 1439) {
      throw ArgumentError('وقت الحضور غير صالح — اختر وقتاً بين 00:00 و 23:59');
    }
    final dayKey = _dayKeyOf(day);
    final existing = db.attendance
        .where(
            (r) => r.employeeId == employeeId && _dayKeyOf(r.day) == dayKey)
        .toList();
    if (existing.isNotEmpty) {
      final ongoing = existing.any((r) => r.isOngoing);
      throw StateError(ongoing
          ? 'حضور اليوم مسجّل مسبقاً وبانتظار وقت الانصراف'
          : 'حضور هذا اليوم مسجّل مسبقاً لهذا الموظف — لا تكرار في نفس اليوم');
    }
    final record = AttendanceRecord(
      id: 'ATT-${db.nextSequence('attendance')}',
      employeeId: employeeId,
      day: DateTime.utc(day.year, day.month, day.day),
      checkInMinutes: minutes,
      checkOutMinutes: null,
      recordedAt: at,
    );
    db.attendance.add(record);
    db.audit.append(
      actor: session.userId,
      action: 'attendance-checkin',
      docType: 'attendance',
      docRef: record.id,
      payload: {'employeeId': employeeId, 'day': dayKey},
      at: at,
    );
    return record;
  }

  /// تسجيل الانصراف لحظياً — يُكمل حضور اليوم الجاري بالخروج ويحسب
  /// ساعات العمل فعلياً.
  AttendanceRecord checkOutNow({
    required UserSession session,
    required String employeeId,
    required int minutes,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    _requireActive(employeeId);
    if (minutes < 0 || minutes > 1439) {
      throw ArgumentError('وقت الانصراف غير صالح — اختر وقتاً بين 00:00 و 23:59');
    }
    final index = db.attendance
        .lastIndexWhere((r) => r.employeeId == employeeId && r.isOngoing);
    if (index == -1) {
      throw StateError(
          'لا حضور جارٍ لهذا الموظف — سجّل الحضور أولاً ثم الانصراف');
    }
    final current = db.attendance[index];
    if (minutes <= current.checkInMinutes) {
      throw ArgumentError('وقت الانصراف يجب أن يكون بعد وقت الحضور');
    }
    final completed = AttendanceRecord(
      id: current.id,
      employeeId: current.employeeId,
      day: current.day,
      checkInMinutes: current.checkInMinutes,
      checkOutMinutes: minutes,
      recordedAt: current.recordedAt,
    );
    db.attendance[index] = completed;
    db.audit.append(
      actor: session.userId,
      action: 'attendance-checkout',
      docType: 'attendance',
      docRef: completed.id,
      payload: {
        'employeeId': employeeId,
        'workedMinutes': completed.workedMinutes,
      },
      at: at,
    );
    return completed;
  }

  /// سجلات حضور موظف — الأحدث أولاً.
  List<AttendanceRecord> attendanceOf(String employeeId) {
    final list =
        db.attendance.where((r) => r.employeeId == employeeId).toList()
          ..sort((a, b) => b.day.compareTo(a.day));
    return List.unmodifiable(list);
  }

  /// ملخص حضور موظف لشهر محدد — حضور وتأخير وغياب وساعات (int حصراً).
  MonthlyAttendanceSummary monthlyAttendanceSummary(
      String employeeId, DateTime month) {
    var presentDays = 0;
    var lateDays = 0;
    var ongoingDays = 0;
    var totalMinutes = 0;
    for (final r in db.attendance) {
      if (r.employeeId != employeeId) continue;
      if (r.day.year != month.year || r.day.month != month.month) continue;
      if (r.isOngoing) {
        ongoingDays++;
        continue;
      }
      presentDays++;
      if (r.isLate()) lateDays++;
      totalMinutes += r.workedMinutes;
    }
    var absentDays = 0;
    for (final a in db.absences) {
      if (a.employeeId != employeeId) continue;
      if (a.day.year != month.year || a.day.month != month.month) continue;
      absentDays++;
    }
    return MonthlyAttendanceSummary(
      presentDays: presentDays,
      lateDays: lateDays,
      absentDays: absentDays,
      ongoingDays: ongoingDays,
      totalMinutes: totalMinutes,
    );
  }

  /// تسجيل غياب بيوم محدد مع سبب — يحتسب في الملخص الشهري.
  AbsenceRecord recordAbsence({
    required UserSession session,
    required String employeeId,
    required DateTime day,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    _requireActive(employeeId);
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب الغياب إلزامي');
    }
    final dayKey = _dayKeyOf(day);
    final duplicate = db.absences.any(
        (a) => a.employeeId == employeeId && _dayKeyOf(a.day) == dayKey);
    if (duplicate) {
      throw StateError('غياب هذا اليوم مسجّل مسبقاً لهذا الموظف');
    }
    final absence = AbsenceRecord(
      id: 'ABS-${db.nextSequence('absence')}',
      employeeId: employeeId,
      day: DateTime.utc(day.year, day.month, day.day),
      reason: reason.trim(),
      at: at,
    );
    db.absences.add(absence);
    db.audit.append(
      actor: session.userId,
      action: 'absence-recorded',
      docType: 'absence',
      docRef: absence.id,
      payload: {'employeeId': employeeId, 'day': dayKey},
      at: at,
    );
    return absence;
  }

  /// غيابات موظف — الأحدث أولاً.
  List<AbsenceRecord> absencesOf(String employeeId) {
    final list =
        db.absences.where((a) => a.employeeId == employeeId).toList()
          ..sort((a, b) => b.day.compareTo(a.day));
    return List.unmodifiable(list);
  }

  // ── الإجازات ──

  /// رصيد الإجازة السنوية المتبقي — الممنوح ناقص الإجازات السنوية
  /// المعتمدة غير الملغاة (int حصراً).
  int remainingAnnualLeave(String employeeId) {
    final employee = db.employees[employeeId];
    final granted = employee?.annualLeaveDays ?? 21;
    var used = 0;
    for (final leave in db.leaves) {
      if (leave.employeeId != employeeId) continue;
      if (leave.type != LeaveType.annual || leave.cancelled) continue;
      used += leave.days;
    }
    return granted - used;
  }

  /// اعتماد إجازة بنوعها — الأيام تُحسب تلقائياً من تاريخي البداية
  /// والنهاية (شامل الطرفين)، والإجازة السنوية تخصم من الرصيد وتُرفض
  /// إن لم يكفِ، وبدون راتب لا تخصم من الرصيد وتدخل خصم المسير.
  ///
  /// التوافق القديم: [days] و[unpaid] تقبلان الاستدعاء القديم مباشرة —
  /// إن غاب تاريخ النهاية فالأيام تحدد النهاية، و[unpaid] يحدد النوع
  /// إن لم يُمرَّر [type] صراحةً.
  LeaveState approveLeave({
    required UserSession session,
    required String employeeId,
    required DateTime from,
    required DateTime at,
    DateTime? to,
    LeaveType? type,
    String note = '',
    int? days,
    bool? unpaid,
  }) {
    Rbac.check(session, Permission.manageHr);
    _requireActive(employeeId);
    final fromDate = DateTime.utc(from.year, from.month, from.day);
    final toDate = to == null
        ? fromDate.add(Duration(days: (days ?? 1) - 1))
        : DateTime.utc(to.year, to.month, to.day);
    final resolvedType = type ??
        ((unpaid ?? false) ? LeaveType.unpaid : LeaveType.annual);
    if (toDate.isBefore(fromDate)) {
      throw ArgumentError('تاريخ النهاية يجب أن يكون بعد تاريخ البداية');
    }
    final resolvedDays = toDate.difference(fromDate).inDays + 1;
    if (resolvedType == LeaveType.annual) {
      final remaining = remainingAnnualLeave(employeeId);
      if (resolvedDays > remaining) {
        throw StateError('رصيد الإجازة السنوية لا يكفي — المتبقي $remaining '
            'يوم والمطلوب $resolvedDays يوم');
      }
    }
    final leave = LeaveState(
      id: 'LV-${db.nextSequence('leave')}',
      employeeId: employeeId,
      type: resolvedType,
      days: resolvedDays,
      unpaid: resolvedType == LeaveType.unpaid,
      from: fromDate,
      toDate: toDate,
      note: note.trim(),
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
        'type': resolvedType.name,
        'days': resolvedDays,
        'unpaid': leave.unpaid,
        'from': fromDate.toIso8601String(),
      },
      at: at,
    );
    return leave;
  }

  /// إلغاء إجازة معتمدة — السنوية تعود إلى الرصيد بعد الإلغاء.
  LeaveState cancelLeave({
    required UserSession session,
    required String leaveId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    final index = db.leaves.indexWhere((l) => l.id == leaveId);
    if (index == -1) {
      throw StateError('الإجازة غير موجودة — حدّث القائمة وأعد المحاولة');
    }
    final current = db.leaves[index];
    if (current.cancelled) {
      throw StateError('هذه الإجازة ملغاة مسبقاً');
    }
    final cancelled = LeaveState(
      id: current.id,
      employeeId: current.employeeId,
      type: current.type,
      days: current.days,
      unpaid: current.unpaid,
      from: current.from,
      toDate: current.toDate,
      note: current.note,
      cancelled: true,
      approvedBy: current.approvedBy,
      at: current.at,
    );
    db.leaves[index] = cancelled;
    db.audit.append(
      actor: session.userId,
      action: 'leave-cancelled',
      docType: 'leave',
      docRef: leaveId,
      payload: {'employeeId': current.employeeId, 'days': current.days},
      at: at,
    );
    return cancelled;
  }

  /// إجازات موظف — الأحدث أولاً.
  List<LeaveState> leavesOf(String employeeId) {
    final list =
        db.leaves.where((l) => l.employeeId == employeeId).toList()
          ..sort((a, b) => b.from.compareTo(a.from));
    return List.unmodifiable(list);
  }

  /// هل الموظف في إجازة معتمدة تغطي هذا اليوم؟ — لحالة «في إجازة».
  bool isOnLeaveToday(String employeeId, DateTime today) {
    final day = DateTime.utc(today.year, today.month, today.day);
    for (final leave in db.leaves) {
      if (leave.employeeId != employeeId || leave.cancelled) continue;
      final end = leave.toDate ?? leave.from;
      if (!day.isBefore(leave.from) && !day.isAfter(end)) return true;
    }
    return false;
  }

  // ── السلف من الصندوق ──

  /// سلفة من صندوق نقدٍ على حساب الموظف: قيد متوازن مدين
  /// `employee-advance-<id>` / دائن الصندوق، مع خفض رصيد الصندوق وتسجيل
  /// الدفعة الصادرة، وخطة سداد تقسيطية (N أشهر أو خصم كامل الشهر القادم).
  AdvanceState giveAdvance({
    required UserSession session,
    required String employeeId,
    required String registerId,
    required int amountMinor,
    required String memo,
    required DateTime at,
    int installments = 1,
  }) {
    Rbac.check(session, Permission.manageHr);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    if (installments < 1 || installments > 24) {
      throw ArgumentError('عدد أشهر التقسيط بين 1 و 24 شهراً');
    }
    final employee = _requireActive(employeeId);
    // الحد الأقصى للسلفة: ثلاثة أضعاف الراتب الشهري — حدود عادلة موثقة.
    final cap = employee.baseSalaryMinor * 3;
    if (amountMinor > cap) {
      throw StateError('قيمة السلفة تتجاوز الحد الأقصى المسموح '
          '(${_fmtMinor(cap)} ${employee.currency}) — الحد ثلاثة أضعاف '
          'الراتب الشهري');
    }
    final register = db.cashRegisters[registerId];
    if (register == null || register.isDeleted) {
      throw StateError('الصندوق غير موجود أو معطل — اختر صندوقاً نشطاً');
    }
    if (register.currencyCode != employee.currency) {
      throw StateError('عملة الصندوق (${register.currencyCode}) تخالف عملة '
          'راتب الموظف (${employee.currency}) — اختر الصندوق المناسب');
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
      installments: installments,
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
        'installments': installments,
        'memo': memo,
      },
      at: at,
    );
    return advance;
  }

  // ── مسيوب الأجور التلقائي ──

  /// أيام الإجازات غير المدفوعة المعتمدة داخل شهر معين لموظف.
  int _unpaidLeaveDaysInMonth(String employeeId, DateTime periodMonth) {
    var unpaidDays = 0;
    for (final leave in db.leaves) {
      if (leave.employeeId != employeeId || !leave.unpaid || leave.cancelled) {
        continue;
      }
      if (leave.from.year == periodMonth.year &&
          leave.from.month == periodMonth.month) {
        unpaidDays += leave.days;
      }
    }
    return unpaidDays;
  }

  /// القسط المستحق من السلف لهذا الموظف في المسيوب القادم — اجتياز
  /// السلف بالترتيب، ولكل سلفة القسط الشهري المخطط محدوداً بالمتبقي
  /// وبميزانية الصافي (int حصراً بلا double).
  ({int deduction, Map<String, int> portions}) _planAdvanceDeduction(
      String employeeId, int budgetMinor) {
    final outstanding = advanceOutstanding(employeeId);
    var budget = budgetMinor < outstanding ? budgetMinor : outstanding;
    final portions = <String, int>{};
    var total = 0;
    if (budget <= 0) {
      return (deduction: 0, portions: portions);
    }
    final advances =
        advancesOf(employeeId).reversed.toList(); // الأقدم أولاً بالترتيب
    for (final a in advances) {
      if (budget <= 0) break;
      final remaining = a.remainingMinor;
      if (remaining <= 0) continue;
      var portion = a.monthlyInstallmentMinor;
      if (portion > remaining) portion = remaining;
      if (portion > budget) portion = budget;
      if (portion <= 0) continue;
      portions[a.id] = portion;
      budget -= portion;
      total += portion;
    }
    return (deduction: total, portions: portions);
  }

  /// تنفيذ إقساط السلف المسجلة في الخطة — يستبدل سجلات السلف بالمتبقي
  /// الجديد داخل المعاملة الذرّية نفسها.
  void _settleAdvancePortions(String employeeId, Map<String, int> portions) {
    for (var i = 0; i < db.advances.length; i++) {
      final a = db.advances[i];
      final portion = portions[a.id];
      if (portion == null || portion <= 0) continue;
      db.advances[i] = AdvanceState(
        id: a.id,
        employeeId: a.employeeId,
        registerId: a.registerId,
        amountMinor: a.amountMinor,
        memo: a.memo,
        actor: a.actor,
        at: a.at,
        installments: a.installments,
        settledMinor: a.settledMinor + portion,
      );
    }
  }

  /// معاينة مسير الرواتب لشهر — لكل موظف نشط: الأساسي والبدلات والخصومات
  /// وخصم الإجازة بدون راتب وقسط السلفة والصافي (قراءة فقط بلا كتابة).
  List<PayrollPreviewRow> payrollPreview(DateTime periodMonth) {
    final rows = <PayrollPreviewRow>[];
    for (final e in activeEmployees()) {
      final unpaidDays = _unpaidLeaveDaysInMonth(e.id, periodMonth);
      final unpaidDeduction = unpaidDays * e.fullDailyRateMinor;
      final gross = e.baseSalaryMinor + e.allowancesTotalMinor;
      final netBeforeAdvance =
          gross - e.fixedDeductionsMinor - unpaidDeduction;
      final plan = _planAdvanceDeduction(e.id, netBeforeAdvance > 0
          ? netBeforeAdvance
          : 0);
      rows.add(PayrollPreviewRow(
        employee: e,
        baseMinor: e.baseSalaryMinor,
        allowancesMinor: e.allowancesTotalMinor,
        fixedDeductionsMinor: e.fixedDeductionsMinor,
        unpaidLeaveDays: unpaidDays,
        unpaidLeaveDeductionMinor: unpaidDeduction,
        advanceInstallmentMinor: plan.deduction,
        netMinor: netBeforeAdvance - plan.deduction,
      ));
    }
    return rows;
  }

  /// تحقق قراءة فقط: هل مسير الشهر صادر مسبقاً (منع التكرار قبل المعاينة)؟
  /// يعيد قائمة معرّفات الموظفين المصروفين مسبقاً — فارغة تعني لا تكرار.
  List<String> alreadyPaidEmployees(DateTime periodMonth) {
    final period =
        '${periodMonth.year}-${periodMonth.month.toString().padLeft(2, '0')}';
    final paid = <String>[];
    for (final e in activeEmployees()) {
      if (db.payrollRuns.containsKey('${e.id}:$period')) paid.add(e.id);
    }
    return paid;
  }

  /// مسيوب راتب شهر لموظف واحد بقيد متوازن واحد:
  /// الصافي = الأساسي + البدلات − الخصومات الثابتة − (أيام الإجازات غير
  /// المدفوعة داخل الشهر × الأجر اليومي الكامل). السلفة القائمة تُخصم من
  /// الصافي حصراً وفق خطة التقسيط، والباقي نقدياً من الصندوق. مسيوب واحد
  /// لكل موظف في الشهر — التكرار يرفض.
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
    periods.assertEditable(
        DateTime.utc(periodMonth.year, periodMonth.month, 1));
    final key = '$employeeId:$period';
    if (db.payrollRuns.containsKey(key)) {
      throw StateError('مسير شهر $period لهذا الموظف صادر مسبقاً — لا تكرار');
    }

    final unpaidDays = _unpaidLeaveDaysInMonth(employeeId, periodMonth);
    final unpaidDeduction = unpaidDays * employee.fullDailyRateMinor;
    final gross = employee.baseSalaryMinor + employee.allowancesTotalMinor;
    final net = gross - employee.fixedDeductionsMinor - unpaidDeduction;
    if (net <= 0) {
      throw StateError('صافي راتب «${employee.name}» عن $period صفر أو سالب '
          'بعد الخصومات — راجع البدلات والإجازات والخصومات');
    }

    final plan = _planAdvanceDeduction(employeeId, net);
    final advanceDeduction = plan.deduction;
    final cashPaid = net - advanceDeduction;
    if (cashPaid > 0) {
      if (registerId == null || registerId.trim().isEmpty) {
        throw ArgumentError('صندوق الصرف إلزامي عند وجود جزء نقدي');
      }
      final register = db.cashRegisters[registerId];
      if (register == null || register.isDeleted) {
        throw StateError('الصندوق غير موجود أو معطل — اختر صندوقاً نشطاً');
      }
      if (register.currencyCode != employee.currency) {
        throw StateError('عملة الصندوق (${register.currencyCode}) تخالف عملة '
            'راتب الموظف (${employee.currency}) — اختر الصندوق المناسب');
      }
      if (register.balanceMinor < cashPaid) {
        throw StateError('رصيد الصندوق لا يكفي — المتاح '
            '${_fmtMinor(register.balanceMinor)} والمطلوب '
            '${_fmtMinor(cashPaid)}');
      }
    }

    final id = 'PAY-${db.nextSequence('payroll')}';
    final lines = <JournalLine>[
      JournalLine(
        account: 'expense-salary',
        debitMinor: net,
        branchId: employee.branchId,
        warehouseId: employee.warehouseId,
        memo: 'مسيوب راتب $period للموظف $employeeId '
            '(صافي بعد $unpaidDays يوم إجازة بدون راتب)',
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
    if (advanceDeduction > 0) {
      _settleAdvancePortions(employeeId, plan.portions);
    }
    final result = PayrollResult(
      id: id,
      employeeId: employeeId,
      period: period,
      grossMinor: employee.baseSalaryMinor,
      allowancesMinor: employee.allowancesTotalMinor,
      fixedDeductionsMinor: employee.fixedDeductionsMinor,
      unpaidLeaveDeductionMinor: unpaidDeduction,
      netMinor: net,
      advanceDeductionMinor: advanceDeduction,
      cashPaidMinor: cashPaid,
      registerId: cashPaid > 0 ? registerId : null,
      paidAt: at,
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

  /// تشغيل مسير رواتب كامل لشهر — كل الموظفين النشطين في معاملة ذرّية
  /// واحدة: منع التكرار (مسير لكل موظف في الشهر مرة واحدة)، التحقق من
  /// رصيد الصندوق للإجمالي النقدي مسبقاً، قيد متوازن لكل موظف، تسوية
  /// أقساط السلف، وسجل مسير في قائمة المسيورات.
  PayrollBatchState runPayrollBatch({
    required UserSession session,
    required DateTime periodMonth,
    required String registerId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageHr);
    final period =
        '${periodMonth.year}-${periodMonth.month.toString().padLeft(2, '0')}';
    periods.assertEditable(
        DateTime.utc(periodMonth.year, periodMonth.month, 1));
    final register = db.cashRegisters[registerId];
    if (register == null || register.isDeleted) {
      throw StateError('الصندوق غير موجود أو معطل — اختر صندوقاً نشطاً');
    }
    final employees = activeEmployees();
    if (employees.isEmpty) {
      throw StateError('لا موظفين نشطين — سجّل موظفاً أولاً');
    }
    // منع التكرار: أي موظف نشط صُرف مسيره لهذا الشهر يرفض المسير كاملاً.
    final duplicated = <String>[];
    for (final e in employees) {
      if (db.payrollRuns.containsKey('${e.id}:$period')) {
        duplicated.add('${e.name} (${e.id})');
      }
    }
    if (duplicated.isNotEmpty) {
      throw StateError('مسير شهر $period صادر مسبقاً — لا تكرار '
          '(الموظفون المصروفون: ${duplicated.join('، ')})');
    }
    // عملة الصندوق تُطابق عملة راتب كل الموظفين.
    for (final e in employees) {
      if (e.currency != register.currencyCode) {
        throw StateError('عملة راتب «${e.name}» (${e.currency}) تخالف عملة '
            'الصندوق (${register.currencyCode}) — لا مسير مختلط العملات');
      }
    }
    // المعاينة الذرّية: احسب كل الموظفين تحقق الأرصدة قبل أي كتابة —
    // الصافي المعروض (بعد قسط السلفة) هو النقدي المطلوب من الصندوق.
    final rows = payrollPreview(periodMonth);
    var totalCash = 0;
    var totalNet = 0;
    for (final row in rows) {
      final beforeAdvance = row.baseMinor +
          row.allowancesMinor -
          row.fixedDeductionsMinor -
          row.unpaidLeaveDeductionMinor;
      if (beforeAdvance <= 0) {
        throw StateError('صافي راتب «${row.employee.name}» صفر أو سالب بعد '
            'الخصومات — راجع البدلات والإجازات والخصومات قبل التشغيل');
      }
      totalCash += row.netMinor;
      totalNet += beforeAdvance;
    }
    if (register.balanceMinor < totalCash) {
      throw StateError('رصيد الصندوق لا يكفي لتشغيل المسير — المتاح '
          '${_fmtMinor(register.balanceMinor)} والمطلوب ${_fmtMinor(totalCash)}');
    }

    // التنفيذ: مسيوب لكل موظف بنفس المنطق الموحّد (قيد متوازن لكل واحد)
    // — الموظف الذي يساوي قسط سلفته صافي راتبه يُسوّى بلا سحب نقدي.
    final lines = <PayrollResult>[];
    var totalAdvance = 0;
    for (final row in rows) {
      final result = runPayroll(
        session: session,
        employeeId: row.employee.id,
        periodMonth: periodMonth,
        registerId: registerId,
        at: at,
      );
      lines.add(result);
      totalAdvance += result.advanceDeductionMinor;
    }
    final totalCashPaid =
        lines.fold<int>(0, (sum, r) => sum + r.cashPaidMinor);
    final batch = PayrollBatchState(
      id: 'PRB-${db.nextSequence('payrollBatch')}',
      period: period,
      registerId: registerId,
      employeeCount: lines.length,
      totalNetMinor: totalNet,
      totalAdvanceMinor: totalAdvance,
      totalCashMinor: totalCashPaid,
      lines: List.unmodifiable(lines),
      actor: session.userId,
      at: at,
    );
    db.payrollBatches.add(batch);
    db.audit.append(
      actor: session.userId,
      action: 'payroll-batch-run',
      docType: 'payroll-batch',
      docRef: batch.id,
      payload: {
        'period': period,
        'registerId': registerId,
        'employeeCount': lines.length,
        'totalNetMinor': totalNet,
        'totalAdvanceMinor': totalAdvance,
        'totalCashMinor': totalCashPaid,
      },
      at: at,
    );
    return batch;
  }

  /// قائمة المسيورات السابقة — الأحدث أولاً.
  List<PayrollBatchState> payrollHistory() {
    final list = db.payrollBatches.toList()..sort((a, b) => b.at.compareTo(a.at));
    return List.unmodifiable(list);
  }

  String _dayKeyOf(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  /// تنسيق مبلغ للعرض داخل رسائل الخدمة — عرض حصراً والقيم int مخزنة.
  String _fmtMinor(int minor) =>
      '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}';

  /// فحص قيمة غير سالبة (بدلات وخصومات) — null مقبولة أي لم تُمرَّر.
  void _requireNonNegative(int? value, String labelAr) {
    if (value == null) return;
    if (value < 0) {
      throw ArgumentError('$labelAr لا يكون سالباً');
    }
  }

  EmployeeState _requireActive(String employeeId) {
    final employee = db.employees[employeeId];
    if (employee == null) {
      throw StateError('الموظف غير موجود — حدّث القائمة وأعد المحاولة');
    }
    if (employee.isDeleted) {
      throw DeletedEntityException(
          'employee', employeeId, employee.deletion.deletedReason ?? '');
    }
    return employee;
  }
}
