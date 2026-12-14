/// الإقفال المالي — بطاقة T21 (أ): قيود التصفية والإقفال الشهري.
///
/// تصفية حسابات النتيجة (الإيرادات والمصروفات وحساباتها العكسية) لفترة
/// YYYY-MM في قيد إقفال متوازن واحد يُصبّ الصافي في «pnl-summary»، ثم
/// قفل الفترة عبر خدمة قفل الفترات — فلا كتابة جديدة عليها.
/// - السياسة المحاسبية الموثقة: حسابات النتيجة = الإيرادات {sales-revenue,
///   saas-revenue} والمصروفات {cogs, expense-*} والحسابات العكسية
///   {sales_returns, inventory-shrinkage, inventory-adjustment,
///   purchase-variance}. حسابات المركز المالي (الصناديق والمخزون والذمم
///   و fx-transfer-in/out وowner-capital) لا تُمسّ.
/// - القيود إلحاقية حصراً: إعادة الإقفال بعد إعادة الفتح تحسب الحركة
///   الجديدة فقط — قيود الإقفال السابقة تدخل الأرصدة فتُبطل الحركة
///   المُصفّاة قبله ضمن المجموع نفسه (بلا استبعاد ولا مضاعفة).
/// - الصلاحية: `closePeriods` (المدير حصراً) — الرفض في طبقة الخدمة.
/// - كل كتابة عبر [InMemoryDb.run] — الذرّية الكاملة بلا أثر عند الفشل.
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';

/// سجل إقفال فترة — إلحاقي (تاريخ إقفالات الفترة الواحدة بعد كل إعادة فتح).
class ClosingRunState {
  final String id;
  final String periodKey;
  final int revenueMinor;
  final int expenseMinor;
  final int netMinor;
  final String entryId;
  final String actor;
  final DateTime at;

  const ClosingRunState({
    required this.id,
    required this.periodKey,
    required this.revenueMinor,
    required this.expenseMinor,
    required this.netMinor,
    required this.entryId,
    required this.actor,
    required this.at,
  });
}

/// نتيجة التصفية قبل القيد — للعرض والاختبار.
class CloseSummary {
  final String periodKey;
  final Map<String, int> revenueByAccount;
  final Map<String, int> expenseByAccount;
  final int revenueMinor;
  final int expenseMinor;
  final int netMinor;

  const CloseSummary({
    required this.periodKey,
    required this.revenueByAccount,
    required this.expenseByAccount,
    required this.revenueMinor,
    required this.expenseMinor,
    required this.netMinor,
  });
}

/// خدمة الإقفال المالي — تصفية النتيجة وقفل الفترة.
class FinancialCloseService {
  final InMemoryDb db;
  final PeriodLockingService periods;

  /// الحسابات ذات الطبيعة الإيرادية (رصيد دائن طبيعي).
  static const Set<String> _revenueAccounts = {
    'sales-revenue',
    'saas-revenue',
  };

  /// الحسابات العكسية للمصروفات/الإيراد (رصيد مدين أو دائن، تُصفّى للنتيجة).
  static const Set<String> _contraAccounts = {
    'sales_returns',
    'inventory-shrinkage',
    'inventory-adjustment',
    'purchase-variance',
  };

  FinancialCloseService(this.db, this.periods);

  /// تصنيف حساب النتيجة: إيرادي أو مصروف/عكسي — أو null لحساب مركز مالي.
  static String? classify(String account) {
    if (_revenueAccounts.contains(account)) return 'revenue';
    if (_contraAccounts.contains(account)) return 'expense';
    if (account == 'cogs' || account.startsWith('expense-')) return 'expense';
    return null;
  }

  static bool _validPeriodKey(String periodKey) {
    final p = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');
    return p.hasMatch(periodKey);
  }

  /// ملخص حركة النتيجة لفترة معينة — باستبعاد قيود الإقفال السابقة.
  CloseSummary summarize(String periodKey) {
    if (!_validPeriodKey(periodKey)) {
      throw ArgumentError('مفتاح الفترة بصيغة YYYY-MM — المرفوض: $periodKey');
    }
    final revenue = <String, int>{};
    final expense = <String, int>{};
    // كل القيود داخل الفترة تُحسب — بما فيها قيود الإقفال السابقة: هذا ما
    // يجعل إعادة الإقفال بعد إعادة الفتح تحسب الحركة الجديدة حصراً، لأن
    // قيد الإقفال القديم يُبطل أثر الحركة المُصفّاة قبله ضمن المجموع نفسه.
    for (final e in db.journalEntries) {
      if (PeriodLockingService.periodOf(e.at) != periodKey) continue;
      for (final l in e.lines) {
        final kind = classify(l.account);
        if (kind == null) continue;
        final signed = l.debitMinor - l.creditMinor;
        final map = kind == 'revenue' ? revenue : expense;
        map[l.account] = (map[l.account] ?? 0) + signed;
      }
    }
    revenue.removeWhere((_, v) => v == 0);
    expense.removeWhere((_, v) => v == 0);
    // الإيراد الموجب للنتيجة = الرصيد الدائن (الموجب هنا بقيمة القيمة).
    final revenueMinor =
        revenue.values.fold(0, (a, v) => a - v);
    final expenseMinor = expense.values.fold(0, (a, v) => a + v);
    return CloseSummary(
      periodKey: periodKey,
      revenueByAccount: Map.unmodifiable(revenue),
      expenseByAccount: Map.unmodifiable(expense),
      revenueMinor: revenueMinor,
      expenseMinor: expenseMinor,
      netMinor: revenueMinor - expenseMinor,
    );
  }

