/// التقارير المالية الأساسية — بطاقة T11 (تنفيذ مباشر بقرار المالك).
///
/// القاعدة الحاكمة: الأرقام تُشتق من القيود حصراً — لا قراءة من جداول الحالة،
/// والمال int بالوحدة الصغرى حصراً (القاعدة 1).
/// - قائمة الدخل: صافي الإيراد − تكلفة البضاعة المبيعة = مجمل الربح،
///   ثم − المصاريف التشغيلية + الإيرادات الأخرى = صافي الربح.
/// - الميزانية العمومية: الأصول = الالتزامات + حقوق الملكية (رأس المال +
///   المحتجز من الأرباح)، وأي حساب غير مصنّف برصيد غير صفري يرفض التقرير
///   (الرفض في طبقة الخدمة — البند 9).
/// - الفلترة: بالتاريخ (من/إلى) وبالفرع، والحوائل fx تصفّر زوجياً بنفس
///   الطابع الزمني فلا تسرب إلى أي قائمة.
/// - بطاقة T16: حسابا fixed-assets وaccumulated-depreciation-<id>
///   مصنّفان — الميزانية تحمل صافي القيمة الدفترية ضمن الأصول.
library;

import 'package:governance/governance.dart';

import 'advanced_reports.dart' show CsvExporter;

/// التصنيف المحاسبي الموثق — يتوسع مع كل بطاقة جديدة.
const Set<String> _revenueAccounts = {'sales-revenue'};
const Set<String> _contraRevenueAccounts = {'sales_returns'};
const Set<String> _cogsAccounts = {'cogs'};
const Set<String> _clearingAccounts = {
  'fx-transfer-in',
  'fx-transfer-out',
  'fx-cash-in',
};
const List<String> _assetPrefixes = [
  'cash-',
  'accounts-receivable-',
  'accumulated-depreciation-',
];
const Set<String> _liabilityAccounts = {
  'goods-received-not-invoiced',
  'walkin_returns_payable',
};
const List<String> _liabilityPrefixes = ['accounts-payable-'];
const Set<String> _equityAccounts = {'owner-capital', 'capital-deposit'};
const Set<String> _expenseAccounts = {
  'inventory-shrinkage',
  'distributor-payout',
  'expense-withdrawal',
};
const List<String> _expensePrefixes = ['expense-'];

/// حسابات ثنائية الاتجاه: الصافي المدين مصروف، والدائن إيراد آخر.
const Set<String> _dualAccounts = {'inventory-adjustment', 'purchase-variance'};

/// صافي مدين/دائن لكل حساب بعد الفلترة بالتاريخ والفرع.
Map<String, ({int debit, int credit})> _netByAccount(
  List<JournalEntry> entries, {
  DateTime? from,
  DateTime? to,
  int? branchId,
}) {
  final debit = <String, int>{};
  final credit = <String, int>{};
  for (final e in entries) {
    if (from != null && e.at.isBefore(from)) continue;
    if (to != null && e.at.isAfter(to)) continue;
    for (final l in e.lines) {
      if (branchId != null && l.branchId != branchId) continue;
      if (l.debitMinor > 0) {
        debit[l.account] = (debit[l.account] ?? 0) + l.debitMinor;
      }
      if (l.creditMinor > 0) {
        credit[l.account] = (credit[l.account] ?? 0) + l.creditMinor;
      }
    }
  }
  final nets = <String, ({int debit, int credit})>{};
  for (final a in {...debit.keys, ...credit.keys}) {
    nets[a] = (debit: debit[a] ?? 0, credit: credit[a] ?? 0);
  }
  return nets;
}

/// الحسابات غير المصنّفة ذات رصيد غير صفري — تحجب إصدار القوائم.
List<String> _unclassified(Map<String, ({int debit, int credit})> nets) {
  bool known(String a) =>
      a == 'inventory' ||
      a == 'fixed-assets' ||
      _revenueAccounts.contains(a) ||
      _contraRevenueAccounts.contains(a) ||
      _cogsAccounts.contains(a) ||
      _clearingAccounts.contains(a) ||
      _assetPrefixes.any(a.startsWith) ||
      _liabilityAccounts.contains(a) ||
      _liabilityPrefixes.any(a.startsWith) ||
      _equityAccounts.contains(a) ||
      _expenseAccounts.contains(a) ||
      _expensePrefixes.any(a.startsWith) ||
      _dualAccounts.contains(a);
  return nets.entries
      .where((e) => !known(e.key) && (e.value.debit != 0 || e.value.credit != 0))
      .map((e) => e.key)
      .toList()
    ..sort();
}

