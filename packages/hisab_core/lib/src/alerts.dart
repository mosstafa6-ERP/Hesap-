/// خدمة التنبيهات الذكية — بطاقة ERP 2026: عين النظام على المخزون
/// والصلاحية والذمم والسيولة والاشتراكات برسائل عربية فعلية ودرجات شدة.
///
/// قراءة حصراً — لا كتابة ولا قيد ولا معاملة: تُبنى كل التنبيهات من
/// جداول القاعدة وميزان القيود مباشرة، وتُصنَّف بالشدة (حرج/تحذير/معلومة)
/// وترتب حتماً (الحرج أولاً ثم النوع ثم المرجع) فلا عشوائية ولا تكرار.
/// - النفاد والتقرب من حد الطلب من جدول الأصناف (minQty).
/// - الصلاحية المنتهية والموشكة من جدول الدفعات FEFO.
/// - الذمم المدينة المتأخرة من أعمار العملاء المعتمدة (T14) — إعادة
///   استخدام منطق التسوية الحتمية ذاته بلا تكرار.
/// - مستحقات الموردين من حسابات `accounts-payable-<id>` في القيود.
/// - السيولة: صندوق برصيد سالب، وسعر الصرف مفقود مع وجود صندوق دولار.
/// - الاشتراكات: المستأجر المنتهي والموشك وفاتورة اشتراك غير مسددة.
/// - الخدمات الدورية: مسيور رواتب الشهر وإهلاك الأصول النشطة.
library;

import 'customer_supplier_advanced.dart';
import 'in_memory_db.dart';
import 'saas.dart' show SaasTenantStatus;

/// شدة التنبيه — تُحدد الترتيب واللون في الواجهة.
enum AlertSeverity { critical, warning, info }

/// تسمية الشدة بالعربية.
extension AlertSeverityLabel on AlertSeverity {
  String get ar => switch (this) {
        AlertSeverity.critical => 'حرج',
        AlertSeverity.warning => 'تحذير',
        AlertSeverity.info => 'معلومة',
      };

  /// ترتيب الحتمية: الحرج أولاً.
  int get rank => switch (this) {
        AlertSeverity.critical => 0,
        AlertSeverity.warning => 1,
        AlertSeverity.info => 2,
      };
}

/// نوع التنبيه — هوية ثابتة للعرض والاختبار.
enum AlertKind {
  outOfStock,
  lowStock,
  batchExpired,
  batchExpiringSoon,
  receivableOverdue,
  payableDue,
  cashNegative,
  fxRateMissing,
  saasExpired,
  saasEndingSoon,
  saasInvoiceUnpaid,
  payrollPending,
  assetDepreciationPending,
}

/// تنبيه واحد ذو شدة ونوع ونص عربي فعلي ومرجع كيانه.
class AlertItem {
  final AlertSeverity severity;
  final AlertKind kind;
  final String titleAr;
  final String detailAr;

  /// المرجع (معرّف الصنف/الدفعة/العميل...) — للنقر المستقبلي والاختبار.
  final String ref;

  /// القيمة المالية المرتبطة إن وُجدت — بالوحدة المصغرة.
  final int? valueMinor;

  const AlertItem({
    required this.severity,
    required this.kind,
    required this.titleAr,
    required this.detailAr,
    required this.ref,
    this.valueMinor,
  });
}

/// خدمة التنبيهات الذكية — مُنشأة على القاعدة وتقرأها مباشرة.
class AlertService {
  final InMemoryDb db;

  AlertService(this.db);

