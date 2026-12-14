/// تحويلات المستودعات وتتبع الباركود — واجهة 2026 (تنفيذ مباشر بقرار المالك).
///
/// - التحويل يسجل حركتين موقعتين بالأبعاد: خروج من المستودع المصدر ودخول إلى
///   الهدف بنفس تكلفة الوحدة (لا إعادة تسعير — القاعدة 3).
/// - الرصيد لكل مستودع يُشتق من الحركات لا من حالة الصنف الإجمالية
///   («أرقام التقارير تُشتق من القيود» — قاعدة بروتوكول العمل).
/// - الباركود: سجل إلحاقي barcode → itemId مع رفض التكرار، والتحويل بالمسح
///   يمر عبر نفس مسار التحويل (رفض الخدمة أولاً — البند 9).
/// - المال int حصراً (القاعدة 1) وكل عملية ذرّية داخل [InMemoryDb.run].
library;

import 'package:governance/governance.dart';

import 'batches.dart';
import 'in_memory_db.dart';
import 'inventory_movement.dart';
import 'inventory_service.dart';

/// سجل تحويل مستودعات — غير قابل للتعديل بعد الإنشاء.
class WarehouseTransferState {
  final String id;
  final String itemId;
  final int qty;
  final int unitCostMinor;
  final String currency;
  final int branchId;
  final int fromWarehouseId;
  final int toWarehouseId;
  final String? barcode;
  final String transferredBy;
  final DateTime at;

  WarehouseTransferState({
    required this.id,
    required this.itemId,
    required int qty,
    required this.unitCostMinor,
    required this.currency,
    required this.branchId,
    required this.fromWarehouseId,
    required this.toWarehouseId,
    required this.barcode,
    required this.transferredBy,
    required this.at,
  }) : qty = IntAudit.requirePositive(qty, name: 'qty');

  @override
  String toString() =>
      'WarehouseTransfer($id): $qty× $itemId من مستودع $fromWarehouseId إلى '
      '$toWarehouseId بسعر $unitCostMinor ($currency)';
}

