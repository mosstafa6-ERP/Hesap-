/// التقارير المتقدمة — بطاقة T18 (ميزان مراجعة مفصل، تقرير ضريبي، بالفرع
/// والمستودع والدفعة، مقارنة فترات، تصدير CSV).
///
/// البند الإلزامي 10: ميزان مراجعة من القيود حصراً (د10)، تقرير ضريبي
/// مشتق من إيراد القيود بمعدل معلن بنقاط الأساس، تقارير مبيعات بالفرع
/// وأرصدة بالمستودع من الحركات وصلاحية الدفعات من جدولها، مقارنة قائمتَي
/// دخل لفترتين بالفروق، ومصدّر CSV نصي بحت للعرض على الشاشات.
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - قراءة حصراً: لا كتابة ولا قيد هنا، والرفض للميزان غير المتوازن.
/// - الفلترة: بالتاريخ (من/إلى) وبالفرع على كل تقرير.
library;

import 'package:governance/governance.dart';

import 'batches.dart';
import 'in_memory_db.dart';
import 'inventory_movement.dart';
import 'reports.dart';

/// سطر ميزان مراجعة لحساب واحد.
class TrialBalanceRow {
  final String account;
  final int debitMinor;
  final int creditMinor;

  /// المدين موجب والدائن سالب (طبيعة الحساب من الإشارة).
  final int netMinor;

  const TrialBalanceRow({
    required this.account,
    required this.debitMinor,
    required this.creditMinor,
    required this.netMinor,
  });
}

/// ميزان مراجعة مفصل بأسطره ومجموعاته — أي خلل يرفض قبل العرض.
class TrialBalanceReport {
  final DateTime? from;
  final DateTime? to;
  final int? branchId;
  final List<TrialBalanceRow> rows;
  final int totalDebitMinor;
  final int totalCreditMinor;
  final bool isBalanced;

  const TrialBalanceReport({
    required this.from,
    required this.to,
    required this.branchId,
    required this.rows,
    required this.totalDebitMinor,
    required this.totalCreditMinor,
    required this.isBalanced,
  });
}

/// تقرير ضريبي — صافي المبيعات من القيود × المعدل المعلن بنقاط الأساس.
class TaxReport {
  final DateTime? from;
  final DateTime? to;
  final int? branchId;
  final int totalSalesMinor;
  final int totalReturnsMinor;
  final int netSalesMinor;

  /// المعدل المعلن بنقاط الأساس (1500 = 15%).
  final int rateBps;

  /// الضريبة المستحقة: applyRate(الصافي، المعدل) بتقريب نصف وحدة لأعلى.
  final int taxDueMinor;

  const TaxReport({
    required this.from,
    required this.to,
    required this.branchId,
    required this.totalSalesMinor,
    required this.totalReturnsMinor,
    required this.netSalesMinor,
    required this.rateBps,
    required this.taxDueMinor,
  });
}

/// سطر مبيعات فرع — إيراد ومردودات وصافي من القيود بأبعاد الفرع.
class BranchSalesRow {
  final int branchId;
  final int salesMinor;
  final int returnsMinor;
  final int netSalesMinor;

  const BranchSalesRow({
    required this.branchId,
    required this.salesMinor,
    required this.returnsMinor,
    required this.netSalesMinor,
  });
}

/// سطر أرصدة مستودع — الكمية المشتقة من الحركات لكل صنف (د10 للمخزون).
class WarehouseStockRow {
  final int warehouseId;
  final String itemId;
  final String itemName;
  final int qty;

  const WarehouseStockRow({
    required this.warehouseId,
    required this.itemId,
    required this.itemName,
    required this.qty,
  });
}

/// حالة صلاحية الدفعة.
enum BatchExpiryStatus { valid, expired, noExpiry }

extension BatchExpiryStatusLabel on BatchExpiryStatus {
  String get ar => switch (this) {
        BatchExpiryStatus.valid => 'صالحة',
        BatchExpiryStatus.expired => 'منتهية',
        BatchExpiryStatus.noExpiry => 'بلا صلاحية',
      };
}

/// سطر صلاحية دفعة — كمية الدفعة وحالتها الزمنية.
class BatchExpiryRow {
  final String batchId;
  final String itemId;
  final int warehouseId;
  final int qty;
  final DateTime? expiryDate;
  final BatchExpiryStatus status;

  const BatchExpiryRow({
    required this.batchId,
    required this.itemId,
    required this.warehouseId,
    required this.qty,
    required this.expiryDate,
    required this.status,
  });
}

/// مقارنة قائمتَي دخل لفترتين — القيم والفروق بالوحدة المصغرة.
class PeriodComparison {
  final IncomeStatement current;
  final IncomeStatement previous;
  final int revenueDeltaMinor;
  final int cogsDeltaMinor;
  final int netProfitDeltaMinor;

