/// أعمار الذمم الدائنة للموردين — بطاقة ERP 2026 (مرآة أعمار المدينين T14).
///
/// القاعدة الحاكمة نفسها: الذمة الدائنة على `accounts-payable-<supplierId>`
/// تُشدّ من القيود حصراً (د10)، ثم توزَّع فواتير المورد غير المسددة على
/// الدلالات الزمنية بحسب تاريخ الفاتورة. وقد يتجاوز مجموع الفواتير
/// غير المسددة الذمة شرعياً بعد سندات سداد على الذمة أو فروق تسوية —
/// فتُطبَّق **التسوية الحتمية** ذاتها المعتمدة في أعمار العملاء: الذمة
/// من القيود هي المصدر الواحد، والفرق يُخصم من الدلالات الأحدث أولاً
/// (فوق 90 ← 61-90 ← 31-60 ← حتى 30) بأعداد صحيحة حصراً، ولو قلّ
/// الموزَّع عن الذمة أُضيف الفرق إلى الدلالة الحالية — فمجموع الدلالات
/// يساوي الذمة دائماً والتقرير لا يرمي أبداً.
library;

import 'advanced_reports.dart' show CsvExporter;
import 'customer_supplier_advanced.dart' show AgingBucket;
import 'in_memory_db.dart';

/// سطر أعمار لمورد واحد — ذمته الكلية وتوزيعها الزمني.
class SupplierAgingRow {
  final String supplierId;

  /// الذمة الكلية الدائنة المشددة من القيود — مرجع التحقق ضد الدلالات.
  final int totalOutstandingMinor;
  final Map<AgingBucket, int> bucketsMinor;

  const SupplierAgingRow({
    required this.supplierId,
    required this.totalOutstandingMinor,
    required this.bucketsMinor,
  });

  /// مجموع الدلالات الموزَّعة — يساوي الذمة دائماً بعد التسوية الحتمية.
  int get bucketedTotalMinor =>
      bucketsMinor.values.fold(0, (acc, v) => acc + v);
}

/// تقرير أعمار الذمم الدائنة عند لحظة.
class AgedPayablesReport {
  final DateTime asOf;
  final List<SupplierAgingRow> rows;

  const AgedPayablesReport({required this.asOf, required this.rows});

  /// إجمالي المستحقات للموردين بالوحدة المصغرة.
  int get totalOutstandingMinor =>
      rows.fold(0, (acc, r) => acc + r.totalOutstandingMinor);
}

/// خدمة أعمار الموردين — قراءة حصراً من القيود وفواتير الموردين.
class AgedPayablesService {
  final InMemoryDb db;

  AgedPayablesService(this.db);

  /// الذمة الدائنة للمورد من القيود حصراً — رصيد حسابه بميزان المراجعة.
  int _outstandingOf(String supplierId) {
    var net = 0;
    final account = 'accounts-payable-$supplierId';
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (l.account != account) continue;
        net += l.creditMinor - l.debitMinor;
      }
    }
    return net;
  }

  /// أعمار الذمم الدائنة عند [asOf]: لكل مورد بذمة دائنة غير صفرية،
  /// توزَّع فواتيره غير المسددة على الدلالات بحسب تاريخها مع التسوية
  /// الحتمية الموصوفة أعلاه — لا انفصام ولا رمي أبداً.
  AgedPayablesReport agedPayablesReport({required DateTime asOf}) {
    // الموردون المعروفون من فواتير الموردين حصراً — مصدر الهوية.
    final supplierIds = db.supplierInvoices.values.map((s) => s.supplierId).toSet()
      ..removeWhere((id) => id.isEmpty);
    final ids = supplierIds.toList()..sort();

    final rows = <SupplierAgingRow>[];
    for (final supplierId in ids) {
      final outstanding = _outstandingOf(supplierId);
      if (outstanding <= 0) continue;

      final buckets = <AgingBucket, int>{
        AgingBucket.current: 0,
        AgingBucket.d30: 0,
        AgingBucket.d60: 0,
        AgingBucket.d90plus: 0,
      };
      var bucketed = 0;
      for (final invoice in db.supplierInvoices.values) {
        if (invoice.supplierId != supplierId) continue;
        final remaining = invoice.remainingMinor;
        if (remaining <= 0) continue;
        final days = asOf.difference(invoice.createdAt).inDays;
        final bucket = days <= 30
            ? AgingBucket.current
            : days <= 60
                ? AgingBucket.d30
                : days <= 90
                    ? AgingBucket.d60
                    : AgingBucket.d90plus;
        buckets[bucket] = buckets[bucket]! + remaining;
        bucketed += remaining;
      }

      // التسوية الحتمية بدل الانفصام — بالمنطق الموثق أعلاه.
      var delta = bucketed - outstanding;
      if (delta > 0) {
        for (final bucket in [
          AgingBucket.d90plus,
          AgingBucket.d60,
          AgingBucket.d30,
          AgingBucket.current,
        ]) {
          if (delta <= 0) break;
          final take = buckets[bucket]! < delta ? buckets[bucket]! : delta;
          buckets[bucket] = buckets[bucket]! - take;
          delta -= take;
        }
      } else if (delta < 0) {
        buckets[AgingBucket.current] = buckets[AgingBucket.current]! + (-delta);
      }

      rows.add(SupplierAgingRow(
        supplierId: supplierId,
        totalOutstandingMinor: outstanding,
        bucketsMinor: Map.unmodifiable(buckets),
      ));
    }
    return AgedPayablesReport(asOf: asOf, rows: List.unmodifiable(rows));
  }

  /// تصدير أعمار الموردين CSV — ترويسة عربية ودلالات بأعداد صحيحة.
  String agedPayablesCsv({required DateTime asOf}) {
    final report = agedPayablesReport(asOf: asOf);
    final rows = report.rows
        .map((r) => [
              r.supplierId,
              '${r.totalOutstandingMinor}',
              '${r.bucketsMinor[AgingBucket.current] ?? 0}',
              '${r.bucketsMinor[AgingBucket.d30] ?? 0}',
              '${r.bucketsMinor[AgingBucket.d60] ?? 0}',
              '${r.bucketsMinor[AgingBucket.d90plus] ?? 0}',
            ])
        .toList();
    rows.add([
      'الإجمالي',
      '${report.totalOutstandingMinor}',
      '${report.rows.fold(0, (acc, r) => acc + (r.bucketsMinor[AgingBucket.current] ?? 0))}',
      '${report.rows.fold(0, (acc, r) => acc + (r.bucketsMinor[AgingBucket.d30] ?? 0))}',
      '${report.rows.fold(0, (acc, r) => acc + (r.bucketsMinor[AgingBucket.d60] ?? 0))}',
      '${report.rows.fold(0, (acc, r) => acc + (r.bucketsMinor[AgingBucket.d90plus] ?? 0))}',
    ]);
    return CsvExporter.csv(
      headers: const [
        'المورد',
        'الذمة',
        'حتى 30',
        '31–60',
        '61–90',
        'فوق 90',
      ],
      rows: rows,
    );
  }
}


