/// محرّك الأفكار الموثق — 16 قاعدة قراءة حصراً (بطاقة قبول 7.3.0+77).
///
/// الأفكار = تنبيهات النواة المعتمدة (AlertService بقواعدها الإحدى عشرة
/// المرقّمة موثقاً) + خمس قواعد تحليلية جديدة تُقرأ من الجداول نفسها بلا
/// أي كتابة ولا قيد ولا معاملة:
///  12. أصناف بهامش سالب (السعر الفعلي أدنى من تكلفة WAC).
///  13. حارس ميزان اليومية (قيد غير متوازن = فساد بنيوي — حرج).
///  14. حارس مخزون سالب (كمية دون الصفر — حرج).
///  15. مخزون حي بلا تكلفة معلومة (كمية موجبة وتكلفة صفرية — تحذير).
///  16. عملاء تجاوزوا حد الائتمان (ذمة فوق الحد المعلن — حرج).
///
/// كل فكرة تحمل رقم قاعدتها ومصداقها بالوحدة المصغرة، والترتيب حتمي
/// (رقم القاعدة ثم المرجع) فلا عشوائية ولا تكرار — وبلا double إطلاقاً.
library;

import 'alerts.dart';
import 'customer.dart';
import 'in_memory_db.dart';

/// رقم القاعدة داخل المحرك — 1..16 حصراً.
typedef InsightRule = int;

/// فكرة واحدة — قاعدة مرقّمة ونص عربي فعلي ومرجع كيانه.
class InsightItem {
  final int rule;
  final AlertSeverity severity;
  final String titleAr;
  final String detailAr;
  final String ref;
  final int? valueMinor;

  const InsightItem({
    required this.rule,
    required this.severity,
    required this.titleAr,
    required this.detailAr,
    required this.ref,
    this.valueMinor,
  });
}

/// خدمة الأفكار — تُنشأ على القاعدة وتقرأها مباشرة بلا أي كتابة.
class InsightsService {
  final InMemoryDb db;
  final AlertService alerts;

  InsightsService(this.db, this.alerts);

  /// عدد القواعد الموثقة — 16 حصراً (يقفلها اختبار البوابة).
  static const int ruleCount = 16;

  /// خريطة نوع التنبيه ← رقم القاعدة الأم (1..11 موثقة في النواة).
  static const Map<AlertKind, int> _alertRuleOf = {
    AlertKind.outOfStock: 1,
    AlertKind.lowStock: 2,
    AlertKind.batchExpired: 3,
    AlertKind.batchExpiringSoon: 3,
    AlertKind.receivableOverdue: 4,
    AlertKind.payableDue: 5,
    AlertKind.cashNegative: 6,
    AlertKind.fxRateMissing: 7,
    AlertKind.saasExpired: 8,
    AlertKind.saasEndingSoon: 8,
    AlertKind.saasInvoiceUnpaid: 9,
    AlertKind.payrollPending: 10,
    AlertKind.assetDepreciationPending: 11,
  };