  const PeriodComparison({
    required this.current,
    required this.previous,
    required this.revenueDeltaMinor,
    required this.cogsDeltaMinor,
    required this.netProfitDeltaMinor,
  });
}

/// خدمة التقارير المتقدمة — قراءة حصراً من القيود والحركات والدفعات.
class AdvancedReportsService {
  final InMemoryDb db;

  AdvancedReportsService(this.db);

  /// ميزان مراجعة مفصل بأسطر الحسابات — يرفض الميزان غير المتوازن.
  TrialBalanceReport trialBalance({
    DateTime? from,
    DateTime? to,
    int? branchId,
  }) {
    final debit = <String, int>{};
    final credit = <String, int>{};
    for (final e in db.journalEntries) {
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
    final accounts = {...debit.keys, ...credit.keys}.toList()..sort();
    final rows = accounts
        .map((a) => TrialBalanceRow(
              account: a,
              debitMinor: debit[a] ?? 0,
              creditMinor: credit[a] ?? 0,
              netMinor: (debit[a] ?? 0) - (credit[a] ?? 0),
            ))
        .toList();
    final totalDebit = rows.fold(0, (acc, r) => acc + r.debitMinor);
    final totalCredit = rows.fold(0, (acc, r) => acc + r.creditMinor);
    final report = TrialBalanceReport(
      from: from,
      to: to,
      branchId: branchId,
      rows: List.unmodifiable(rows),
      totalDebitMinor: totalDebit,
      totalCreditMinor: totalCredit,
      isBalanced: totalDebit == totalCredit,
    );
    if (!report.isBalanced) {
      throw StateError('ميزان مراجعة غير متوازن: مدين=$totalDebit '
          'دائن=$totalCredit — العرض مرفوض (القاعدة 4)');
    }
    return report;
  }

  /// تقرير ضريبي: الإيراد والمردودات من القيود، والضريبة بمعدل معلن
  /// بنقاط الأساس عبر [IntAudit.applyRate] (1500 = 15%).
  TaxReport taxReport({
    required int rateBps,
    DateTime? from,
    DateTime? to,
    int? branchId,
  }) {
    IntAudit.rateFromBasisPoints(rateBps);
    final income = IncomeStatement.of(
      db.journalEntries,
      from: from,
      to: to,
      branchId: branchId,
    );
    final net = income.netRevenueMinor;
    return TaxReport(
      from: from,
      to: to,
      branchId: branchId,
      totalSalesMinor: income.revenueMinor,
      totalReturnsMinor: income.returnsMinor,
      netSalesMinor: net,
      rateBps: rateBps,
      taxDueMinor: net > 0 ? IntAudit.applyRate(net, rateBps * 100) : 0,
    );
  }

  /// مبيعات كل فرع من القيود بأبعاد الأسطر — إيراد ومردودات وصافي.
  List<BranchSalesRow> branchSalesReport({DateTime? from, DateTime? to}) {
    final sales = <int, int>{};
    final returns = <int, int>{};
    for (final e in db.journalEntries) {
      if (from != null && e.at.isBefore(from)) continue;
      if (to != null && e.at.isAfter(to)) continue;
      for (final l in e.lines) {
        if (l.account == 'sales-revenue') {
          sales[l.branchId] =
              (sales[l.branchId] ?? 0) + (l.creditMinor - l.debitMinor);
        }
        if (l.account == 'sales_returns') {
          returns[l.branchId] =
              (returns[l.branchId] ?? 0) + (l.debitMinor - l.creditMinor);
        }
      }
    }
    final branches = {...sales.keys, ...returns.keys}.toList()..sort();
    return List.unmodifiable(branches
        .map((b) => BranchSalesRow(
              branchId: b,
              salesMinor: sales[b] ?? 0,
              returnsMinor: returns[b] ?? 0,
              netSalesMinor: (sales[b] ?? 0) - (returns[b] ?? 0),
            ))
        .toList());
  }

  /// أرصدة المخزون المشتقة من الحركات — لكل مستودع وصنف.
  List<WarehouseStockRow> warehouseStockReport({int? warehouseId}) {
    final qty = <String, int>{};
    final names = <String, String>{};
    for (final m in db.movements) {
      if (warehouseId != null && m.warehouseId != warehouseId) continue;
      final key = '${m.warehouseId}:${m.itemId}';
      final delta = m.isInbound ? m.qty : -m.qty;
      qty[key] = (qty[key] ?? 0) + delta;
      names[key] = m.itemName;
    }
    final keys = qty.keys.toList()..sort();
    return List.unmodifiable(keys
        .map((k) {
          final parts = k.split(':');
          return WarehouseStockRow(
            warehouseId: int.parse(parts[0]),
            itemId: parts[1],
            itemName: names[k] ?? parts[1],
            qty: qty[k] ?? 0,
          );
        })
        .where((r) => r.qty != 0)
        .toList());
  }

  /// صلاحية الدفعات عند [asOf] — صالحة/منتهية/بلا صلاحية، والكمية الحية.
  List<BatchExpiryRow> batchExpiryReport({required DateTime asOf}) {
    final rows = <BatchExpiryRow>[];
    for (final b in db.batches.values) {
      if (b.qty <= 0) continue;
      final status = b.expiryDate == null
          ? BatchExpiryStatus.noExpiry
          : (b.expiryDate!.isBefore(asOf)
              ? BatchExpiryStatus.expired
              : BatchExpiryStatus.valid);
      rows.add(BatchExpiryRow(
        batchId: b.id,
        itemId: b.itemId,
        warehouseId: b.warehouseId,
        qty: b.qty,
        expiryDate: b.expiryDate,
        status: status,
      ));
    }
    rows.sort((a, b) => a.batchId.compareTo(b.batchId));
    return List.unmodifiable(rows);
  }

  /// مقارنة قائمتَي دخل: الفترة الحالية [currentFrom..currentTo] مقابل
  /// السابقة [previousFrom..previousFrom] بالفروق الموقعة.
  PeriodComparison periodComparison({
    required DateTime currentFrom,
    required DateTime currentTo,
    required DateTime previousFrom,
    required DateTime previousTo,
    int? branchId,
  }) {
    final current = IncomeStatement.of(
      db.journalEntries,
      from: currentFrom,
      to: currentTo,
      branchId: branchId,
    );
    final previous = IncomeStatement.of(
      db.journalEntries,
      from: previousFrom,
      to: previousTo,
      branchId: branchId,
    );
    return PeriodComparison(
      current: current,
      previous: previous,
      revenueDeltaMinor:
          current.netRevenueMinor - previous.netRevenueMinor,
      cogsDeltaMinor: current.cogsMinor - previous.cogsMinor,
      netProfitDeltaMinor:
          current.netProfitMinor - previous.netProfitMinor,
    );
  }

  /// تصدير ميزان المراجعة CSV — ترويسة عربية وأسطر الحسابات.
  String trialBalanceCsv({DateTime? from, DateTime? to, int? branchId}) {
    final report = trialBalance(from: from, to: to, branchId: branchId);
    final rows = report.rows
        .map((r) => [r.account, '${r.debitMinor}', '${r.creditMinor}', '${r.netMinor}'])
        .toList();
    rows.add([
      'الإجمالي',
      '${report.totalDebitMinor}',
      '${report.totalCreditMinor}',
      '${report.totalDebitMinor - report.totalCreditMinor}',
    ]);
    return CsvExporter.csv(
      headers: const ['الحساب', 'مدين', 'دائن', 'الصافي'],
      rows: rows,
    );
  }

  /// تصدير مبيعات الفروع CSV.
  String branchSalesCsv({DateTime? from, DateTime? to}) {
    final rows = branchSalesReport(from: from, to: to)
        .map((r) => [
              '${r.branchId}',
              '${r.salesMinor}',
              '${r.returnsMinor}',
              '${r.netSalesMinor}',
            ])
        .toList();
    return CsvExporter.csv(
      headers: const ['الفرع', 'المبيعات', 'المردودات', 'الصافي'],
      rows: rows,
    );
  }
}

/// مصدّر CSV نصي بحت — ترويسة وأسطر مع تهريب الفواصل وعلامات التنصيص.
class CsvExporter {
  CsvExporter._();

  /// يبني CSV بترميز UTF-8 نصي: كل خلية تُهرَّب بغلاف تنصيص عند حاجة.
  static String csv({
    required List<String> headers,
    required List<List<String>> rows,
  }) {
    if (headers.isEmpty) {
      throw ArgumentError('ترويسة CSV إلزامية');
    }
    final buf = StringBuffer();
    buf.writeln(headers.map(_escape).join(','));
    for (final row in rows) {
      if (row.length != headers.length) {
        throw ArgumentError('طول السطر ${row.length} يخالف الترويسة '
            '${headers.length} — التصدير مرفوض');
      }
      buf.writeln(row.map(_escape).join(','));
    }
    return buf.toString();
  }

  /// تهريب الخلية: التنصيص إن احوت فاصلة أو تنصيصاً أو سطراً جديداً.
  static String _escape(String cell) {
    // الفاصلة العربية «،» تُعامل كفاصل جدولي أيضاً — تُغلف بتنصيص احتياطاً.
    final needsQuotes = cell.contains(',') ||
        cell.contains('،') ||
        cell.contains('"') ||
        cell.contains('\n');
    if (!needsQuotes) return cell;
    return '"${cell.replaceAll('"', '""')}"';
  }
}