  /// إقفال فترة: قيد تصفية متوازن يصبّ الصافي في pnl-summary ثم قفل الفترة.
  /// يرفض: الفترة المقفلة مسبقاً، أو الفترة بلا حركة نتيجة.
  ClosingRunState closePeriod({
    required UserSession session,
    required String periodKey,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.closePeriods);
    if (!_validPeriodKey(periodKey)) {
      throw ArgumentError('مفتاح الفترة بصيغة YYYY-MM — المرفوض: $periodKey');
    }
    if (periods.closedPeriods.contains(periodKey)) {
      throw StateError('الفترة «$periodKey» مقفلة مسبقاً — '
          'أعد فتحها أولاً قبل أي إقفال جديد');
    }
    final summary = summarize(periodKey);
    if (summary.revenueMinor == 0 && summary.expenseMinor == 0) {
      throw StateError('لا حركة نتيجة للفترة «$periodKey» — الإقفال مرفوض');
    }
    return db.run('period-close:$periodKey', (db) {
      final lines = <JournalLine>[];
      // تصفية الإيرادات: الرصيد الدائن يُدَبِن لصفربه.
      for (final entry in summary.revenueByAccount.entries) {
        final creditBalance = -entry.value;
        if (creditBalance > 0) {
          lines.add(JournalLine(
            account: entry.key,
            debitMinor: creditBalance,
            branchId: 1,
            warehouseId: 1,
            memo: 'تصفية إيراد ${entry.key} للفترة $periodKey',
          ));
        } else if (creditBalance < 0) {
          lines.add(JournalLine(
            account: entry.key,
            creditMinor: -creditBalance,
            branchId: 1,
            warehouseId: 1,
            memo: 'تصفية عكس إيراد ${entry.key} للفترة $periodKey',
          ));
        }
      }
      // تصفية المصروفات: الرصيد المدين يُدَائن لصفربه.
      for (final entry in summary.expenseByAccount.entries) {
        final debitBalance = entry.value;
        if (debitBalance > 0) {
          lines.add(JournalLine(
            account: entry.key,
            creditMinor: debitBalance,
            branchId: 1,
            warehouseId: 1,
            memo: 'تصفية مصروف ${entry.key} للفترة $periodKey',
          ));
        } else if (debitBalance < 0) {
          lines.add(JournalLine(
            account: entry.key,
            debitMinor: -debitBalance,
            branchId: 1,
            warehouseId: 1,
            memo: 'تصفية عكس مصروف ${entry.key} للفترة $periodKey',
          ));
        }
      }
      // الصافي يُصبّ في ملخص النتيجة.
      final net = summary.netMinor;
      if (net > 0) {
        lines.add(JournalLine(
          account: 'pnl-summary',
          creditMinor: net,
          branchId: 1,
          warehouseId: 1,
          memo: 'صافي ربح الفترة $periodKey',
        ));
      } else if (net < 0) {
        lines.add(JournalLine(
          account: 'pnl-summary',
          debitMinor: -net,
          branchId: 1,
          warehouseId: 1,
          memo: 'صافي خسارة الفترة $periodKey',
        ));
      }
      final entry = JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at.toUtc(),
        docType: 'period-close',
        docId: periodKey,
        lines: lines,
      );
      db.journalEntries.add(entry);
      final run = ClosingRunState(
        id: 'FC-${db.nextSequence('period-close').toString().padLeft(6, '0')}',
        periodKey: periodKey,
        revenueMinor: summary.revenueMinor,
        expenseMinor: summary.expenseMinor,
        netMinor: net,
        entryId: entry.id,
        actor: session.userId,
        at: at.toUtc(),
      );
      db.closingRuns.add(run);
      db.audit.append(
        actor: session.userId,
        action: 'period-closed',
        docType: 'period-close',
        docRef: periodKey,
        payload: {
          'entryId': entry.id,
          'revenueMinor': summary.revenueMinor,
          'expenseMinor': summary.expenseMinor,
          'netMinor': net,
        },
        at: at,
      );
      periods.closePeriod(periodKey);
      // البوابة النهائية: الميزان الشامل متوازن بعد الإقفال.
      TrialBalance.of(db.journalEntries).assertBalanced();
      return run;
    });
  }

  /// إعادة فترة مقفلة للكتابة — قيد الإقفال يبقى (دفتر إلحاقي حصراً) وكل
  /// إقفال لاحق يحسب الحركة الجديدة فقط (قيود period-close مستبعدة).
  void reopenPeriod({
    required UserSession session,
    required String periodKey,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.closePeriods);
    if (!_validPeriodKey(periodKey)) {
      throw ArgumentError('مفتاح الفترة بصيغة YYYY-MM — المرفوض: $periodKey');
    }
    if (!periods.closedPeriods.contains(periodKey)) {
      throw StateError('الفترة «$periodKey» ليست مقفلة — إعادة الفتح مرفوضة');
    }
    if (!db.closingRuns.any((r) => r.periodKey == periodKey)) {
      throw StateError('لا يوجد قيد إقفال للفترة «$periodKey» — '
          'إعادة الفتح مرفوضة');
    }
    db.run('period-reopen:$periodKey', (db) {
      periods.openPeriod(periodKey);
      db.audit.append(
        actor: session.userId,
        action: 'period-reopened',
        docType: 'period-close',
        docRef: periodKey,
        payload: const {},
        at: at,
      );
    });
  }
}