/// خدمة التحويلات والباركود — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class WarehouseTransferService {
  final InMemoryDb db;
  final InventoryService inventory;

  WarehouseTransferService(this.db, this.inventory);

  /// تسجيل باركود لصنف — أمين المخزن أو المدير؛ يرفض التكرار والصنف المجهول.
  void registerBarcode({
    required UserSession session,
    required String barcode,
    required String itemId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.transferStock);
    if (barcode.trim().isEmpty) {
      throw ArgumentError('الباركود إلزامي');
    }
    if (!db.items.containsKey(itemId)) {
      throw StateError('الصنف غير موجود ($itemId) — سجّل الصنف أولاً');
    }
    if (db.itemBarcodes.containsKey(barcode)) {
      final existing = db.itemBarcodes[barcode];
      throw StateError('الباركود مسجل مسبقاً للصنف «$existing» — لا تكرار');
    }
    db.itemBarcodes[barcode] = itemId;
    db.audit.append(
      actor: session.userId,
      action: 'barcode-registered',
      docType: 'barcode',
      docRef: barcode,
      payload: {'itemId': itemId},
      at: at,
    );
  }

  /// البحث بالباركود — يعيّد معرّف الصنف أو null (قراءة لا تُدقّق سطر تدقيق).
  String? findByBarcode(String barcode) => db.itemBarcodes[barcode];

  /// تحويل بالباركود: يفك الباركود ثم ينفذ التحويل نفسه.
  WarehouseTransferState transferByBarcode({
    required UserSession session,
    required String barcode,
    required int qty,
    required int branchId,
    required int fromWarehouseId,
    required int toWarehouseId,
    required DateTime at,
  }) {
    final itemId = findByBarcode(barcode);
    if (itemId == null) {
      throw StateError('باركود غير مسجل ($barcode)');
    }
    return transferStock(
      session: session,
      itemId: itemId,
      qty: qty,
      branchId: branchId,
      fromWarehouseId: fromWarehouseId,
      toWarehouseId: toWarehouseId,
      at: at,
      barcode: barcode,
    );
  }

  /// تحويل كمية بين مستودعين داخل الفرع — أمين المخزن أو المدير.
  ///
  /// يرفض الكمية الأكبر من الرصيد المشتق للمستودع المصدر قبل أي كتابة،
  /// ويسجل حركتَي transferOut/transferIn بنفس تكلفة الوحدة الحالية.
  WarehouseTransferState transferStock({
    required UserSession session,
    required String itemId,
    required int qty,
    required int branchId,
    required int fromWarehouseId,
    required int toWarehouseId,
    required DateTime at,
    String? barcode,
  }) {
    Rbac.check(session, Permission.transferStock);
    if (fromWarehouseId <= 0 || toWarehouseId <= 0) {
      throw StateError('أبعاد المستودعين إلزامية وموجبة (القاعدة 3)');
    }
    if (branchId <= 0) {
      throw StateError('بُعد الفرع إلزامي (القاعدة 3)');
    }
    if (fromWarehouseId == toWarehouseId) {
      throw ArgumentError('التحويل إلى نفس المستودع مرفوض');
    }
    final item = db.items[itemId];
    if (item == null) {
      throw StateError('الصنف غير موجود ($itemId)');
    }
    if (item.isDeleted) {
      throw DeletedEntityException('item', itemId, item.deletion.deletedReason ?? '');
    }
    // الرصيد المتاح في المستودع المصدر مشتق من الحركات.
    final availableInSource = stockInWarehouse(itemId: itemId, warehouseId: fromWarehouseId);
    if (availableInSource < qty) {
      throw InsufficientStockException(itemId, qty, availableInSource);
    }
    final unitCost = item.costMinor;
    final id = 'TRF-${db.nextSequence('warehouse-transfer')}';

    db.movements.add(InventoryMovement(
      id: 'mov-$id-out',
      itemId: itemId,
      itemName: item.name,
      type: InventoryMovementType.transferOut,
      qty: qty,
      unitCostMinor: unitCost,
      currency: item.currency,
      branchId: branchId,
      warehouseId: fromWarehouseId,
      docType: 'warehouse-transfer',
      docRef: id,
      at: at,
    ));
    db.movements.add(InventoryMovement(
      id: 'mov-$id-in',
      itemId: itemId,
      itemName: item.name,
      type: InventoryMovementType.transferIn,
      qty: qty,
      unitCostMinor: unitCost,
      currency: item.currency,
      branchId: branchId,
      warehouseId: toWarehouseId,
      docType: 'warehouse-transfer',
      docRef: id,
      at: at,
    ));

    final state = WarehouseTransferState(
      id: id,
      itemId: itemId,
      qty: qty,
      unitCostMinor: unitCost,
      currency: item.currency,
      branchId: branchId,
      fromWarehouseId: fromWarehouseId,
      toWarehouseId: toWarehouseId,
      barcode: barcode,
      transferredBy: session.userId,
      at: at,
    );
    db.warehouseTransfers.add(state);
    // T10: الصرف من دفعات المصدر — الصالح أولاً بالأقرب انتهاءً، والمنتهي
    // استثناء موثق أخيراً؛ وينشأ في المستودع الهدف دفعة بلا صلاحية موثقة.
    BatchService(db, inventory).consumeFefo(
      itemId: itemId,
      warehouseId: fromWarehouseId,
      qty: qty,
      at: at,
      actor: session.userId,
      docType: 'warehouse-transfer',
      docRef: id,
      allowExpired: true,
      expiredFirst: false,
    );
    if (BatchService(db, inventory).isTracked(itemId)) {
      final batchId = 'BATCH-${db.nextSequence('batch')}';
      db.batches[batchId] = BatchState(
        id: batchId,
        itemId: itemId,
        qty: qty,
        unitCostMinor: unitCost,
        currency: item.currency,
        branchId: branchId,
        warehouseId: toWarehouseId,
        expiryDate: null,
        receivedAt: at,
        sourceType: 'transfer',
        docRef: id,
      );
    }
    db.audit.append(
      actor: session.userId,
      action: 'warehouse-transfer',
      docType: 'warehouse-transfer',
      docRef: id,
      payload: {
        'itemId': itemId,
        'qty': qty,
        'unitCostMinor': unitCost,
        'fromWarehouseId': fromWarehouseId,
        'toWarehouseId': toWarehouseId,
        'barcode': barcode,
      },
      at: at,
    );
    return state;
  }

  /// الرصيد المشتق لصنف في مستودع محدد: مجموع الداخل − مجموع الخارج.
  int stockInWarehouse({required String itemId, required int warehouseId}) {
    var qty = 0;
    for (final m in db.movements) {
      if (m.itemId != itemId || m.warehouseId != warehouseId) continue;
      qty += m.isInbound ? m.qty : -m.qty;
    }
    return qty;
  }

  /// أرصدة صنف في كل المستودعات — للواجهات والتقارير.
  Map<int, int> stockByWarehouse(String itemId) {
    final map = <int, int>{};
    for (final m in db.movements.where((m) => m.itemId == itemId)) {
      final delta = m.isInbound ? m.qty : -m.qty;
      map[m.warehouseId] = (map[m.warehouseId] ?? 0) + delta;
    }
    return Map.unmodifiable(map);
  }
}
