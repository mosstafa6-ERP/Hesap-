/// الميزة 17 — الحوكمة على الشاشة (بطاقة T19): نسخ احتياطي/استعادة JSON
/// بتحقق سلسلة الهاش، وحالة ZATCA عرض فقط، وصلاحية المدير حصراً.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('نسخة كاملة → تعديلات لاحقة → استعادة تعيد الحالة بدقة وسلسلة سليمة', () {
    final h = Harness()..seedRegisters();
    // حالة غنية: بيع + سلفة موظف + إشعار دائن لعميل بعد بيع آجل.
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.hr.createEmployee(
        session: h.manager,
        name: 'موظف نسخ',
        position: 'بائع',
        baseSalaryMinor: 2000000,
        currency: 'SYP',
        at: Harness.t,
      );
      h.hr.giveAdvance(
        session: h.accountant,
        employeeId: 'EMP-000001',
        registerId: 'R-SYP',
        amountMinor: 400000,
        memo: 'سلفة قبل النسخ',
        at: Harness.t,
      );
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون نسخ',
        currency: 'SYP',
        creditLimitMinor: 1000000,
      );
      h.sales.sellCredit(
        session: h.accountant,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 2000)],
        customerId: 'CUST-000001',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.customerSupplier.issueCustomerCreditNote(
        session: h.accountant,
        customerId: 'CUST-000001',
        amountMinor: 5000,
        reason: 'خصم قبل النسخ',
        at: Harness.t,
      );
    });

    final json = h.db.run('export', (db) {
      return h.backup.exportBackup(session: h.manager);
    });
    final snapshot = jsonDecode(json) as Map<String, dynamic>;
    final journalAtBackup = (snapshot['journalEntries'] as List).length;
    final balanceAtBackup =
        (snapshot['cashRegisters'] as List).first[3] as int;

    // تعديلات لاحقة بعد النسخ: بيع آخر وسلفة إضافية.
    h.db.run('mutate', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 5, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.hr.giveAdvance(
        session: h.accountant,
        employeeId: 'EMP-000001',
        registerId: 'R-SYP',
        amountMinor: 100000,
        memo: 'سلفة بعد النسخ',
        at: Harness.t,
      );
    });
    final mutatedJournals = h.db.journalEntries.length;
    expect(mutatedJournals, greaterThan(journalAtBackup));

    // الاستعادة تعيد الحالة النسخية بدقة.
    final restored = h.db.run('restore', (db) {
      return h.backup.restoreBackup(session: h.manager, json: json);
    });
    expect(restored, contains('تمت الاستعادة'));
    expect(h.db.journalEntries.length, journalAtBackup);
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, balanceAtBackup);
    expect(h.hr.advanceOutstanding('EMP-000001'), 400000);
    // سلسلة الهاش سليمة بعد إعادة البناء الإلحاقي.
    expect(h.db.audit.verify(), isTrue);
    // عدّاد الترقيم استُعيد من النسخة (فورتان قبل النسخ) — لا استهلاك متسرق.
    expect(h.db.peekSequence('sales-invoice'), 2);
  });

  test('عبث في صف تدقيق يكسر السلسلة → الاستعادة ترفض قبل لمس أي جدول', () {
    final h = Harness()..seedRegisters();
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 5, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    final json = h.db.run('export', (db) {
      return h.backup.exportBackup(session: h.manager);
    });

    // عبث: تغيير المنفّذ في أول صف تدقيق داخل النسخة (فك وترميز دقيق).
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    final auditRows = decoded['audit'] as List;
    (auditRows[0] as List)[1] = 'm-999';
    final tampered = jsonEncode(decoded);
    final journalsBefore = h.db.journalEntries.length;
    final registersBefore = h.db.cashRegisters['R-SYP']!.balanceMinor;

    expect(
      () => h.db.run('restore-tampered', (db) {
        return h.backup.restoreBackup(session: h.manager, json: tampered);
      }),
      throwsA(isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('سلسلة هاش التدقيق في النسخة مكسورة'),
      )),
    );
    // لا أثر: الجداول كما هي والسلسلة القائمة سليمة.
    expect(h.db.journalEntries.length, journalsBefore);
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, registersBefore);
    expect(h.db.audit.verify(), isTrue);
    // نسخة JSON تالفة تركبياً ترفض أيضاً.
    expect(
      () => h.db.run('restore-broken', (db) {
        return h.backup.restoreBackup(session: h.manager, json: '{not-json');
      }),
      throwsA(isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('نسخة JSON تالفة'),
      )),
    );
    // إصدار غير مدعوم يرفض.
    expect(
      () => h.db.run('restore-version', (db) {
        return h.backup.restoreBackup(
            session: h.manager, json: '{"version":9}');
      }),
      throwsA(isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('غير مدعوم'),
      )),
    );
  });

  test('النسخ والاستعادة للمدير حصراً — المحاسب والكاشير محجوبان', () {
    final h = Harness()..seedRegisters();
    expect(
      () => h.db.run('export-denied', (db) {
        return h.backup.exportBackup(session: h.accountant);
      }),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(
      () => h.db.run('restore-denied', (db) {
        return h.backup.restoreBackup(
            session: h.cashier, json: '{"version":1}');
      }),
      throwsA(isA<PermissionDeniedException>()),
    );
  });

  test('حالة ZATCA عرض فقط: عدّادات من الجداول وبلا أي كتابة أو اتصال', () {
    final h = Harness()..seedRegisters();
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 5, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    final auditLen = h.db.audit.length;
    final journalsLen = h.db.journalEntries.length;
    final status = h.zatca.status();
    expect(status.phase, ZatcaPhase.notEnabled);
    expect(status.salesInvoicesCount, 1);
    expect(status.creditNotesCount, 0);
    expect(status.message, contains('عرض حالة فقط'));
    // قراءة حصراً: لا سطر تدقيق ولا قيد جديد.
    expect(h.db.audit.length, auditLen);
    expect(h.db.journalEntries.length, journalsLen);
    expect(h.db.audit.verify(), isTrue);
  });
}
