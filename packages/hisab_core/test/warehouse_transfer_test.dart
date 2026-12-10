/// اختبارات تحويلات المستودعات وتتبع الباركود — واجهة 2026.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late InventoryService inventory;
  late WarehouseTransferService transfers;
  final warehouseKeeper = UserSession(userId: 'أمين-1', role: Role.warehouseKeeper, branchId: 1);
  final cashier = UserSession(userId: 'كاشير-1', role: Role.cashier, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);

  setUp(() {
    db = InMemoryDb();
    inventory = InventoryService(db);
    transfers = WarehouseTransferService(db, inventory);
    db.run('seed', (db) {
      inventory.receive(
        itemId: 'IT-1',
        qty: 10,
        unitCostMinor: 900,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: warehouseKeeper.userId,
        at: at,
        docRef: 'seed-1',
      );
    });
  });

  test('التحويل يسجل حركتين بنفس التكلفة، والأرصدة مشتقة لكل مستودع', () {
    db.run('transfer', (db) {
      final t = transfers.transferStock(
        session: warehouseKeeper,
        itemId: 'IT-1',
        qty: 4,
        branchId: 1,
        fromWarehouseId: 1,
        toWarehouseId: 2,
        at: at,
      );
      expect(t.id, startsWith('TRF-'));
      expect(t.unitCostMinor, 900, reason: 'نفس تكلفة الخروج — لا إعادة تسعير');
    });
    expect(db.movements.where((m) => m.type == InventoryMovementType.transferOut).length, 1);
    expect(db.movements.where((m) => m.type == InventoryMovementType.transferIn).length, 1);
    expect(transfers.stockInWarehouse(itemId: 'IT-1', warehouseId: 1), 6);
    expect(transfers.stockInWarehouse(itemId: 'IT-1', warehouseId: 2), 4);
    expect(db.items['IT-1']!.qty, 10, reason: 'الإجمالي لا يتغير');
    expect(db.audit.verify(), isTrue);
  });

  test('التحويل من رصيد مستودع ناقص مرفوض قبل الكتابة', () {
    final movementsBefore = db.movements.length;
    // المستودع 2 فارغ (الرصيد المشتق = 0) — التحويل منه مرفوض.
    expect(
      () => db.run('fail', (db) => transfers.transferStock(
            session: warehouseKeeper,
            itemId: 'IT-1',
            qty: 1,
            branchId: 1,
            fromWarehouseId: 2,
            toWarehouseId: 1,
            at: at,
          )),
      throwsA(isA<InsufficientStockException>()),
    );
    expect(db.movements.length, movementsBefore, reason: 'لا حركة لعملية فشلت');
    expect(db.audit.verify(), isTrue);
  });

  test('الباركود: تسجيل أمين المخزن، تكراره مرفوض، والتحويل بالمسح يعمل', () {
    db.run('barcode', (db) {
      transfers.registerBarcode(
        session: warehouseKeeper,
        barcode: 'BC-100',
        itemId: 'IT-1',
        at: at,
      );
      expect(transfers.findByBarcode('BC-100'), 'IT-1');
      final t = transfers.transferByBarcode(
        session: warehouseKeeper,
        barcode: 'BC-100',
        qty: 2,
        branchId: 1,
        fromWarehouseId: 1,
        toWarehouseId: 2,
        at: at,
      );
      expect(t.barcode, 'BC-100');
      expect(t.itemId, 'IT-1');
    });
    expect(transfers.stockInWarehouse(itemId: 'IT-1', warehouseId: 2), 2);
    expect(
      () => db.run('dup', (db) => transfers.registerBarcode(
            session: warehouseKeeper,
            barcode: 'BC-100',
            itemId: 'IT-1',
            at: at,
          )),
      throwsStateError,
      reason: 'لا تكرار في سجل الباركود',
    );
    expect(
      () => db.run('unknown', (db) => transfers.registerBarcode(
            session: warehouseKeeper,
            barcode: 'BC-200',
            itemId: 'IT-GHOST',
            at: at,
          )),
      throwsStateError,
    );
    expect(db.audit.verify(), isTrue);
  });

  test('الصلاحيات: الكاشير محجوب من التحويل والباركود (رفض طبقة الخدمة)', () {
    expect(
      () => db.run('deny', (db) => transfers.transferStock(
            session: cashier,
            itemId: 'IT-1',
            qty: 1,
            branchId: 1,
            fromWarehouseId: 1,
            toWarehouseId: 2,
            at: at,
          )),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(
      () => db.run('deny-bc', (db) => transfers.registerBarcode(
            session: cashier,
            barcode: 'BC-X',
            itemId: 'IT-1',
            at: at,
          )),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(db.warehouseTransfers.isEmpty, isTrue);
    expect(db.itemBarcodes.isEmpty, isTrue);
    expect(db.audit.length, 1, reason: 'سطر استلام البذرة فقط');
  });

  test('التحويل إلى نفس المستودع أو بأبعاد صفرية مرفوض (القاعدة 3)', () {
    expect(
      () => db.run('same', (db) => transfers.transferStock(
            session: warehouseKeeper,
            itemId: 'IT-1',
            qty: 1,
            branchId: 1,
            fromWarehouseId: 1,
            toWarehouseId: 1,
            at: at,
          )),
      throwsArgumentError,
    );
    expect(
      () => db.run('zero', (db) => transfers.transferStock(
            session: warehouseKeeper,
            itemId: 'IT-1',
            qty: 1,
            branchId: 0,
            fromWarehouseId: 1,
            toWarehouseId: 2,
            at: at,
          )),
      throwsStateError,
    );
  });
}
