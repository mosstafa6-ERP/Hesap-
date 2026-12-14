/// اختبارات خط الأساس لنواة المخزون والتكلفة والذرّية (نمط T5 الموثق).
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late InventoryService inventory;

  setUp(() {
    db = InMemoryDb();
    inventory = InventoryService(db);
  });

  test('القرار د3: (100×900 + 100×1200) ÷ 200 = 1050 فوراً', () {
    final c = InventoryService.weightedAverageCostMinor(
      currentQty: 100,
      currentCostMinor: 900,
      incomingQty: 100,
      incomingUnitCostMinor: 1200,
    );
    expect(c, 1050);
  });

  test('القرار د2: التقريب (333 + 334) ÷ 2 → 334', () {
    expect(
      InventoryService.weightedAverageCostMinor(
        currentQty: 1,
        currentCostMinor: 333,
        incomingQty: 1,
        incomingUnitCostMinor: 334,
      ),
      334,
    );
  });

  test('القرار د6: رصيد صفري → تكلفة الدفعة الجديدة', () {
    db.run('test', (db) {
      inventory.receive(itemId: 'IT-1', qty: 5, unitCostMinor: 1000, currency: 'SAR', branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'r-1');
      inventory.issueForSale(itemId: 'IT-1', qty: 5, branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'inv-1');
      final after = inventory.receive(itemId: 'IT-1', qty: 3, unitCostMinor: 1250, currency: 'SAR', branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'r-2');
      expect(after.costMinor, 1250, reason: 'رصيد صفري → تكلفة الدفعة');
    });
  });

  test('الذرّية: فشل الصرف يتراجع بكل شيء ولا يترك حركة ولا سطر تدقيق', () {
    inventory.receive(itemId: 'IT-1', qty: 2, unitCostMinor: 500, currency: 'SAR', branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'r-1');
    final movementsBefore = db.movements.length;
    final auditBefore = db.audit.length;

    expect(
      () => db.run('failed-issue', (db) {
        inventory.issueForSale(itemId: 'IT-1', qty: 99, branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'inv-x');
      }),
      throwsA(isA<InsufficientStockException>()),
    );

    expect(db.movements.length, movementsBefore, reason: 'لا حركة لعملية فشلت');
    expect(db.audit.length, auditBefore, reason: 'لا سطر تدقيق لعملية فشلت');
    expect(db.audit.verify(), isTrue);
    expect(db.items['IT-1']!.qty, 2);
    expect(db.peekSequence('inventory-movement'), 1, reason: 'العداد لا يُستهلك عند الفشل');
  });

  test('المخزون الناقص مرفوض، والأبعاد إلزامية على كل حركة (القاعدة 3)', () {
    expect(
      () => db.run('x', (db) => inventory.issueForSale(itemId: 'NOPE', qty: 1, branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'inv-1')),
      throwsStateError,
    );
    expect(
      () => db.run('y', (db) => inventory.receive(itemId: 'IT-2', qty: 1, unitCostMinor: 10, currency: 'SAR', branchId: 0, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'r-9')),
      throwsStateError,
      reason: 'القاعدة 3: أبعاد الفرع والمستودع',
    );
  });

  test('كل حركة تحمل فرع ومستودع موجبين بعد عمليات تركيبية', () {
    db.run('cycle', (db) {
      inventory.receive(itemId: 'IT-A', qty: 10, unitCostMinor: 900, currency: 'SAR', branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'r-1');
      inventory.issueForSale(itemId: 'IT-A', qty: 4, branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'inv-1');
    });
    for (final m in db.movements) {
      expect(m.branchId, greaterThan(0));
      expect(m.warehouseId, greaterThan(0));
    }
    expect(db.audit.verify(), isTrue);
  });

  test('حذف الصنف منطقي: يبقى في الجدول والصرف عليه مرفوض (القاعدة 2)', () {
    db.run('c', (db) {
      inventory.receive(itemId: 'IT-D', qty: 3, unitCostMinor: 700, currency: 'SAR', branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'r-1');
      inventory.deactivateItem(itemId: 'IT-D', by: 'مدير', reason: 'إيقاف صنف');
    });
    expect(db.items['IT-D']!.isDeleted, isTrue, reason: 'يبقى في الجدول');
    expect(
      () => db.run('x', (db) => inventory.issueForSale(itemId: 'IT-D', qty: 1, branchId: 1, warehouseId: 1, actor: 'أ', at: DateTime.utc(2026, 12, 6), docRef: 'inv-9')),
      throwsA(isA<DeletedEntityException>()),
    );
  });
}
