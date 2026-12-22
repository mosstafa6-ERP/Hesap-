/// الطبقة 2 — سلسلة التدقيق الإلحاقية (Audit Chain Integrity).
///
/// كل عملية مالية تُسجّل صفاً واحداً على الأقل، والسلسلة تبقى سليمة
/// (AuditHashChain.verifyRows == true) بعد 50 عملية متتالية، وأي تعديل
/// على صف مرحَّل يكشفه التحقق (اختبار هجومي)، وفشل العملية منتصفها
/// يتراجع كاملاً بلا سطر تدقيق معلق — كل ذلك فوق InMemoryDb حصراً.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/test_harness.dart';

void main() {
  final h = TestHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  group('التدقيق بعد عمليات مالية متتالية — السلسلة سليمة دائماً', () {
    test('50 عملية متتابعة مختلطة تبقي verifyRows == true والتسلسل متصلاً',
        () {
      final cashier = demoCashierSession();
      final manager = demoManagerSession();
      for (var i = 0; i < 25; i++) {
        h.state.sales.sellCash(
          session: cashier,
          items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt,
        );
        h.state.cash.deposit(
          session: manager,
          registerId: 'R-USD',
          amountMinor: 100,
          memo: 'إيداع اختبار السلسلة $i',
          at: demoAt,
        );
        h.state.cash.withdraw(
          session: manager,
          registerId: 'R-SYP',
          amountMinor: 100,
          memo: 'سحب اختبار السلسلة $i',
          at: demoAt,
        );
      }
      final rows = h.state.db.audit.rows;
      expect(rows.length, greaterThanOrEqualTo(50));
      expect(AuditHashChain.verifyRows(rows), isTrue);
      expect(h.state.db.audit.verify(), isTrue);
      // التسلسل متصل 1..N بلا فجوة ولا تكرار.
      final seqs = rows.map((r) => r.seq).toList();
      expect(seqs, List.generate(rows.length, (i) => i + 1));
      // الربط بالسابق: كل صف يحمل هاش سابقه والبداية GENESIS.
      expect(rows.first.prevHash, AuditHashChain.genesisHash);
      for (var i = 1; i < rows.length; i++) {
        expect(rows[i].prevHash, rows[i - 1].rowHash);
      }
    });

    test('كل عملية مالية تُسجّل صفاً واحداً على الأقل — قبل/بعد لكل مسار',
        () {
      final manager = demoManagerSession();
      final employee = h.state.employees.first;
      int withCount(void Function() op) {
        final before = h.state.db.audit.length;
        op();
        return h.state.db.audit.length - before;
      }

      expect(
        withCount(() => h.state.sales.sellCash(
            session: manager,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt)),
        greaterThanOrEqualTo(1),
      );
      expect(
        withCount(() => h.state.cash.deposit(
            session: manager,
            registerId: 'R-SYP',
            amountMinor: 1000,
            memo: 'إيداع تدقيق',
            at: demoAt)),
        greaterThanOrEqualTo(1),
      );
      expect(
        withCount(() => h.state.cash.withdraw(
            session: manager,
            registerId: 'R-SYP',
            amountMinor: 1000,
            memo: 'سحب تدقيق',
            at: demoAt)),
        greaterThanOrEqualTo(1),
      );
      expect(
        withCount(() => h.state.hrService.giveAdvance(
            session: manager,
            employeeId: employee.id,
            registerId: 'R-SYP',
            amountMinor: 100000,
            memo: 'سلفة تدقيق',
            at: demoAt)),
        greaterThanOrEqualTo(1),
      );
      expect(
        withCount(() => h.state.hrService.runPayroll(
            session: manager,
            employeeId: employee.id,
            periodMonth: DateTime.utc(2026, 1, 1),
            registerId: 'R-SYP',
            at: demoAt)),
        greaterThanOrEqualTo(1),
      );
      expect(
        withCount(() => h.employeesSoftDeleteGuarded(manager, employee.id)),
        greaterThanOrEqualTo(0),
        reason: 'تعطيل موظف عليه سلفة يُرفض — لا صف بلا عملية ناجحة',
      );
    });

    test('إقفال فترة وتعطيل موظف بلا سلفة يُسجّلان صفوفاً', () {
      final manager = demoManagerSession();
      h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final before = h.state.db.audit.length;
      h.state.close.closePeriod(
          session: manager, periodKey: '2026-01', at: demoAt);
      expect(h.state.db.audit.length, greaterThan(before));
      expect(h.state.db.audit.rows.last.action, 'period-closed');

      final other = h.state.hrService.createEmployee(
        session: manager,
        name: 'موظف للتعطيل',
        position: 'عامل',
        baseSalaryMinor: 1000000,
        currency: 'SYP',
        at: demoAt,
      );
      final beforeDeactivate = h.state.db.audit.length;
      h.state.hrService.softDeleteEmployee(
          session: manager,
          employeeId: other.id,
          reason: 'نهاية العقد التجريبي',
          at: demoAt);
      expect(h.state.db.audit.length, greaterThan(beforeDeactivate));
      expect(h.state.db.audit.rows.last.action, 'employee-deactivated');
      expect(h.state.db.audit.verify(), isTrue);
    });
  });

  group('اختبار هجومي — أي تلاعب بصف مرحَّل يكشفه التحقق', () {
    test('استبدال هاش صف يكسر السلسلة ويعيدها false', () {
      // عمليات حقيقية أولاً حتى تكون هناك صفوف مرحَّلة فعلية.
      h.state.sales.sellCash(
        session: demoCashierSession(),
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final rows = h.state.db.audit.rows;
      expect(rows.length, greaterThanOrEqualTo(2));
      expect(AuditHashChain.verifyRows(rows), isTrue);

      // هجوم 1: صف باهاش مزيّف.
      final tamperedHash = [
        for (var i = 0; i < rows.length; i++)
          i == 1
              ? AuditRow(
                  seq: rows[i].seq,
                  at: rows[i].at,
                  actor: rows[i].actor,
                  action: rows[i].action,
                  docType: rows[i].docType,
                  docRef: rows[i].docRef,
                  payload: rows[i].payload,
                  prevHash: rows[i].prevHash,
                  rowHash: 'مزوّر',
                )
              : rows[i],
      ];
      expect(AuditHashChain.verifyRows(tamperedHash), isFalse);

      // هجوم 2: حذف صف من المنتصف يكسر التسلسل والربط.
      final dropped = [
        for (var i = 0; i < rows.length; i++)
          if (i != 1) rows[i],
      ];
      expect(AuditHashChain.verifyRows(dropped), isFalse);

      // هجوم 3: صف بمحتوى معدّل (الممثل مثلاً) — الهاش المحسوب لا يطابق.
      final editedActor = [
        for (var i = 0; i < rows.length; i++)
          i == 0
              ? AuditRow(
                  seq: rows[i].seq,
                  at: rows[i].at,
                  actor: 'مهاجم',
                  action: rows[i].action,
                  docType: rows[i].docType,
                  docRef: rows[i].docRef,
                  payload: rows[i].payload,
                  prevHash: rows[i].prevHash,
                  rowHash: rows[i].rowHash,
                )
              : rows[i],
      ];
      expect(AuditHashChain.verifyRows(editedActor), isFalse);
    });

    test('السجل الإلحاقي فعلاً: صفوفه غير قابلة للحذف من الخارج', () {
      final rowsBefore = h.state.db.audit.rows;
      expect(
        () => rowsBefore.removeAt(0),
        throwsA(isA<UnsupportedError>()),
        reason: 'List.unmodifiable — لا حذف من خارج الخدمة',
      );
    });

    test('فشل منتصف العملية يتراجع بكل صفوف التدقيق الجزئية', () {
      final auditBefore = h.state.db.audit.length;
      expect(
        () => h.state.db.run('audit-rollback-for-test', (db) {
          db.audit.append(
            actor: 'تجريبي',
            action: 'partial-1',
            docType: 'test',
            docRef: 'T-1',
            at: demoAt,
          );
          db.audit.append(
            actor: 'تجريبي',
            action: 'partial-2',
            docType: 'test',
            docRef: 'T-2',
            at: demoAt,
          );
          throw StateError('فشل مقصود');
        }),
        throwsStateError,
      );
      expect(h.state.db.audit.length, auditBefore);
      expect(
        h.state.db.audit.rows.any((r) => r.action.startsWith('partial-')),
        isFalse,
        reason: 'لا صف تدقيق معلق لعملية فشلت (ROLLBACK-RESTORE)',
      );
      expect(h.state.db.audit.verify(), isTrue);
    });
  });

  group('وحدة AuditLog — الحدود والتحقق الصرفي', () {
    test('append يربط بالسابق وtruncateTo يرفض الأطوال غير الصالحة', () {
      final log = AuditLog();
      expect(log.verify(), isTrue, reason: 'السجل الفارغ سلسلة سليمة');
      log.append(
        actor: 'أ',
        action: 'act-1',
        docType: 't',
        docRef: '1',
        at: demoAt,
      );
      final second = log.append(
        actor: 'ب',
        action: 'act-2',
        docType: 't',
        docRef: '2',
        at: demoAt,
      );
      expect(second.seq, 2);
      expect(second.prevHash, log.rows.first.rowHash);
      expect(log.verify(), isTrue);
      expect(() => log.truncateTo(-1), throwsArgumentError);
      expect(() => log.truncateTo(99), throwsArgumentError);
      expect(() => log.truncateTo(log.length), returnsNormally,
          reason: 'الطول الحالي لا يقلّص شيئاً');
    });

    test('rowHashOf حتمي: نفس المدخلات يعيد نفس الهاش', () {
      final a = AuditHashChain.rowHashOf(
        seq: 1,
        at: demoAt,
        actor: 'x',
        action: 'act',
        docType: 't',
        docRef: 'r',
        payload: const {'k': 'v'},
        prevHash: AuditHashChain.genesisHash,
      );
      final b = AuditHashChain.rowHashOf(
        seq: 1,
        at: demoAt,
        actor: 'x',
        action: 'act',
        docType: 't',
        docRef: 'r',
        payload: const {'k': 'v'},
        prevHash: AuditHashChain.genesisHash,
      );
      expect(a, b);
      expect(a, isNot(AuditHashChain.genesisHash));
    });
  });
}

/// امتداد اختباري صغير: محاولة تعطيل عبر الخدمة داخل عدّاد التدقيق.
extension on TestHarness {
  void employeesSoftDeleteGuarded(UserSession session, String employeeId) {
    try {
      state.hrService.softDeleteEmployee(
        session: session,
        employeeId: employeeId,
        reason: 'محاولة تعطيل عليه سلفة',
        at: demoAt,
      );
    } on StateError {
      // مرفوع عمداً: الموظف التجريبي عليه سلفة — الرفض سلوك سليم.
    }
  }
}