void _rejectUnknown(List<String> unknown) {
  if (unknown.isNotEmpty) {
    throw StateError('حسابات غير مصنّفة تمنع إصدار القوائم: ${unknown.join('، ')}');
  }
}

/// قائمة الدخل — من القيود حصراً.
class IncomeStatement {
  final DateTime? from;
  final DateTime? to;
  final int? branchId;

  /// الإيراد بالدائن (مطروحاً منه أي مدين نادر على حساب الإيراد).
  final int revenueMinor;

  /// مردودات البيع — مخفّض للإيراد.
  final int returnsMinor;
  final int netRevenueMinor;
  final int cogsMinor;
  final int grossProfitMinor;
  final int operatingExpensesMinor;
  final int otherIncomeMinor;
  final int netProfitMinor;

  const IncomeStatement({
    required this.from,
    required this.to,
    required this.branchId,
    required this.revenueMinor,
    required this.returnsMinor,
    required this.netRevenueMinor,
    required this.cogsMinor,
    required this.grossProfitMinor,
    required this.operatingExpensesMinor,
    required this.otherIncomeMinor,
    required this.netProfitMinor,
  });

  /// تبني القائمة من القيود داخل النطاق الزمني والفرع المطلوبين.
  factory IncomeStatement.of(
    List<JournalEntry> entries, {
    DateTime? from,
    DateTime? to,
    int? branchId,
  }) {
    final nets = _netByAccount(entries, from: from, to: to, branchId: branchId);
    _rejectUnknown(_unclassified(nets));
    var revenue = 0;
    var returns = 0;
    var cogs = 0;
    var expenses = 0;
    var otherIncome = 0;
    nets.forEach((account, v) {
      final d = v.debit;
      final c = v.credit;
      if (_revenueAccounts.contains(account)) {
        revenue += c - d;
      } else if (_contraRevenueAccounts.contains(account)) {
        returns += d - c;
      } else if (_cogsAccounts.contains(account)) {
        cogs += d - c;
      } else if (_expenseAccounts.contains(account) ||
          _expensePrefixes.any(account.startsWith)) {
        expenses += d - c;
      } else if (_dualAccounts.contains(account)) {
        final net = d - c;
        if (net >= 0) {
          expenses += net;
        } else {
          otherIncome += -net;
        }
      }
      // الأصول والالتزامات ورأس المال والحوائل لا تدخل قائمة الدخل.
    });
    final netRevenue = revenue - returns;
    final gross = netRevenue - cogs;
    final net = gross - expenses + otherIncome;
    return IncomeStatement(
      from: from,
      to: to,
      branchId: branchId,
      revenueMinor: revenue,
      returnsMinor: returns,
      netRevenueMinor: netRevenue,
      cogsMinor: cogs,
      grossProfitMinor: gross,
      operatingExpensesMinor: expenses,
      otherIncomeMinor: otherIncome,
      netProfitMinor: net,
    );
  }

  /// تصدير القائمة CSV — أسطر البنود بالأعداد الصحيحة المصغرة.
  String csv() => CsvExporter.csv(
        headers: const ['البند', 'القيمة'],
        rows: [
          ['الإيراد', '$revenueMinor'],
          ['المردودات', '$returnsMinor'],
          ['صافي الإيراد', '$netRevenueMinor'],
          ['تكلفة البضاعة المبيعة', '$cogsMinor'],
          ['مجمل الربح', '$grossProfitMinor'],
          ['المصاريف التشغيلية', '$operatingExpensesMinor'],
          ['إيرادات أخرى', '$otherIncomeMinor'],
          ['صافي الربح', '$netProfitMinor'],
        ],
      );
}

/// الميزانية العمومية عند لحظة زمنية — الأصول = الالتزامات + حقوق الملكية.
class BalanceSheet {
  final DateTime asOf;
  final int? branchId;
  final int cashMinor;
  final int receivablesMinor;
  final int inventoryMinor;
  final int otherAssetsMinor;
  final int totalAssetsMinor;
  final int grniMinor;
  final int payablesMinor;
  final int otherLiabilitiesMinor;
  final int totalLiabilitiesMinor;
  final int ownerCapitalMinor;
  final int retainedEarningsMinor;
  final int equityMinor;
  final bool isBalanced;