  /// جمع الأفكار عند [asOf] — القواعد 1..11 من خدمة التنبيهات المعتمدة
  /// والقواعد 12..16 تحليلية جديدة، كلها مرتبة حتماً (قاعدة ← مرجع).
  List<InsightItem> collect({required DateTime asOf}) {
    final items = <InsightItem>[];

    // القواعد 1..11 — إعادة استخدام خدمة التنبيهات بلا تكرار منطق.
    for (final a in alerts.collect(asOf: asOf)) {
      items.add(InsightItem(
        rule: _alertRuleOf[a.kind] ?? 1,
        severity: a.severity,
        titleAr: a.titleAr,
        detailAr: a.detailAr,
        ref: a.ref,
        valueMinor: a.valueMinor,
      ));
    }

    // القاعدة 12 — أصناف بهامش سالب: السعر الفعلي أدنى من تكلفة WAC.
    for (final item in db.items.values) {
      if (item.isDeleted) continue;
      final price = item.effectiveSellingPriceMinor;
      if (price <= 0) continue;
      if (item.costMinor > price) {
        items.add(InsightItem(
          rule: 12,
          severity: AlertSeverity.warning,
          titleAr: 'الصنف ${item.name} بهامش سالب',
          detailAr: 'السعر ${price} أدنى من التكلفة ${item.costMinor} — '
              'كل بيع منه يخسر بالوحدة. راجع السعر أو التكلفة.',
          ref: item.id,
          valueMinor: item.costMinor - price,
        ));
      }
    }

    // القاعدة 13 — حارس ميزان اليومية: قيد غير متوازن فساد بنيوي حرج.
    for (final e in db.journalEntries) {
      if (e.totalDebitMinor != e.totalCreditMinor) {
        items.add(InsightItem(
          rule: 13,
          severity: AlertSeverity.critical,
          titleAr: 'قيد غير متوازن ${e.id}',
          detailAr: 'مدين ${e.totalDebitMinor} مقابل دائن '
              '${e.totalCreditMinor} — فساد بنيوي يمنع أي اعتماد للتقارير.',
          ref: e.id,
          valueMinor: e.totalDebitMinor - e.totalCreditMinor,
        ));
      }
    }

    // القاعدة 14 — حارس مخزون سالب: كمية دون الصفر مستحيلة محاسبياً.
    for (final item in db.items.values) {
      if (item.isDeleted) continue;
      if (item.qty < 0) {
        items.add(InsightItem(
          rule: 14,
          severity: AlertSeverity.critical,
          titleAr: 'مخزون سالب للصنف ${item.name}',
          detailAr: 'الكمية ${item.qty} دون الصفر — راجع حركات الصرف '
              'والمرتجعات فوراً قبل أي بيع إضافي.',
          ref: item.id,
          valueMinor: item.qty,
        ));
      }
    }

    // القاعدة 15 — مخزون حي بلا تكلفة معلومة: كمية موجبة وتكلفة صفرية.
    for (final item in db.items.values) {
      if (item.isDeleted) continue;
      if (item.qty > 0 && item.costMinor <= 0) {
        items.add(InsightItem(
          rule: 15,
          severity: AlertSeverity.warning,
          titleAr: 'الصنف ${item.name} بلا تكلفة معلومة',
          detailAr: 'الكمية ${item.qty} بتكلفة صفرية — أرباح التقارير '
              'عليه مضخّمة. سجّل استلاماً بسعر حقيقي.',
          ref: item.id,
        ));
      }
    }

    // القاعدة 16 — عملاء تجاوزوا حد الائتمان من أرصدة الذمم المدينة.
    final receivables = <String, int>{};
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (!l.account.startsWith('accounts-receivable-')) continue;
        final id = l.account.substring('accounts-receivable-'.length);
        receivables[id] = (receivables[id] ?? 0) + (l.debitMinor - l.creditMinor);
      }
    }
    final ids = receivables.keys.toList()..sort();
    for (final id in ids) {
      final outstanding = receivables[id] ?? 0;
      if (outstanding <= 0) continue;
      final Customer? customer = db.customers[id];
      if (customer == null || customer.isDeleted) continue;
      if (outstanding > customer.creditLimitMinor) {
        items.add(InsightItem(
          rule: 16,
          severity: AlertSeverity.critical,
          titleAr: 'العميل ${customer.name} تجاوز حد الائتمان',
          detailAr: 'الذمة $outstanding فوق الحد المعلن '
              '${customer.creditLimitMinor} — أوقف البيع الآجل له.',
          ref: id,
          valueMinor: outstanding - customer.creditLimitMinor,
        ));
      }
    }

    // الترتيب الحتمي: رقم القاعدة ثم المرجع.
    items.sort((a, b) {
      final byRule = a.rule.compareTo(b.rule);
      if (byRule != 0) return byRule;
      return a.ref.compareTo(b.ref);
    });
    return List.unmodifiable(items);
  }
}
