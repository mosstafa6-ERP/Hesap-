/// بوابة الموارد البشرية 2026 — قسم HR كامل على مقاس الهاتف المرجعي
/// 360×800 حصراً، يغطي السيناريوهات العشرة الإلزامية:
///
/// 1) تسجيل موظف من الواجهة ثم ظهوره في القائمة بالبحث والفلترة.
/// 2) تسجيل حضور بمنتقي التاريخ/الوقت (بلا أي حقل دقائق 0-1439) ونجاح
///    العملية وحساب الساعات.
/// 3) منع تكرار الحضور لنفس اليوم برسالة عربية واضحة.
/// 4) اعتماد إجازة سنوية تخصم من الرصيد، وإجازة بدون راتب لا تخصم،
///    وإلغاء يعيد الرصيد، ورفض تجاوز الرصيد.
/// 5) صرف سلفة من صندوق ل.س يخصم من الصندوق ويزيد رصيد سلفة الموظف
///    ويظهر المتبقي، بخطة تقسيط محسوبة بالأعداد الصحيحة حصراً.
/// 6) تشغيل مسير رواتب: منع التكرار، التحقق من رصيد الصندوق، خصم قسط
///    السلفة، قيد متوازن، الظهور في سجل المسيرات، وفتح قسيمة الراتب.
/// 7) منع تعطيل موظف عليه سلفة متبقية برسالة عربية توضح المبلغ.
/// 8) إخفاء قسم HR عن الكاشير وأمين المخزن وإظهاره للمدير والمحاسب
///    ودور الموارد البشرية، ورفض الخدمة لغير المصرّح.
/// 9) ملخص الحضور الشهري والغياب بيوم وسبب.
/// 10) لا نصوص تقنية على واجهة التاجر إطلاقاً.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/hr_screen.dart';
import 'package:hisab_core/hisab_core.dart';

/// مقاس الهاتف المرجعي — كل اختبارات هذه البوابة عليه حصراً.
const Size kPhoneSize = Size(360, 800);

DateTime _utc(int year, int month, int day) => DateTime.utc(year, month, day);

/// حالة جاهزة فعلياً — التهيئة بتوقيت حقيقي عبر runAsync.
Future<AppState> _readyState(WidgetTester tester) async {
  final state = AppState();
  await tester.runAsync(() => state.initialize());
  return state;
}

/// حالة بافتتاحية مالية مبسطة: صندوق ل.س جاهز للسلف والمسيورات —
/// للاختبارات الخالصة (test) التي لا تمرر إقلاع التطبيق الكامل.
AppState _stateWithRegister() {
  final state = AppState();
  state.cash.createRegister(
    session: state.session,
    id: 'R-SYP',
    name: 'صندوق الليرة',
    currencyCode: 'SYP',
    openingBalanceMinor: 500000000,
    branchId: 1,
    warehouseId: 1,
    at: DateTime.utc(2026, 1, 1),
  );
  return state;
}

/// ضخ محدود بدل pumpAndSettle — حتمي وآمن مع كل الحركات القصيرة.
Future<void> _frame(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 160));
  await tester.pump(const Duration(milliseconds: 160));
}

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = kPhoneSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// النصوص التقنية المحظورة على واجهة الموارد البشرية — لا ظهور إطلاقاً.
const List<String> kForbiddenHrTexts = [
  'دقيقة الدخول',
  'دقيقة الخروج',
  '0-1439',
  '0–1439',
  '(0-1439)',
  'PermissionDeniedException',
  'manageHr',
  'الرفض في طبقة الخدمة',
];

void _expectNoTechnicalTexts(WidgetTester tester) {
  for (final t in kForbiddenHrTexts) {
    expect(find.textContaining(t), findsNothing,
        reason: 'نص تقني محظور على واجهة الموارد البشرية: «$t»');
  }
}

Color? _lastSnackColor(WidgetTester tester) {
  final snacks = find.byType(SnackBar);
  if (snacks.evaluate().isEmpty) return null;
  return tester.widget<SnackBar>(snacks.last).backgroundColor;
}

/// موظف جاهز بصندوق ل.س — أساس السيناريوهات المالية.
EmployeeState _seedEmployee(AppState state,
    {String name = 'أحمد البائع',
    int salaryMinor = 2000000,
    String department = 'المبيعات'}) {
  return state.hrService.createEmployee(
    session: state.session,
    name: name,
    position: 'بائع',
    baseSalaryMinor: salaryMinor,
    currency: 'SYP',
    department: department,
    phone: '0999111222',
    at: _utc(2026, 1, 5),
  );
}

