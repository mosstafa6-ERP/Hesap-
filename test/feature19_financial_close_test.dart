/// الميزة 19 — الإقفال المالي (بطاقة T21): قيود التصفية والإققال الشهري
/// وقفل الفترات وإعادة فتحها بحساب الحركة الجديدة فقط.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

int _signedOf(List<JournalEntry> entries, String account) =>
    entries.fold<int>(
        0,
        (acc, e) =>
            acc +
            e.lines.fold<int>(
                0,
                (a, l) => l.account == account
                    ? a + (l.isDebit ? l.debitMinor : -l.creditMinor)
                    : a));

void main() {
  test('إقفال فترة بربح: قيد تصفية متوازن يصبّ الصافي في pnl-summary', () {
    final h = Harness()..seedRegisters();
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    // الإيراد 15000 والتكلفة 9000 → صافي ربح 6000.
    final cashSignedBefore =
        _signedOf(h.db.journalEntries, 'cash-SYP-R-SYP');
    final inventorySignedBefore =
        _signedOf(h.db.journalEntries, 'inventory');
    final run = h.db.run('close', (db) {
      return h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      );
    });
    expect(run.periodKey, '2026-12');
    expect(run.revenueMinor, 15000);
    expect(run.expenseMinor, 9000);
    expect(run.netMinor, 6000);
    final je = h.db.journalEntries.last;
    expect(je.docType, 'period-close');
    expect(je.totalDebitMinor, je.totalCreditMinor);
    // تصفية الإيراد مديناً والمصروف دائناً والصافي دائن في ملخص النتيجة.
    expect(je.lines.any((l) => l.account == 'sales-revenue' && l.isDebit && l.debitMinor == 15000), isTrue);
    expect(je.lines.any((l) => l.account == 'cogs' && !l.isDebit && l.creditMinor == 9000), isTrue);
    expect(je.lines.any((l) => l.account == 'pnl-summary' && !l.isDebit && l.creditMinor == 6000), isTrue);
    // قفل الفترة فعلياً.
    expect(h.periods.closedPeriods.contains('2026-12'), isTrue);
    // حسابات المركز المالي لم تُمس بأثر الإقفال.
    expect(_signedOf(h.db.journalEntries, 'cash-SYP-R-SYP'), cashSignedBefore);
    expect(_signedOf(h.db.journalEntries, 'inventory'), inventorySignedBefore);
  });

  test('إقفال فترة بخسارة: الصافي المدين يُدَبِن في pnl-summary', () {
    final h = Harness()..seedRegisters();
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      final cc = h.expenses.createCostCenter(
        session: h.manager,
        name: 'الإدارة العامة',
        at: Harness.t,
      );
      h.expenses.createExpenseVoucher(
        session: h.manager,
        category: 'rent',
        amountMinor: 5000,
        registerId: 'R-SYP',
        costCenterId: cc.id,
        memo: 'إيجار ديسمبر',
        at: Harness.t,
      );
    });
    // الإيراد 1000 والتكلفة 900 والمصروف 5000 → خسارة 4900.
    final run = h.db.run('close', (db) {
      return h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      );
    });
    expect(run.netMinor, -4900);
    final je = h.db.journalEntries.last;
    expect(je.totalDebitMinor, je.totalCreditMinor);
    expect(je.lines.any((l) => l.account == 'pnl-summary' && l.isDebit && l.debitMinor == 4900), isTrue);
  });

  test('رفض الإقفال المكرر لنفس الفترة المقفلة', () {
    final h = Harness()..seedRegisters();
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 1, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      );
    });
    final runsBefore = h.db.closingRuns.length;
    expect(
      () => h.db.run('close2', (db) {
        return h.close.closePeriod(
          session: h.manager,
          periodKey: '2026-12',
          at: DateTime.utc(2027, 1, 2, 9, 0),
        );
      }),
      throwsA(isA<StateError>()),
    );
    expect(h.db.closingRuns.length, runsBefore);
    expect(h.db.journalEntries.where((e) => e.docType == 'period-close').length, 1);
  });

  test('بعد الإقفال: مرتجع بيع على الفترة المقفلة مرفوض بـ PeriodClosedException', () {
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
      h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      );
    });
    final invoice = h.db.salesInvoices.values.first;
    final returns = SaleReturnService(h.db, h.periods, h.inventory);
    expect(
      () => h.db.run('ret-locked', (_) {
        return returns.createSaleReturn(
          session: h.cashier,
          actor: h.cashier.userId,
          invoiceId: invoice.id,
          lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
          reason: 'محاولة بعد الإقفال',
          at: DateTime.utc(2026, 12, 20, 9, 0),
          branchId: 1,
          warehouseId: 1,
        );
      }),
      throwsA(isA<PeriodClosedException>()),
    );
  });

  test('إعادة الفتح تسمح بالكتابة والإقفال الثاني يحسب الحركة الجديدة حصراً', () {
    final h = Harness()..seedRegisters();
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 2, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      // الإيراد 3000 والتكلفة 1800 → ربح أول 1200.
      h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      );
    });
    h.db.run('reopen', (db) {
      h.close.reopenPeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2027, 1, 3, 9, 0),
      );
    });
    expect(h.periods.closedPeriods.contains('2026-12'), isFalse);
    // حركة جديدة على الفترة المعادة: بيع إضافي 3000 بتكلفة 1800 داخل ديسمبر.
    h.db.run('more', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 2, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: DateTime.utc(2026, 12, 28, 9, 0),
      );
    });
    final second = h.db.run('close-again', (db) {
      return h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2027, 1, 5, 9, 0),
      );
    });
    // الحركة الجديدة فقط: إيراد 3000 وتكلفة 1800 → صافي 1200.
    expect(second.revenueMinor, 3000);
    expect(second.expenseMinor, 1800);
    expect(second.netMinor, 1200);
    // قيدا الإقفال كلاهما إلحاقيان في الدفتر.
    expect(h.db.closingRuns.length, 2);
    expect(h.db.journalEntries.where((e) => e.docType == 'period-close').length, 2);
  });

  test('رفض إققال فترة بلا حركة نتيجة ورفض مفتاح فترة تالف', () {
    final h = Harness()..seedRegisters();
    expect(
      () => h.close.closePeriod(
        session: h.manager,
        periodKey: '2025-05',
        at: DateTime.utc(2025, 5, 31, 23, 0),
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-13',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(h.db.closingRuns, isEmpty);
  });

  test('الصلاحية: المحاسب والكاشير محجوبان عن الإقفال وإعادة الفتح', () {
    final h = Harness()..seedRegisters();
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 1, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    for (final role in [h.accountant, h.cashier]) {
      expect(
        () => h.close.closePeriod(
          session: role,
          periodKey: '2026-12',
          at: DateTime.utc(2026, 12, 31, 23, 0),
        ),
        throwsA(isA<PermissionDeniedException>()),
      );
    }
    // الإقفال بالمدير ثم رفض إعادة الفتح للمحاسب.
    h.db.run('close', (db) {
      h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      );
    });
    expect(
      () => h.close.reopenPeriod(
        session: h.accountant,
        periodKey: '2026-12',
        at: DateTime.utc(2027, 1, 3, 9, 0),
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(h.periods.closedPeriods.contains('2026-12'), isTrue);
  });

  test('رفض إعادة فتح فترة غير مقفلة — والميزان الشامل وسلسلة الهاش سليمان', () {
    final h = Harness()..seedRegisters();
    expect(
      () => h.close.reopenPeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2027, 1, 3, 9, 0),
      ),
      throwsA(isA<StateError>()),
    );
    h.db.run('state', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 4, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.close.closePeriod(
        session: h.manager,
        periodKey: '2026-12',
        at: DateTime.utc(2026, 12, 31, 23, 0),
      );
    });
    final tb = TrialBalance.of(h.db.journalEntries);
    expect(tb.isBalanced, isTrue);
    expect(AuditHashChain.verifyRows(h.db.audit.rows), isTrue);
    // تصفية النتيجة تجعل رصيد الإيراد والمصروف صفراً بعد الإقفال،
    // والصافي (6000 - 3600 = 2400) يبقى دائناً في ملخص النتيجة.
    expect(_signedOf(h.db.journalEntries, 'sales-revenue'), 0);
    expect(_signedOf(h.db.journalEntries, 'cogs'), 0);
    expect(_signedOf(h.db.journalEntries, 'pnl-summary'), -2400);
  });
}