  /// جمع التنبيهات عند [asOf] مرتبة حتماً: الحرج أولاً ثم النوع ثم المرجع.
  ///
  /// [expiringDays] نافذة الموشك (الصلاحية والاشتراكات)، و[overdueDays]
  /// عتبة تأخر الذمم المدينة التي ترفع الشدة إلى الحرج.
  List<AlertItem> collect({
    required DateTime asOf,
    int expiringDays = 30,
    int overdueDays = 60,
  }) {
    final items = <AlertItem>[];

    // 1) نفاد المخزون — حرج لكل صنف بكمية لا تتجاوز الصفر.
    for (final item in db.items.values) {
      if (item.isDeleted) continue;
      if (item.qty <= 0) {
        items.add(AlertItem(
          severity: AlertSeverity.critical,
          kind: AlertKind.outOfStock,
          titleAr: 'نفاد مخزون الصنف ${item.name}',
          detailAr: 'الكمية الحالية ${item.qty} — لا يمكن البيع منه حتى '
              'الاستلام. أضف استلاماً من المشتريات أو التحويلات.',
          ref: item.id,
        ));
      }
    }

    // 2) تقرب النفاد — تحذير للصنف تحت حد الطلب المعلن.
    for (final item in db.items.values) {
      if (item.isDeleted || item.minQty <= 0) continue;
      if (item.qty > 0 && item.qty < item.minQty) {
        items.add(AlertItem(
          severity: AlertSeverity.warning,
          kind: AlertKind.lowStock,
          titleAr: 'الصنف ${item.name} تحت حد الطلب',
          detailAr:
              'الكمية ${item.qty} والحد الأدنى ${item.minQty} — اطلب '
              'الاستلام قبل النفاد.',
          ref: item.id,
        ));
      }
    }

    // 3) الصلاحية: منتهية حرجاً وموشكة خلال النافذة تحذيراً (FEFO).
    final expiryHorizon = asOf.add(Duration(days: expiringDays));
    for (final batch in db.batches.values) {
      if (batch.qty <= 0 || batch.expiryDate == null) continue;
      final expiry = batch.expiryDate!;
      if (expiry.isBefore(asOf)) {
        items.add(AlertItem(
          severity: AlertSeverity.critical,
          kind: AlertKind.batchExpired,
          titleAr: 'الدفعة ${batch.id} منتهية الصلاحية',
          detailAr: 'الكمية المتبقية ${batch.qty} للصنف ${batch.itemId} — '
              'لا تُبَع وتحتاج إعداماً أو مرتجعاً للمورد.',
          ref: batch.id,
        ));
      } else if (expiry.isBefore(expiryHorizon)) {
        final days = expiry.difference(asOf).inDays;
        items.add(AlertItem(
          severity: AlertSeverity.warning,
          kind: AlertKind.batchExpiringSoon,
          titleAr: 'الدفعة ${batch.id} تنتهي خلال $days يوماً',
          detailAr: 'الكمية ${batch.qty} للصنف ${batch.itemId} — عجّل '
              'ببيعها أولياً (FEFO) أو رتّب مرتجعاً.',
          ref: batch.id,
        ));
      }
    }

    // 4) الذمم المدينة المتأخرة — إعادة استخدام أعمار العملاء المعتمدة.
    final receivables =
        CustomerSupplierService(db).agingReport(asOf: asOf);
    for (final row in receivables.rows) {
      final overdue = (row.bucketsMinor[AgingBucket.d60] ?? 0) +
          (row.bucketsMinor[AgingBucket.d90plus] ?? 0);
      if (overdue <= 0) continue;
      final has90 = (row.bucketsMinor[AgingBucket.d90plus] ?? 0) > 0;
      items.add(AlertItem(
        severity: has90 ? AlertSeverity.critical : AlertSeverity.warning,
        kind: AlertKind.receivableOverdue,
        titleAr: 'ذمة العميل ${row.customerName} متأخرة',
        detailAr: 'المتأخر فوق ${overdueDays} يوماً يساوي $overdue '
            'من أصل ذمة ${row.totalOutstandingMinor} — شدّد التحصيل.',
        ref: row.customerId,
        valueMinor: overdue,
      ));
    }

    // 5) مستحقات الموردين — تحذير لكل مورد بذمة دائنة.
    final payables = <String, int>{};
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (!l.account.startsWith('accounts-payable-')) continue;
        final id = l.account.substring('accounts-payable-'.length);
        payables[id] = (payables[id] ?? 0) + (l.creditMinor - l.debitMinor);
      }
    }
    final payableIds = payables.keys.toList()..sort();
    for (final id in payableIds) {
      final amount = payables[id] ?? 0;
      if (amount <= 0) continue;
      items.add(AlertItem(
        severity: AlertSeverity.warning,
        kind: AlertKind.payableDue,
        titleAr: 'مستحقات للمورد $id',
        detailAr: 'الذمة الدائنة $amount — راجع فواتير المورد ورتّب السداد.',
        ref: id,
        valueMinor: amount,
      ));
    }

    // 6) السيولة: صندوق برصيد سالب — حرج على السلامة المالية.
    for (final register in db.cashRegisters.values) {
      if (register.isDeleted) continue;
      if (register.balanceMinor < 0) {
        items.add(AlertItem(
          severity: AlertSeverity.critical,
          kind: AlertKind.cashNegative,
          titleAr: 'الصندوق ${register.name} برصيد سالب',
          detailAr: 'الرصيد ${register.balanceMinor} — رقابة نقدية فورية '
              'مطلوبة قبل أي عملية جديدة عليه.',
          ref: register.id,
          valueMinor: register.balanceMinor,
        ));
      }
    }

    // 7) سلامة العملتين: صندوق دولار بلا سعر صرف معتمد — حرج.
    final hasUsdRegister = db.cashRegisters.values
        .any((r) => !r.isDeleted && r.currencyCode.toUpperCase() == 'USD');
    final fxRate = db.fxRates['USD:SYP'] ?? 0;
    if (hasUsdRegister && fxRate <= 0) {
      items.add(AlertItem(
        severity: AlertSeverity.critical,
        kind: AlertKind.fxRateMissing,
        titleAr: 'سعر صرف الدولار غير معتمد',
        detailAr: 'يوجد صندوق دولار بلا سعر صرف USD:SYP معتمد — حدده من '
            'الصناديق قبل أي عملية تحويل بين العملتين.',
        ref: 'USD:SYP',
      ));
    }

    // 8) الاشتراكات: منتهٍ حرجاً وموشك على النافذة تحذيراً.
    for (final tenant in db.saasTenants.values) {
      if (tenant.isDeleted || tenant.status != SaasTenantStatus.active) {
        continue;
      }
      final days = tenant.periodEnd.difference(asOf).inDays;
      if (days < 0) {
        items.add(AlertItem(
          severity: AlertSeverity.critical,
          kind: AlertKind.saasExpired,
          titleAr: 'اشتراك المستأجر ${tenant.name} منتهٍ',
          detailAr:
              'انتهت فترته منذ ${-days} يوماً — جدّد الفاتورة أو علّق '
              'الحساب.',
          ref: tenant.id,
        ));
      } else if (days <= expiringDays) {
        items.add(AlertItem(
          severity: AlertSeverity.warning,
          kind: AlertKind.saasEndingSoon,
          titleAr: 'اشتراك المستأجر ${tenant.name} ينتهي خلال $days يوماً',
          detailAr: 'الفترة الحالية تنتهي ${tenant.periodEnd.toIso8601String().substring(0, 10)} — '
              'ابدأ التجديد والتحصيل.',
          ref: tenant.id,
        ));
      }
    }

    // 9) فواتير الاشتراك غير المسددة — تحذير لكل واحدة.
    for (final invoice in db.saasInvoices) {
      if (invoice.paid) continue;
      items.add(AlertItem(
        severity: AlertSeverity.warning,
        kind: AlertKind.saasInvoiceUnpaid,
        titleAr: 'فاتورة اشتراك ${invoice.id} غير مسددة',
        detailAr: 'القيمة ${invoice.amountMinor} للمستأجر ${invoice.tenantId} — '
            'سددها من المنصة كخدمة.',
        ref: invoice.id,
        valueMinor: invoice.amountMinor,
      ));
    }

    // 10) مسيور رواتب الشهر لم يُنفذ — معلومة مجمّعة (بلا إزعاج لكل موظف).
    final activeEmployees =
        db.employees.values.where((e) => !e.isDeleted).toList();
    if (activeEmployees.isNotEmpty) {
      final monthKey = _monthKeyOf(asOf);
      final pending = activeEmployees
          .where((e) => !db.payrollRuns.containsKey('${e.id}:$monthKey'))
          .length;
      if (pending > 0) {
        items.add(AlertItem(
          severity: AlertSeverity.info,
          kind: AlertKind.payrollPending,
          titleAr: 'مسيور رواتب $monthKey لم يُصرف',
          detailAr: 'متبقٍ لموظفين: $pending — نفّذ المسيور من الموارد '
              'البشرية قبل نهاية الشهر.',
          ref: monthKey,
        ));
      }
    }

    // 11) إهلاك الأصول النشطة للشهر — معلومة مجمّعة.
    final activeAssets = db.fixedAssets.values
        .where((a) => !a.isDeleted)
        .toList();
    if (activeAssets.isNotEmpty) {
      final monthKey = _monthKeyOf(asOf);
      final pending = activeAssets
          .where((a) => !db.depreciationRuns.containsKey('${a.id}:$monthKey'))
          .length;
      if (pending > 0) {
        items.add(AlertItem(
          severity: AlertSeverity.info,
          kind: AlertKind.assetDepreciationPending,
          titleAr: 'إهلاك الأصول لشهر $monthKey لم يُرحَّل',
          detailAr: 'أصول نشطة بلا قسط هذا الشهر: $pending — رحّله من '
              'الأصول الثابتة.',
          ref: monthKey,
        ));
      }
    }

    // الترتيب الحتمي: الحرج أولاً ثم النوع ثم المرجع.
    items.sort((a, b) {
      final bySeverity = a.severity.rank.compareTo(b.severity.rank);
      if (bySeverity != 0) return bySeverity;
      final byKind = a.kind.name.compareTo(b.kind.name);
      if (byKind != 0) return byKind;
      return a.ref.compareTo(b.ref);
    });
    return List.unmodifiable(items);
  }

  /// أعلى التنبيهات للعرض المضغوط — المجموع الكلي معها.
  ({List<AlertItem> top, int total}) topAlerts({
    required DateTime asOf,
    int limit = 5,
  }) {
    final all = collect(asOf: asOf);
    final top = all.length <= limit ? all : all.sublist(0, limit);
    return (top: top, total: all.length);
  }

  /// مفتاح الشهر «YYYY-MM» الموحّد لكل الفحوص الدورية.
  static String _monthKeyOf(DateTime at) {
    final m = at.month.toString().padLeft(2, '0');
    return '${at.year}-$m';
  }
}
