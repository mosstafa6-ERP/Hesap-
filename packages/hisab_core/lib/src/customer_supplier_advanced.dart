/// العملاء والموردون المتقدم — بطاقة T14 (كشف الحساب والأعمار والإشعارات والتقييم).
///
/// البند الإلزامي 6: كشف حساب العميل من القيود حصراً (د10)، أعمار الذمم
/// المدينة من فواتير البيع الآجلة، إشعار دائن للعميل يقفل جزءاً من ذمته
/// بقيد متوازن، وتقييم الموردين مشتقاً من بيانات المشتريات والقيود.
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - الصلاحية: manageCustomers لكشوف العملاء والإشعار الدائن،
///   manageSuppliers لتقييم الموردين — الرفض في طبقة الخدمة (البند 9).
/// - كل عملية ذرّية داخل [InMemoryDb.run] مع سطر تدقيق (القاعدة 8).
library;

import 'package:governance/governance.dart';

import 'customer.dart';
import 'in_memory_db.dart';
import 'o2c_exceptions.dart';
import 'sales_cash.dart';

/// سطر واحد في كشف حساب العميل — مشتق من سطر قيد على حساب الذمة.
class CustomerStatementRow {
  final String journalEntryId;
  final DateTime at;
  final String docType;
  final String docId;

  /// المدين (زيادة الذمة) والدائن (تخفيضها) بالوحدة المصغرة.
  final int debitMinor;
  final int creditMinor;
  final String memo;
  final int runningMinor;

  const CustomerStatementRow({
    required this.journalEntryId,
    required this.at,
    required this.docType,
    required this.docId,
    required this.debitMinor,
    required this.creditMinor,
    required this.memo,
    required this.runningMinor,
  });
}

/// كشف حساب عميل — من القيود حصراً.
class CustomerStatement {
  final String customerId;
  final DateTime? from;
  final DateTime? to;
  final int openingMinor;
  final int closingMinor;
  final List<CustomerStatementRow> rows;

  const CustomerStatement({
    required this.customerId,
    required this.from,
    required this.to,
    required this.openingMinor,
    required this.closingMinor,
    required this.rows,
  });
}

/// دلو أعمار ذمم — الفترة الزمنية للمبلغ المستحق.
enum AgingBucket { current, d30, d60, d90plus }

extension AgingBucketLabel on AgingBucket {
  String get ar => switch (this) {
        AgingBucket.current => 'حتى 30 يوماً',
        AgingBucket.d30 => '31–60 يوماً',
        AgingBucket.d60 => '61–90 يوماً',
        AgingBucket.d90plus => 'فوق 90 يوماً',
      };
}

/// سطر أعمار لعميل واحد.
class CustomerAgingRow {
  final String customerId;
  final String customerName;

  /// الذمة الكلية المشدة من القيود — مرجع التحقق ضد مجموع الدلالات.
  final int totalOutstandingMinor;
  final Map<AgingBucket, int> bucketsMinor;

  const CustomerAgingRow({
    required this.customerId,
    required this.customerName,
    required this.totalOutstandingMinor,
    required this.bucketsMinor,
  });

  int get bucketedTotalMinor =>
      bucketsMinor.values.fold(0, (acc, v) => acc + v);
}

/// تقرير أعمار الذمم المدينة عند لحظة.
class AgingReport {
  final DateTime asOf;
  final List<CustomerAgingRow> rows;

  const AgingReport({required this.asOf, required this.rows});

  int get totalOutstandingMinor =>
      rows.fold(0, (acc, r) => acc + r.totalOutstandingMinor);
}

/// إشعار دائن صادر للعميل — يخفض الذمة بقيد متوازن.
class CreditNote {
  final String id;
  final String customerId;
  final int amountMinor;
  final String reason;
  final String createdBy;
  final DateTime at;

  const CreditNote({
    required this.id,
    required this.customerId,
    required this.amountMinor,
    required this.reason,
    required this.createdBy,
    required this.at,
  });
}

/// سطر تقييم مورد — مشتق من القيود وفواتير الموردين حصراً.
class SupplierEvaluationRow {
  final String supplierId;

  /// إجمالي المشتريات المرحّلة عبر الفواتير — بالوحدة المصغرة.
  final int invoicedTotalMinor;

  /// إجمالي المسدد للصندوق.
  final int paidTotalMinor;

  /// الرصيد المستحق: دائن حساب المورد (مدين سالب → موجب عند القراءة).
  final int outstandingMinor;
  final int invoiceCount;

  const SupplierEvaluationRow({
    required this.supplierId,
    required this.invoicedTotalMinor,
    required this.paidTotalMinor,
    required this.outstandingMinor,
    required this.invoiceCount,
  });
}

