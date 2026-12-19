/// اختبارات شعارات الوكيل الذكي بالتنبيهات — بطاقة ERP 2026.
///
/// تُثبت أن الشعارات تجميع حصراً لخدمة التنبيهات المعتمدة بلا فحص مكرر:
/// 1) القاعدة السليمة: صفر شارات وحالة «سليمة» صريحة.
/// 2) كل شارة = نوع واحد بعدّه وشدته القصوى وتسميته العربية الثابتة.
/// 3) الإشعارات مرتبطة بالشارة فعلياً — عدد الشارة يساوي إشعاراتها.
/// 4) الترتيب الحتمي: الحرج أولاً ثم اسم النوع — لا عشوائية أبداً.
/// 5) التجميع يزيد العدّ ولا يضاعف الشارات (دفعتان منتهيتان = شارة واحدة بعدّ 2).
/// 6) القيم المالية تجتمع على الشارة، وbadgeOf يجد النوع المحدد أو null.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  late InventoryService inventory;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);
  late AgentBadgeService badges;

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    badges = AgentBadgeService(db, AlertService(db));
  });

  test('القاعدة السليمة: صفر شارات وحالة سلامة صريحة نصها العربي', () {
    final summary = badges.badges(asOf: at);
    expect(summary.isSafe, isTrue);
    expect(summary.badges, isEmpty);
    expect(summary.totalNotifications, 0);
    expect(summary.criticalCount, 0);
    expect(summary.statusAr, contains('سليمة'));
  });

  test('شارة النفاد حرج بتسميتها العربية وإشعاراتها كاملة مرتبطة بها', () {
    db.run('seed', (db) {
      inventory.receive(
        itemId: 'IT-1', qty: 2, unitCostMinor: 900, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 'seed-1',
      );
      inventory.issueForSale(
        itemId: 'IT-1', qty: 2, branchId: 1, warehouseId: 1,
        actor: manager.userId, at: at, docRef: 'drain-1',
      );
    });
    final summary = badges.badges(asOf: at);
    expect(summary.isSafe, isFalse);
    expect(summary.badges.length, 1, reason: 'نوع واحد = شارة واحدة');
    final badge = summary.badges.single;
    expect(badge.kind, AlertKind.outOfStock);
    expect(badge.severity, AlertSeverity.critical);
    expect(badge.labelAr, 'نفاد مخزون');
    expect(badge.count, 1);
    expect(badge.notifications.length, badge.count);
    expect(badge.notifications.single.titleAr, contains('IT-1'));
    expect(badge.sampleRef, 'IT-1');
    expect(summary.criticalCount, 1);
  });

  test('التجميع لا يضاعف الشارات: نفاد صنفين وتقرب ثالث = ثلاث شارات بعدّاتها', () {
    db.run('seed', (db) {
      inventory.receive(
        itemId: 'IT-A', qty: 1, unitCostMinor: 500, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 's-a',
      );
      inventory.receive(
        itemId: 'IT-B', qty: 1, unitCostMinor: 500, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 's-b',
      );
      inventory.defineItem(
        session: manager,
        itemId: 'IT-C', name: 'صنف التقرب', currency: 'SYP',
        branchId: 1, warehouseId: 1, at: at, minQty: 10,
      );
      inventory.receive(
        itemId: 'IT-C', qty: 5, unitCostMinor: 500, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId,
        at: at, docRef: 's-c',
      );
      inventory.issueForSale(
        itemId: 'IT-A', qty: 1, branchId: 1, warehouseId: 1,
        actor: manager.userId, at: at, docRef: 'd-a',
      );
      inventory.issueForSale(
        itemId: 'IT-B', qty: 1, branchId: 1, warehouseId: 1,
        actor: manager.userId, at: at, docRef: 'd-b',
      );
    });
    final summary = badges.badges(asOf: at);
    expect(summary.totalNotifications, 3);
    expect(summary.badges.length, 2,
        reason: 'النفادان يتجمعان في شارة والتحذير شارة مستقلة');
    final outOfStock = summary.badges
        .firstWhere((b) => b.kind == AlertKind.outOfStock);
    expect(outOfStock.count, 2, reason: 'الشارة تجمع ولا تضاعف');
    expect(outOfStock.notifications.length, 2);
    final lowStock = summary.badges
        .firstWhere((b) => b.kind == AlertKind.lowStock);
    expect(lowStock.severity, AlertSeverity.warning);
    expect(lowStock.labelAr, 'تحت حد الطلب');
    // الترتيب الحتمي: الحرج قبل التحذير.
    expect(summary.badges.first.kind, AlertKind.outOfStock);
  });

  test('القيم المالية تتجمع على الشارة: صندوق سالب بقيمته الفعلية', () {
    db.run('negative-register', (db) {
      cash.createRegister(
        session: manager,
        id: 'R1',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      // حالة الصندوق السالب كما تفحصها خدمة التنبيهات حصراً (balanceMinor
      // سالب) — حقن حالة مباشرة لاختبار التجميع بلا مرور بمسار الصرف.
      db.cashRegisters['R1'] =
          db.cashRegisters['R1']!.withBalance(-1500);
    });
    final summary = badges.badges(asOf: at);
    final badge = summary.badges.single;
    expect(badge.kind, AlertKind.cashNegative);
    expect(badge.count, 1);
    expect(badge.totalValueMinor, -1500,
        reason: 'مجموع القيم المرتبطة بالإشعار الواحد');
  });

  test('badgeOf يجد النوع المحدد ويرجع null للنوع الخالي من التنبيهات', () {
    db.run('seed', (db) {
      inventory.receive(
        itemId: 'IT-1', qty: 0 + 1, unitCostMinor: 900, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 'seed-1',
      );
    });
    final summary = badges.badges(asOf: at);
    expect(summary.isSafe, isTrue,
        reason: 'صنف بكمية وسط حد صفر — لا تنبيه');
    expect(badges.badgeOf(AlertKind.outOfStock, asOf: at), isNull);
    expect(badges.badgeOf(AlertKind.fxRateMissing, asOf: at), isNull);
  });

  test('عتبات الفحص تُمرر كما هي: نافذة الموشك تتسع وتضيف شارة صلاحية', () {
    db.run('expiring-batch', (db) {
      inventory.receive(
        itemId: 'IT-1', qty: 5, unitCostMinor: 900, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 'seed-1',
      );
      // دفعة تنتهي بعد 20 يوماً — داخل نافذة 30 الافتراضية وخارج 7.
      BatchService(db, inventory).receiveBatch(
        session: manager,
        itemId: 'IT-1', qty: 5, unitCostMinor: 900, currency: 'SYP',
        expiryDate: at.add(const Duration(days: 20)),
        branchId: 1, warehouseId: 1, at: at,
        docRef: 'batch-1',
      );
    });
    final narrow = badges.badges(
        asOf: at, expiringDays: 7, overdueDays: 60);
    expect(narrow.badges, isEmpty, reason: 'خارج نافذة 7 أيام');
    final wide = badges.badges(asOf: at, expiringDays: 30);
    final badge = wide.badges.single;
    expect(badge.kind, AlertKind.batchExpiringSoon);
    expect(badge.labelAr, 'صلاحية موشكة');
    expect(badge.severity, AlertSeverity.warning);
  });
}
