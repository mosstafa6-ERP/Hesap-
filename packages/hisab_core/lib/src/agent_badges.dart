/// شعارات الوكيل الذكي بالتنبيهات — بطاقة ERP 2026: الوكيل يحوّل فحوصه
/// الحية إلى شعارات عربية مرقّمة على لوحة القيادة، وكل شارة تفتح
/// إشعاراتها المرتبة مباشرة.
///
/// تجميع حصراً — تُبنى الشعارات من خدمة التنبيهات المعتمدة (AlertService)
/// فلا فحص مكرر ولا مصدر ثانٍ للحقيقة: كل شارة = نوع تنبيه واحد بعدد
/// حالاته وأعلى شدة ضمنه ومجموع قيمه المالية، وترتيبها حتمي (الحرج
/// أولاً ثم النوع بالأبجدية) فلا عشوائية ولا تكرار.
/// - كل شارة تحمل إشعاراتها الفعلية (AlertItem) كي يعرضها النقر فوراً.
/// - الحالة الآمنة صريحة: لا تنبيهات إطلاقاً تعني «كل المؤشرات سليمة».
/// - المال int بالوحدة الصغرى حصراً بلا double (القاعدة 1).
library;

import 'alerts.dart';
import 'in_memory_db.dart';

/// شارة وكيل ذكي واحدة — نوع تنبيه مجمّع بعدّه وشدته وأقسى إشعاراته.
class AgentBadge {
  final AlertKind kind;

  /// أعلى شدة ضمن إشعارات النوع — تحدد لون الشارة في الواجهة.
  final AlertSeverity severity;
  final int count;

  /// اسم النوع بالعربية كما يظهر على الشارة.
  final String labelAr;

  /// مجموع القيم المالية المرتبطة بالإشعارات إن وُجدت (بالوحدة الصغرى).
  final int totalValueMinor;

  /// مرجع أول إشعار (الأقسى) — للفهم السريع قبل فتح القائمة.
  final String sampleRef;

  /// إشعارات الشارة الفعلية مرتبة حتماً كما رتبتها خدمة التنبيهات.
  final List<AlertItem> notifications;

  AgentBadge({
    required this.kind,
    required this.severity,
    required this.count,
    required this.labelAr,
    required this.totalValueMinor,
    required this.sampleRef,
    required List<AlertItem> notifications,
  }) : notifications = List.unmodifiable(notifications);
}

/// ملخص شعارات الوكيل — الشعارات المرتبة + حالة السلامة الصريحة.
class AgentBadgeSummary {
  final DateTime asOf;
  final List<AgentBadge> badges;
  final int totalNotifications;
  final int criticalCount;

  AgentBadgeSummary({
    required this.asOf,
    required List<AgentBadge> badges,
    required this.totalNotifications,
    required this.criticalCount,
  }) : badges = List.unmodifiable(badges);

  /// السلامة الصريحة: صفر تنبيهات إطلاقاً — يعرض الوكيل «سليم».
  bool get isSafe => totalNotifications == 0;

  /// سطر الحالة بالعربية للوحة القيادة.
  String get statusAr => isSafe
      ? 'كل المؤشرات سليمة — لا تنبيهات حالياً'
      : 'تنبيهات قائمة: ${totalNotifications} منها ${criticalCount} حرج';
}

/// خدمة الشعارات — تُنشأ على القاعدة وخدمة التنبيهات وتجمّعها.
class AgentBadgeService {
  final InMemoryDb db;
  final AlertService alerts;

  AgentBadgeService(this.db, this.alerts);

  /// تسميات الأنواع بالعربية — هوية ثابتة للشارة والاختبار معاً.
  static const Map<AlertKind, String> _kindLabels = {
    AlertKind.outOfStock: 'نفاد مخزون',
    AlertKind.lowStock: 'تحت حد الطلب',
    AlertKind.batchExpired: 'صلاحية منتهية',
    AlertKind.batchExpiringSoon: 'صلاحية موشكة',
    AlertKind.receivableOverdue: 'ذمم متأخرة',
    AlertKind.payableDue: 'مستحقات موردون',
    AlertKind.cashNegative: 'صندوق سالب',
    AlertKind.fxRateMissing: 'سعر الصرف',
    AlertKind.saasExpired: 'اشتراك منتهٍ',
    AlertKind.saasEndingSoon: 'اشتراك موشك',
    AlertKind.saasInvoiceUnpaid: 'فاتورة اشتراك',
    AlertKind.payrollPending: 'مسيور الرواتب',
    AlertKind.assetDepreciationPending: 'إهلاك الأصول',
  };

  /// شعارات اللحظة — تجميع التنبيهات حصراً بترتيب حتمي (شدة ← نوع).
  ///
  /// [expiringDays]/[overdueDays] عتبات الفحص تُمرر للخدمة الأساسية كما هي.
  AgentBadgeSummary badges({
    required DateTime asOf,
    int expiringDays = 30,
    int overdueDays = 60,
  }) {
    final items =
        alerts.collect(asOf: asOf, expiringDays: expiringDays, overdueDays: overdueDays);
    final byKind = <AlertKind, List<AlertItem>>{};
    for (final item in items) {
      byKind.putIfAbsent(item.kind, () => <AlertItem>[]).add(item);
    }

    final badges = <AgentBadge>[];
    final kinds = byKind.keys.toList()..sort((a, b) => a.name.compareTo(b.name));
    for (final kind in kinds) {
      final list = byKind[kind]!;
      final topSeverity = list
          .map((a) => a.severity)
          .reduce((a, b) => a.rank <= b.rank ? a : b);
      badges.add(AgentBadge(
        kind: kind,
        severity: topSeverity,
        count: list.length,
        labelAr: _kindLabels[kind] ?? kind.name,
        totalValueMinor:
            list.fold(0, (acc, a) => acc + (a.valueMinor ?? 0)),
        sampleRef: list.first.ref,
        notifications: List<AlertItem>.of(list),
      ));
    }
    // الترتيب الحتمي النهائي: الأقسى أولاً ثم اسم النوع.
    badges.sort((a, b) {
      final bySeverity = a.severity.rank.compareTo(b.severity.rank);
      if (bySeverity != 0) return bySeverity;
      return a.kind.name.compareTo(b.kind.name);
    });
    return AgentBadgeSummary(
      asOf: asOf,
      badges: badges,
      totalNotifications: items.length,
      criticalCount: items
          .where((a) => a.severity == AlertSeverity.critical)
          .length,
    );
  }

  /// شارة نوع واحد — للنقر من الواجهة على شارة محددة.
  AgentBadge? badgeOf(AlertKind kind, {required DateTime asOf}) {
    for (final b in badges(asOf: asOf).badges) {
      if (b.kind == kind) return b;
    }
    return null;
  }
}