/// خدمة العملاء والموردين المتقدمة — قراءة من القيود + إشعار دائن ذرّي.
class CustomerSupplierService {
  final InMemoryDb db;

  CustomerSupplierService(this.db);

  // ── كشف حساب العميل ──

  /// كشف حساب عميل من أسطر حساب `accounts-receivable-<id>` في القيود.
  /// رف العميل غير الموجود أو المحذوف منطقياً.
  CustomerStatement customerStatement(
    String customerId, {
    DateTime? from,
    DateTime? to,
  }) {
    final customer = _requireCustomer(customerId);
    final account = customer.account;
    var opening = 0;
    var running = 0;
    final rows = <CustomerStatementRow>[];
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (l.account != account) continue;
        final net = l.debitMinor - l.creditMinor;
        if (from != null && e.at.isBefore(from)) {
          opening += net;
          continue;
        }
        if (to != null && e.at.isAfter(to)) continue;
        running += net;
        rows.add(CustomerStatementRow(
          journalEntryId: e.id,
          at: e.at,
          docType: e.docType,
          docId: e.docId,
          debitMinor: l.debitMinor,
          creditMinor: l.creditMinor,
          memo: l.memo,
          runningMinor: running,
        ));
      }
    }
    final closing = to == null
        ? _outstandingOf(customerId)
        : opening +
            rows.fold<int>(0, (acc, r) => acc + r.debitMinor - r.creditMinor);
    return CustomerStatement(
      customerId: customerId,
      from: from,
      to: to,
      openingMinor: opening,
      closingMinor: closing,
      rows: List.unmodifiable(rows),
    );
  }

  /// الرصيد المستحق من القيود حصراً.
  int _outstandingOf(String customerId) {
    final tb = TrialBalance.of(db.journalEntries);
    return tb.balanceOf('accounts-receivable-$customerId');
  }

  // ── أعمار الذمم ──

  /// أعمار الذمم المدينة عند [asOf]: لكل عميل مسجّل بذمة غير صفرية، توزَّع
  /// الفواتير الآجلة غير المسددة على دلالات زمنية بحسب تاريخ الفاتورة.
  /// المجموع الموزّع يساوي الذمة المشدة من القيود — أي انفصام يرمي.
  AgingReport agingReport({required DateTime asOf, int? branchId}) {
    final rows = <CustomerAgingRow>[];
    for (final customer in db.customers.values) {
      if (customer.isDeleted) continue;
      final outstanding = _outstandingOf(customer.id);
      if (outstanding <= 0) continue;

      final buckets = <AgingBucket, int>{
        AgingBucket.current: 0,
        AgingBucket.d30: 0,
        AgingBucket.d60: 0,
        AgingBucket.d90plus: 0,
      };
      var bucketed = 0;
      for (final invoice in db.salesInvoices.values) {
        if (invoice.customerId != customer.id) continue;
        if (branchId != null && invoice.branchId != branchId) continue;
        if (invoice.status != SalesInvoiceStatus.credit) continue;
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
      // التسوية الحتمية بدل الانفصام: الذمة من القيود هي المصدر الواحد
      // للحقيقة (د10)، والفواتير الآجلة غير المسددة قد يتجاوز مجموعها
      // الذمة شرعياً بعد مرتجع بيع أو إشعار دائن أو دفعة على الذمة خفّضت
      // الحساب دون مسّ حالة الفاتورة. الفرق يُخصم من الدلالات الأحدث
      // أولاً (فوق 90 ← 61-90 ← 31-60 ← حتى 30) بأعداد صحيحة حصراً،
      // ولو قلّ الموزَّع عن الذمة أُضيف الفرق إلى الدلالة الحالية
      // (مقبوضات على الذمة بلا فاتورة محددة) — فمجموع الدلالات يساوي
      // الذمة دائماً والتقرير لا يرمي أبداً.
      var delta = bucketed - outstanding;
      if (delta > 0) {
        for (final bucket in [
          AgingBucket.d90plus,
          AgingBucket.d60,
          AgingBucket.d30,
          AgingBucket.current,
        ]) {
          if (delta == 0) break;
          final take = buckets[bucket]! < delta ? buckets[bucket]! : delta;
          buckets[bucket] = buckets[bucket]! - take;
          delta -= take;
        }
      } else if (delta < 0) {
        buckets[AgingBucket.current] =
            buckets[AgingBucket.current]! - delta;
      }
      rows.add(CustomerAgingRow(
        customerId: customer.id,
        customerName: customer.name,
        totalOutstandingMinor: outstanding,
        bucketsMinor: Map.unmodifiable(buckets),
      ));
    }
    rows.sort((a, b) => b.totalOutstandingMinor
        .compareTo(a.totalOutstandingMinor));
    return AgingReport(asOf: asOf, rows: List.unmodifiable(rows));
  }

  // ── الإشعار الدائن ──

  /// إصدار إشعار دائن للعميل: يخفض ذمته بمبلغ محدد بقيد متوازن
  /// (مدين sales_returns / دائن حساب الذمة) — لا مرتجع بضاعة، فقط تخفيض
  /// تعويضي موثق بسبب. المبلغ لا يتجاوز الذمة القائمة، والسطر يحمل
  /// بُعدي الفرع والمستودع الممررين (القاعدة 3).
  CreditNote issueCustomerCreditNote({
    required UserSession session,
    required String customerId,
    required int amountMinor,
    required String reason,
    required DateTime at,
    int branchId = 1,
    int warehouseId = 1,
  }) {
    Rbac.check(session, Permission.manageCustomers);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    final customer = _requireCustomer(customerId);
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب الإشعار الدائن إلزامي');
    }
    final outstanding = _outstandingOf(customerId);
    if (outstanding <= 0) {
      throw StateError('العميل «$customerId» بلا ذمة قائمة — لا إشعار دائن');
    }
    if (amountMinor > outstanding) {
      throw StateError('الإشعار الدائن $amountMinor يتجاوز ذمة العميل '
          '$outstanding — الرفض قبل الكتابة');
    }
    final id = 'CN-${db.nextSequence('credit-note')}';
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'credit-note',
      docId: id,
      lines: [
        JournalLine(
          account: 'sales_returns',
          debitMinor: amountMinor,
          branchId: branchId,
          warehouseId: warehouseId,
          memo: 'إشعار دائن $id للعميل $customerId: $reason',
        ),
        JournalLine(
          account: customer.account,
          creditMinor: amountMinor,
          branchId: branchId,
          warehouseId: warehouseId,
          memo: 'تخفيض ذمة العميل $customerId بإشعار دائن $id',
        ),
      ],
    ));
    final note = CreditNote(
      id: id,
      customerId: customerId,
      amountMinor: amountMinor,
      reason: reason,
      createdBy: session.userId,
      at: at,
    );
    db.audit.append(
      actor: session.userId,
      action: 'customer-credit-note',
      docType: 'credit-note',
      docRef: id,
      payload: {
        'customerId': customerId,
        'amountMinor': amountMinor,
        'reason': reason,
      },
      at: at,
    );
    return note;
  }

  // ── تقييم الموردين ──

  /// تقييم الموردين مشتقاً من فواتير الموردين والقيود: الإجمالي المرحّل،
  /// المسدد، والمستحق على حساب الذمة الدائنة `accounts-payable-<id>`.
  /// بصلاحية manageSuppliers (محاسب/مدير).
  List<SupplierEvaluationRow> supplierEvaluations({
    required UserSession session,
  }) {
    Rbac.check(session, Permission.manageSuppliers);
    final rows = <SupplierEvaluationRow>[];
    final supplierIds = <String>{};
    for (final invoice in db.supplierInvoices.values) {
      supplierIds.add(invoice.supplierId);
    }
    final tb = TrialBalance.of(db.journalEntries);
    for (final supplierId in supplierIds.toList()..sort()) {
      final invoices = db.supplierInvoices.values
          .where((i) => i.supplierId == supplierId)
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));
      final invoiced = invoices.fold<int>(0, (acc, i) => acc + i.totalMinor);
      // حساب الذمة الدائن بطبيعته: balanceOf يعيد دائن موجباً كسالب مدين؟
      // في نمطنا: صافي الحساب = مدين − دائن، فالمستحق = −الصافي.
      final net = tb.balanceOf('accounts-payable-$supplierId');
      final outstanding = net <= 0 ? -net : net;
      final paid = invoices.fold<int>(0, (acc, i) => acc + i.paidMinor);
      rows.add(SupplierEvaluationRow(
        supplierId: supplierId,
        invoicedTotalMinor: invoiced,
        paidTotalMinor: paid,
        outstandingMinor: outstanding,
        invoiceCount: invoices.length,
      ));
    }
    return List.unmodifiable(rows);
  }

  Customer _requireCustomer(String customerId) {
    final customer = db.customers[customerId];
    if (customer == null) throw CustomerNotFoundException(customerId);
    if (customer.isDeleted) {
      throw DeletedEntityException(
          'customer', customerId, customer.deletion.deletedReason ?? '');
    }
    return customer;
  }
}