void main() {
  group('السيناريو 1 — تسجيل موظف من الواجهة وظهوره بالبحث والفلترة',
      () {
    testWidgets('نموذج التسجيل يحفظ الموظف ويظهر في القائمة والبحث يعمل',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      // الحالة الفارغة العربية الواضحة أولاً.
      expect(find.text('لا موظفين مسجلين بعد'), findsOneWidget);

      // فتح نموذج تسجيل الموظف من الزر الرئيسي.
      await tester.tap(find.byKey(const ValueKey('hr-add-employee')));
      await _frame(tester);

      await tester.enterText(
          find.byKey(const ValueKey('hr-form-name')), 'سعاد المديرة');
      await tester.enterText(
          find.byKey(const ValueKey('hr-form-position')), 'مديرة فرع');
      final saveFinder =
          find.byKey(const ValueKey('hr-form-save')).first;
      await tester.ensureVisible(saveFinder);
      await _frame(tester);
      await tester.enterText(
          find.byKey(const ValueKey('hr-form-salary')), '2500000');
      await _frame(tester);
      await tester.tap(saveFinder);
      await _frame(tester);
      await tester.pump(const Duration(milliseconds: 300));

      // الموظف ظهر في القائمة برقمه الوظيفي.
      expect(find.textContaining('سعاد المديرة'), findsWidgets);
      expect(find.textContaining('EMP-000001'), findsWidgets);
      expect(_lastSnackColor(tester), Colors.green.shade700,
          reason: 'نجاح التسجيل SnackBar أخضر');
      _expectNoTechnicalTexts(tester);
    });

    testWidgets('البحث والفلترة بالحالة تعملان على القائمة', (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      _seedEmployee(state, name: 'أحمد البائع');
      _seedEmployee(state, name: 'ليلى المحاسبة', department: 'الحسابات');
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      expect(find.textContaining('أحمد البائع'), findsWidgets);
      expect(find.textContaining('ليلى المحاسبة'), findsWidgets);

      // البحث بالاسم.
      await tester.enterText(find.byKey(const ValueKey('hr-search')), 'ليلى');
      await _frame(tester);
      expect(find.textContaining('ليلى المحاسبة'), findsWidgets);
      expect(find.textContaining('أحمد البائع'), findsNothing);

      // البحث بالرقم الوظيفي.
      await tester.enterText(
          find.byKey(const ValueKey('hr-search')), 'EMP-000001');
      await _frame(tester);
      expect(find.textContaining('أحمد البائع'), findsWidgets);

      // البحث بالهاتف.
      await tester.enterText(
          find.byKey(const ValueKey('hr-search')), '0999111222');
      await _frame(tester);
      expect(find.textContaining('أحمد البائع'), findsWidgets);

      // بحث بلا نتائج → رسالة عربية واضحة.
      await tester.enterText(
          find.byKey(const ValueKey('hr-search')), 'غير-موجود');
      await _frame(tester);
      expect(find.text('لا نتائج مطابقة للبحث أو الفلترة'), findsOneWidget);

      // فلتر «المبيعات» بالقسم.
      await tester.enterText(find.byKey(const ValueKey('hr-search')), '');
      await _frame(tester);
      final deptChip = find.byKey(
          ValueKey('hr-dept-${'المبيعات'.hashCode.abs()}'));
      await tester.tap(deptChip);
      await _frame(tester);
      expect(find.textContaining('أحمد البائع'), findsWidgets);
      expect(find.textContaining('ليلى المحاسبة'), findsNothing);
    });

    test('تعديل الموظف من الخدمة يحفظ السجلات التاريخية ويحدّث البيانات',
        () {
      final state = AppState();
      final emp = _seedEmployee(state);
      final att = state.hrService.recordAttendance(
        session: state.session,
        employeeId: emp.id,
        day: _utc(2026, 3, 10),
        checkInMinutes: 480,
        checkOutMinutes: 960,
        at: _utc(2026, 3, 10),
      );
      final updated = state.hrService.updateEmployee(
        session: state.session,
        employeeId: emp.id,
        name: 'أحمد البائع المُرقّى',
        position: 'مشرف مبيعات',
        baseSalaryMinor: 3000000,
        at: _utc(2026, 3, 11),
      );
      expect(updated.name, 'أحمد البائع المُرقّى');
      expect(updated.position, 'مشرف مبيعات');
      expect(updated.baseSalaryMinor, 3000000);
      // السجل التاريخي للحضور لا يتأثر إطلاقاً.
      expect(state.hrService.attendanceOf(emp.id).first.workedMinutes,
          att.workedMinutes);
      expect(state.db.employees[emp.id]!.name, 'أحمد البائع المُرقّى');
      // سطر تدقيق التعديل مسجّل.
      expect(
        state.db.audit.rows.any((r) => r.action == 'employee-updated'),
        isTrue,
      );
    });
  });

  group('السيناريو 2 و 3 — الحضور بمنتقي الوقت وحساب الساعات ومنع التكرار',
      () {
    testWidgets('نافذة الحضور بلا حقول دقائق 0-1439 و«حضور الآن» تنجح',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final emp = _seedEmployee(state);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      await tester.tap(find.byKey(ValueKey('hr-att-${emp.id}')));
      await _frame(tester);

      // لا حقول «دقيقة الدخول/الخروج» ولا الرقم 1439 على النافذة إطلاقاً.
      _expectNoTechnicalTexts(tester);
      expect(find.textContaining('دقيقة'), findsNothing);

      // زر «حضور الآن» يسجّل الدخول بلحظة الضغط بضغطة واحدة.
      await tester.tap(find.byKey(const ValueKey('hr-att-now')));
      await tester.pump(const Duration(milliseconds: 300));
      await _frame(tester);

      expect(find.textContaining('سُجّل الحضور'), findsOneWidget,
          reason: 'تسجيل الحضور اللحظي نجح برسالة عربية واضحة');
      expect(_lastSnackColor(tester), Colors.green.shade700,
          reason: 'النجاح أخضر حصراً');
      // الحضور مسجّل فعلاً في المخزن.
      expect(state.hrService.attendanceOf(emp.id).length, 1);
      expect(state.hrService.attendanceOf(emp.id).first.isOngoing, isTrue);
      // إفناء إشعار النجاح (3 ثوانٍ) قبل أي نقر لاحق — لا حجب أزرار.
      await tester.pump(const Duration(seconds: 4));
      await _frame(tester);
    });

    testWidgets('تكرار الحضور لنفس اليوم يُرفض برسالة عربية واضحة',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final emp = _seedEmployee(state);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      await tester.tap(find.byKey(ValueKey('hr-att-${emp.id}')));
      await _frame(tester);
      await tester.tap(find.byKey(const ValueKey('hr-att-now')));
      await tester.pump(const Duration(milliseconds: 300));
      await _frame(tester);

      // محاولة تكرار الحضور لنفس اليوم.
      // إفناء إشعار النجاح الأول (3 ثوانٍ) أولاً — لا حجب أزرار البطاقة.
      await tester.pump(const Duration(seconds: 4));
      await _frame(tester);
      await tester.tap(find.byKey(ValueKey('hr-att-${emp.id}')));
      await _frame(tester);
      await tester.tap(find.byKey(const ValueKey('hr-att-now')));
      await tester.pump(const Duration(milliseconds: 300));
      await _frame(tester);

      expect(find.textContaining('مسبقاً'), findsOneWidget,
          reason: 'منع تكرار الحضور برسالة عربية واضحة');
      expect(_lastSnackColor(tester), Colors.red.shade700,
          reason: 'الرفض أحمر حصراً');
      // ما زال سجل حضور واحد حصراً لهذا اليوم.
      expect(state.hrService.attendanceOf(emp.id).length, 1);
    });

    test('حساب ساعات العمل والتأخير والملخص الشهري من أوقات حقيقية', () {
      final state = AppState();
      final emp = _seedEmployee(state);
      // يوم كامل 08:00 → 16:30 = 8.5 ساعة بلا تأخير.
      final onTime = state.hrService.recordAttendance(
        session: state.session,
        employeeId: emp.id,
        day: _utc(2026, 3, 2),
        checkInMinutes: 480,
        checkOutMinutes: 990,
        at: DateTime.utc(2026, 3, 2, 16),
      );
      expect(onTime.workedMinutes, 510);
      expect(onTime.isLate(), isFalse);
      // يوم متأخر 09:20 → 17:20 مع دقائق تأخير 80 عن بداية الدوام 08:00.
      final late = state.hrService.recordAttendance(
        session: state.session,
        employeeId: emp.id,
        day: _utc(2026, 3, 3),
        checkInMinutes: 560,
        checkOutMinutes: 1040,
        at: DateTime.utc(2026, 3, 3, 17),
      );
      expect(late.workedMinutes, 480);
      expect(late.isLate(), isTrue);
      final summary = state.hrService.monthlyAttendanceSummary(
          emp.id, DateTime(2026, 3, 1));
      expect(summary.presentDays, 2);
      expect(summary.lateDays, 1);
      expect(summary.totalMinutes, 990);
    });
  });

  group('السيناريو 4 — الإجازات بأنواعها والرصيد السنوي', () {
    test('السنوية تخصم من الرصيد والبدون راتب لا تخصم والإلغاء يعيد',
        () {
      final state = AppState();
      final emp = _seedEmployee(state);
      expect(state.hrService.remainingAnnualLeave(emp.id), 21);

      final annual = state.hrService.approveLeave(
        session: state.session,
        employeeId: emp.id,
        from: _utc(2026, 3, 1),
        to: _utc(2026, 3, 4),
        type: LeaveType.annual,
        at: _utc(2026, 2, 20),
      );
      expect(annual.days, 4, reason: 'الأيام تُحسب تلقائياً شاملة الطرفين');
      expect(state.hrService.remainingAnnualLeave(emp.id), 17);

      final unpaid = state.hrService.approveLeave(
        session: state.session,
        employeeId: emp.id,
        from: _utc(2026, 3, 10),
        to: _utc(2026, 3, 11),
        type: LeaveType.unpaid,
        note: 'ظرف خاص',
        at: _utc(2026, 2, 21),
      );
      expect(unpaid.unpaid, isTrue);
      expect(unpaid.days, 2);
      expect(state.hrService.remainingAnnualLeave(emp.id), 17,
          reason: 'الإجازة بدون راتب لا تخصم من الرصيد السنوي');

      final sick = state.hrService.approveLeave(
        session: state.session,
        employeeId: emp.id,
        from: _utc(2026, 3, 20),
        to: _utc(2026, 3, 21),
        type: LeaveType.sick,
        at: _utc(2026, 2, 22),
      );
      expect(sick.days, 2);
      expect(state.hrService.remainingAnnualLeave(emp.id), 17,
          reason: 'المرضية لا تخصم من الرصيد السنوي');

      // تجاوز الرصيد يُرفض برسالة عربية واضحة.
      expect(
        () => state.hrService.approveLeave(
          session: state.session,
          employeeId: emp.id,
          from: _utc(2026, 4, 1),
          to: _utc(2026, 4, 18),
          type: LeaveType.annual,
          at: _utc(2026, 2, 23),
        ),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('رصيد الإجازة السنوية لا يكفي'))),
      );

      // إلغاء السنوية يعيد الرصيد.
      state.hrService.cancelLeave(
          session: state.session, leaveId: annual.id, at: _utc(2026, 2, 24));
      expect(state.hrService.remainingAnnualLeave(emp.id), 21);
      expect(
          state.hrService.leavesOf(emp.id).firstWhere((l) => l.id == annual.id).statusAr,
          'ملغاة');
    });

    testWidgets('نافذة الإجازة تحسب الأيام تلقائياً وتعرض الرصيد',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final emp = _seedEmployee(state);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      await tester.tap(find.byKey(ValueKey('hr-leave-${emp.id}')));
      await _frame(tester);

      expect(find.textContaining('الرصيد السنوي المتبقي'), findsOneWidget);
      expect(find.textContaining('عدد الأيام'), findsOneWidget);

      // اعتماد إجازة بلا راتب بالنوع الافتراضي للتواريخ (اليوم).
      await tester.tap(find.byKey(const ValueKey('hr-leave-type-unpaid')));
      await _frame(tester);
      final approveFinder =
          find.byKey(const ValueKey('hr-leave-approve')).first;
      await tester.ensureVisible(approveFinder);
      await _frame(tester);
      await tester.tap(approveFinder);
      await tester.pump(const Duration(milliseconds: 300));
      await _frame(tester);

      expect(find.textContaining('اعتُمدت إجازة بدون راتب'), findsOneWidget);
      expect(state.hrService.remainingAnnualLeave(emp.id), 21,
          reason: 'بدون راتب لا تخصم من الرصيد');
      _expectNoTechnicalTexts(tester);
    });
  });

  group('السيناريو 5 — السلف من الصندوق بخطة السداد والمتبقي', () {
    test('صرف سلفة يخصم الصندوق ويزيد دين الموظف والقسط محسوب صحيحاً',
        () {
      final state = _stateWithRegister();
      final emp = _seedEmployee(state);
      final balanceBefore =
          state.db.cashRegisters['R-SYP']!.balanceMinor;
      final adv = state.hrService.giveAdvance(
        session: state.session,
        employeeId: emp.id,
        registerId: 'R-SYP',
        amountMinor: 2000000,
        memo: 'ظرف عائلي',
        at: _utc(2026, 3, 5),
        installments: 3,
      );
      expect(adv.installments, 3);
      expect(adv.remainingMinor, 2000000);
      // الصندوق خُصم فعلياً.
      expect(state.db.cashRegisters['R-SYP']!.balanceMinor,
          balanceBefore - 2000000);
      // دين الموظف من القيود حصراً.
      expect(state.hrService.advanceOutstanding(emp.id), 2000000);
      // القسط الشهري 2,000,000 ÷ 3 = 666,667 (تقريب لأعلى — int حصراً).
      expect(adv.monthlyInstallmentMinor, 666667);
      // القيد المتوازن للسلفة موجود.
      expect(
        state.db.journalEntries.any((je) =>
            je.lines.any((l) =>
                l.account == 'employee-advance-${emp.id}' &&
                l.debitMinor == 2000000) &&
            je.lines.any((l) =>
                l.account.startsWith('cash-SYP') &&
                l.creditMinor == 2000000)),
        isTrue,
      );
    });

    testWidgets('رصيد السلفة المتبقي يظهر على بطاقة الموظف', (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final emp = _seedEmployee(state);
      state.hrService.giveAdvance(
        session: state.session,
        employeeId: emp.id,
        registerId: 'R-SYP',
        amountMinor: 1500000,
        memo: 'سلفة الاختبار',
        at: _utc(2026, 3, 5),
        installments: 1,
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      expect(find.textContaining('رصيد السلفة: 15,000.00 ل.س'),
          findsOneWidget,
          reason: 'المتبقي يظهر مباشرة على بطاقة الموظف');
      _expectNoTechnicalTexts(tester);
    });
  });

  group('السيناريو 6 — مسير الرواتب الكامل بمعاينة وقسائم وسجل', () {
    AppState _twoEmployeesWithAdvance() {
      final state = _stateWithRegister();
      final a = _seedEmployee(state, name: 'أحمد الأول');
      _seedEmployee(state, name: 'باسل الثاني', salaryMinor: 1000000);
      state.hrService.giveAdvance(
        session: state.session,
        employeeId: a.id,
        registerId: 'R-SYP',
        amountMinor: 2000000,
        memo: 'سلفة المسير',
        at: _utc(2026, 3, 1),
        installments: 3,
      );
      return state;
    }

    test('المعاينة تحسب الصافي بعد قسط السلفة والتنفيذ ذرّي متوازن',
        () {
      final state = _twoEmployeesWithAdvance();
      final rows = state.hrService.payrollPreview(DateTime(2026, 3, 1));
      expect(rows.length, 2);
      // أحمد: 2,000,000 − قسط 666,667 = 1,333,333 نقدي.
      final ahmad = rows.firstWhere((r) => r.employee.name == 'أحمد الأول');
      expect(ahmad.advanceInstallmentMinor, 666667);
      expect(ahmad.netMinor, 1333333);
      // باسل: بلا سلفة → نقدي 1,000,000.
      final basel = rows.firstWhere((r) => r.employee.name == 'باسل الثاني');
      expect(basel.advanceInstallmentMinor, 0);
      expect(basel.netMinor, 1000000);
      expect(state.hrService.alreadyPaidEmployees(DateTime(2026, 3, 1)),
          isEmpty);

      final balanceBefore =
          state.db.cashRegisters['R-SYP']!.balanceMinor;
      final batch = state.hrService.runPayrollBatch(
        session: state.session,
        periodMonth: DateTime(2026, 3, 1),
        registerId: 'R-SYP',
        at: DateTime.utc(2026, 3, 31, 10),
      );
      expect(batch.employeeCount, 2);
      // الإجمالي المستحق: 2,000,000 + 1,000,000 — والنقدي بعد قسط السلفة
      // 2,333,333 والسلفة المسددة 666,667 (المجموع متوازن حصراً).
      expect(batch.totalNetMinor, 3000000);
      expect(batch.totalAdvanceMinor, 666667);
      expect(batch.totalCashMinor, 2333333);
      expect(state.db.cashRegisters['R-SYP']!.balanceMinor,
          balanceBefore - 2333333);
      // مسيوب لكل موظف — لا تكرار مستقبلاً.
      expect(state.db.payrollRuns.length, 2);
      expect(state.hrService.alreadyPaidEmployees(DateTime(2026, 3, 1)),
          isNotEmpty);
      // سلفة أحمد سُوّيت بالقسط.
      expect(
        state.hrService.advancesOf(batch.lines.first.employeeId)
            .firstWhere((a) => a.amountMinor == 2000000)
            .settledMinor,
        666667,
      );
      // القيود متوازنة حصراً (مصروف رواتب / سلف / صندوق نقدي).
      var debit = 0;
      var credit = 0;
      for (final je in state.db.journalEntries) {
        for (final l in je.lines) {
          debit += l.debitMinor;
          credit += l.creditMinor;
        }
      }
      expect(debit, credit, reason: 'قيد مزدوج متوازن إلزامي');
      // سطر تدقيق المسير الكامل.
      expect(
        state.db.audit.rows.any((r) => r.action == 'payroll-batch-run'),
        isTrue,
      );
      // التكرار يُرفض برسالة عربية.
      expect(
        () => state.hrService.runPayrollBatch(
          session: state.session,
          periodMonth: DateTime(2026, 3, 1),
          registerId: 'R-SYP',
          at: _utc(2026, 4, 1),
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
            contains('صادر مسبقاً'))),
      );
    });

    test('رصيد الصندوق غير الكافي يُرفض قبل التنفيذ برسالة عربية', () {
      final state = _twoEmployeesWithAdvance();
      state.cash.createRegister(
        session: state.session,
        id: 'R2-SYP',
        name: 'صندوق صغير',
        currencyCode: 'SYP',
        openingBalanceMinor: 100,
        branchId: 1,
        warehouseId: 1,
        at: _utc(2026, 3, 1),
      );
      expect(
        () => state.hrService.runPayrollBatch(
          session: state.session,
          periodMonth: DateTime(2026, 3, 1),
          registerId: 'R2-SYP',
          at: DateTime.utc(2026, 3, 31, 10),
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
            contains('رصيد الصندوق لا يكفي'))),
      );
      // ما زال لا مسيوبات — الرفض قبل أي كتابة.
      expect(state.db.payrollRuns, isEmpty);
    });

    test('الشهر المقفل محاسبياً يُرفض برسالة عربية واضحة', () {
      final state = _twoEmployeesWithAdvance();
      state.periods.closePeriod('2026-03');
      expect(
        () => state.hrService.runPayrollBatch(
          session: state.session,
          periodMonth: DateTime(2026, 3, 1),
          registerId: 'R-SYP',
          at: DateTime.utc(2026, 3, 31, 10),
        ),
        throwsA(isA<Exception>()),
      );
      expect(state.db.payrollRuns, isEmpty);
    });

    testWidgets('سجل المسيرات يفتح ويظهر قسيمة الراتب القابلة للمشاركة',
        (tester) async {
      _phoneView(tester);
      final state = _twoEmployeesWithAdvance();
      final batch = state.hrService.runPayrollBatch(
        session: state.session,
        periodMonth: DateTime(2026, 3, 1),
        registerId: 'R-SYP',
        at: DateTime.utc(2026, 3, 31, 10),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      await tester.tap(find.byKey(const ValueKey('hr-payroll-history')));
      await _frame(tester);
      expect(find.textContaining('مسير شهر 2026-03'), findsOneWidget);

      // فتح تفاصيل المسير.
      await tester.tap(find.byKey(ValueKey('hr-batch-${batch.id}')));
      await _frame(tester);
      expect(find.textContaining('الإجمالي'), findsWidgets);

      // فتح قسيمة الراتب لأول موظف.
      await tester.tap(find.byKey(ValueKey('hr-slip-${batch.lines.first.id}')));
      await _frame(tester);
      expect(find.textContaining('صافي الراتب المصروف'), findsOneWidget);
      expect(find.textContaining('أحمد الأول'), findsWidgets);

      // زر المشاركة ينسخ نص القسيمة.
      await tester.tap(find.byKey(const ValueKey('hr-payslip-share')));
      await tester.pump(const Duration(milliseconds: 300));
      await _frame(tester);
      expect(find.textContaining('نُسخت قسيمة الراتب'), findsOneWidget);
      _expectNoTechnicalTexts(tester);
    });

    testWidgets('نافذة تشغيل المسير تعرض المعاينة والإجمالي قبل التنفيذ',
        (tester) async {
      _phoneView(tester);
      final state = _twoEmployeesWithAdvance();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      await tester.tap(find.byKey(const ValueKey('hr-payroll-open')));
      await _frame(tester);

      expect(find.textContaining('المعاينة قبل التنفيذ'), findsOneWidget);
      expect(find.textContaining('أحمد الأول'), findsWidgets);
      expect(find.textContaining('باسل الثاني'), findsWidgets);
      expect(find.textContaining('قسط السلفة'), findsWidgets);
      expect(find.textContaining('عدد الموظفين: 2'), findsOneWidget);
      _expectNoTechnicalTexts(tester);
    });
  });

  group('السيناريو 7 — منع تعطيل موظف عليه سلفة متبقية', () {
    test('التعطيل يُرفض بالمبلغ المتبقي ثم ينجح بعد لا سلفة', () {
      final state = _stateWithRegister();
      final emp = _seedEmployee(state, name: 'كريم المؤقت');
      state.hrService.giveAdvance(
        session: state.session,
        employeeId: emp.id,
        registerId: 'R-SYP',
        amountMinor: 750000,
        memo: 'سلفة',
        at: _utc(2026, 3, 2),
      );
      expect(
        () => state.hrService.softDeleteEmployee(
          session: state.session,
          employeeId: emp.id,
          reason: 'نهاية العقد',
          at: _utc(2026, 3, 30),
        ),
        throwsA(isA<StateError>().having(
            (e) => e.message,
            'message',
            allOf(contains('سلفته المتبقية'), contains('7500.00')))),
      );
      // تعطيل موظف بلا سلفة ينجح ويبقى بسجلاته.
      final clean = _seedEmployee(state, name: 'عادي بلا سلفة');
      final deactivated = state.hrService.softDeleteEmployee(
        session: state.session,
        employeeId: clean.id,
        reason: 'استقالة',
        at: _utc(2026, 3, 30),
      );
      expect(deactivated.isDeleted, isTrue);
      // المعطل لا يدخل في المسيورات الجديدة (المعاينة).
      final rows = state.hrService.payrollPreview(DateTime(2026, 3, 1));
      expect(rows.map((r) => r.employee.id), isNot(contains(clean.id)));
      // لكنه يظهر في قائمة المعطلين بكل الموظفين.
      expect(state.hrService.allEmployees().map((e) => e.id),
          contains(clean.id));
      expect(state.employeesAll.map((e) => e.id), contains(clean.id));
    });

    testWidgets('زر التعطيل معطّل في النافذة عند وجود سلفة برسالة عربية',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final emp = _seedEmployee(state, name: 'سلفة معلّقة');
      state.hrService.giveAdvance(
        session: state.session,
        employeeId: emp.id,
        registerId: 'R-SYP',
        amountMinor: 750000,
        memo: 'سلفة معلّقة',
        at: _utc(2026, 3, 2),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      // فتح قائمة «المزيد» ثم «تعطيل / إنهاء خدمة».
      await tester.tap(find.byKey(ValueKey('hr-more-${emp.id}')));
      await _frame(tester);
      await tester.tap(find.text('تعطيل / إنهاء خدمة'));
      await _frame(tester);

      expect(find.textContaining('سلفة متبقية على الموظف'), findsOneWidget);
      // زر التعطيل معطّل (null onPressed) حتى تسوية السلفة.
      final button = tester.widget<FilledButton>(
          find.byKey(const ValueKey('hr-deactivate-submit')));
      expect(button.onPressed, isNull);
      _expectNoTechnicalTexts(tester);
    });
  });

  group('السيناريو 8 — إخفاء HR عن غير المصرّح ورفض الخدمة', () {
    test('canSee يحجب HR عن الكاشير وأمين المخزن وحده', () {
      final state = AppState();
      expect(state.canSee(AppSection.hr), isTrue,
          reason: 'المدير يرى HR');
      final accountant = AppState(initialRole: Role.accountant);
      expect(accountant.canSee(AppSection.hr), isTrue);
      final hrRole = AppState(initialRole: Role.hr);
      expect(hrRole.canSee(AppSection.hr), isTrue);
      final cashier = AppState(initialRole: Role.cashier);
      expect(cashier.canSee(AppSection.hr), isFalse);
      final keeper = AppState(initialRole: Role.warehouseKeeper);
      expect(keeper.canSee(AppSection.hr), isFalse);
    });

    testWidgets('الكاشير الذي يصل إلى HR يرى رسالة عربية حارسة فقط',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      state.switchRole(Role.cashier);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      expect(
        find.text(
            'هذا القسم متاح للمدير والمحاسب ومسؤول الموارد البشرية فقط'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('hr-add-employee')), findsNothing,
          reason: 'لا أزرار إدارة لغير المصرّح');
      _expectNoTechnicalTexts(tester);
    });

    test('رفض طبقة الخدمة لغير المصرّح برسالة عربية بلا أسماء تقنية',
        () {
      final state = AppState();
      state.switchRole(Role.cashier);
      final result = state.runOp('hr-denied-for-test', () {
        state.hrService.createEmployee(
          session: state.session,
          name: 'محاول مرفوضة',
          position: '—',
          baseSalaryMinor: 100000,
          currency: 'SYP',
          at: DateTime.now().toUtc(),
        );
        return 'لا يجب أن يصل هنا';
      });
      expect(result.ok, isFalse);
      expect(result.message, 'ليست لديك صلاحية لهذا الإجراء');
      // لا موظف أُنشئ.
      expect(state.hrService.activeEmployees(), isEmpty);
      // والرسالة خالية من أي نص تقني.
      for (final t in kForbiddenHrTexts) {
        expect(result.message.contains(t), isFalse,
            reason: 'لا نص تقني «$t» في رسالة الرفض');
      }
    });
  });

  group('السيناريو 9 — الغياب والملخص الشهري', () {
    test('تسجيل غياب بيوم وسبب يحتسب في الملخص الشهري', () {
      final state = AppState();
      final emp = _seedEmployee(state);
      state.hrService.recordAttendance(
        session: state.session,
        employeeId: emp.id,
        day: _utc(2026, 3, 2),
        checkInMinutes: 500,
        checkOutMinutes: 1000,
        at: DateTime.utc(2026, 3, 2, 17),
      );
      final absence = state.hrService.recordAbsence(
        session: state.session,
        employeeId: emp.id,
        day: _utc(2026, 3, 5),
        reason: 'ظرف عائلي',
        at: DateTime.utc(2026, 3, 5, 9),
      );
      expect(absence.id, isNotEmpty);
      // غياب مكرر لنفس اليوم يُرفض.
      expect(
        () => state.hrService.recordAbsence(
          session: state.session,
          employeeId: emp.id,
          day: _utc(2026, 3, 5),
          reason: 'تكرار',
          at: DateTime.utc(2026, 3, 6, 9),
        ),
        throwsA(isA<StateError>()),
      );
      final summary = state.hrService.monthlyAttendanceSummary(
          emp.id, DateTime(2026, 3, 1));
      expect(summary.presentDays, 1);
      expect(summary.absentDays, 1);
      expect(summary.lateDays, 1);
      expect(summary.totalMinutes, 500);
    });
  });

  group('السيناريو 10 — لا نصوص تقنية على واجهة الموارد البشرية', () {
    testWidgets('الشاشة الكاملة بحالات متنوعة خالية من النصوص التقنية',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final emp = _seedEmployee(state, name: 'فحص النصوص');
      state.hrService.giveAdvance(
        session: state.session,
        employeeId: emp.id,
        registerId: 'R-SYP',
        amountMinor: 500000,
        memo: 'فحص',
        at: _utc(2026, 3, 2),
      );
      state.hrService.approveLeave(
        session: state.session,
        employeeId: emp.id,
        from: _utc(2026, 4, 1),
        to: _utc(2026, 4, 2),
        type: LeaveType.sick,
        at: _utc(2026, 3, 3),
      );
      state.hrService.recordAttendance(
        session: state.session,
        employeeId: emp.id,
        day: DateTime.now().toUtc(),
        checkInMinutes: 480,
        checkOutMinutes: 960,
        at: DateTime.now().toUtc(),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => HrScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      _expectNoTechnicalTexts(tester);
      // فتح نافذة الحضور وتفقد النصوص.
      await tester.tap(find.byKey(ValueKey('hr-att-${emp.id}')));
      await _frame(tester);
      _expectNoTechnicalTexts(tester);
      // إغلاق النافذة بمنتصف الشاشة ثم فتح الإجازة.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 300));
      await _frame(tester);
      await tester.tap(find.byKey(ValueKey('hr-leave-${emp.id}')));
      await _frame(tester);
      _expectNoTechnicalTexts(tester);
    });
  });
}