  const BalanceSheet({
    required this.asOf,
    required this.branchId,
    required this.cashMinor,
    required this.receivablesMinor,
    required this.inventoryMinor,
    required this.otherAssetsMinor,
    required this.totalAssetsMinor,
    required this.grniMinor,
    required this.payablesMinor,
    required this.otherLiabilitiesMinor,
    required this.totalLiabilitiesMinor,
    required this.ownerCapitalMinor,
    required this.retainedEarningsMinor,
    required this.equityMinor,
    required this.isBalanced,
  });

  /// تبني الميزانية من القيود حتى [asOf] شاملاً.
  factory BalanceSheet.of(
    List<JournalEntry> entries, {
    required DateTime asOf,
    int? branchId,
  }) {
    final nets = _netByAccount(entries, to: asOf, branchId: branchId);
    _rejectUnknown(_unclassified(nets));
    var cash = 0;
    var receivables = 0;
    var inventory = 0;
    var otherAssets = 0;
    var grni = 0;
    var payables = 0;
    var otherLiabilities = 0;
    var capital = 0;
    nets.forEach((account, v) {
      final netDebit = v.debit - v.credit;
      if (account.startsWith('cash-')) {
        cash += netDebit;
      } else if (account.startsWith('accounts-receivable-')) {
        receivables += netDebit;
      } else if (account == 'inventory') {
        inventory += netDebit;
      } else if (account == 'fixed-assets' ||
          account.startsWith('accumulated-depreciation-')) {
        // الأصل بالمدين والمجمع بالدائن (سالب) — صافي القيمة الدفترية.
        otherAssets += netDebit;
      } else if (account == 'goods-received-not-invoiced') {
        grni += -netDebit;
      } else if (account.startsWith('accounts-payable-')) {
        payables += -netDebit;
      } else if (account == 'walkin_returns_payable') {
        otherLiabilities += -netDebit;
      } else if (account == 'owner-capital' || account == 'capital-deposit') {
        capital += -netDebit;
      } else if (_clearingAccounts.contains(account)) {
        if (netDebit >= 0) {
          otherAssets += netDebit;
        } else {
          otherLiabilities += -netDebit;
        }
      }
    });
    final income = IncomeStatement.of(entries, to: asOf, branchId: branchId);
    final retained = income.netProfitMinor;
    final assets = cash + receivables + inventory + otherAssets;
    final liabilities = grni + payables + otherLiabilities;
    final equity = capital + retained;
    return BalanceSheet(
      asOf: asOf,
      branchId: branchId,
      cashMinor: cash,
      receivablesMinor: receivables,
      inventoryMinor: inventory,
      otherAssetsMinor: otherAssets,
      totalAssetsMinor: assets,
      grniMinor: grni,
      payablesMinor: payables,
      otherLiabilitiesMinor: otherLiabilities,
      totalLiabilitiesMinor: liabilities,
      ownerCapitalMinor: capital,
      retainedEarningsMinor: retained,
      equityMinor: equity,
      isBalanced: assets == liabilities + equity,
    );
  }

  /// تصدير الميزانية CSV — الأصول ثم الالتزامات ثم حقوق الملكية.
  String csv() => CsvExporter.csv(
        headers: const ['البند', 'القيمة'],
        rows: [
          ['النقد', '$cashMinor'],
          ['الذمم المدينة', '$receivablesMinor'],
          ['المخزون', '$inventoryMinor'],
          ['أصول أخرى', '$otherAssetsMinor'],
          ['إجمالي الأصول', '$totalAssetsMinor'],
          ['GRNI', '$grniMinor'],
          ['ذمم الموردين', '$payablesMinor'],
          ['التزامات أخرى', '$otherLiabilitiesMinor'],
          ['إجمالي الالتزامات', '$totalLiabilitiesMinor'],
          ['رأس المال', '$ownerCapitalMinor'],
          ['الأرباح المحتجزة', '$retainedEarningsMinor'],
          ['إجمالي حقوق الملكية', '$equityMinor'],
        ],
      );
}
