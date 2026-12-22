/// خدمة المخزون — سياسة التكلفة بالمتوسط المرجح بلقطة ذرّية (T5/T7/T8).
///
/// القرارات الموثقة المطبقة:
/// د2 — المتوسط المرجح بالوحدة الصغرى، تقريب نصف وحدة أو أكثر لأعلى.
/// د3 — الاستلام يحدّث التكلفة فوراً بنسخة واحدة (الكمية والتكلفة معاً ذرّياً).
/// د4 — البيع يأخذ لقطة تكلفة اللحظة في سطر الفاتورة.
/// د5 — المرتجع بسعر الاستلام الأصلي ولا يعيد تسعير WAC؛ الفرق مدمج في الرصيد.
/// د6 — عند رصيد صفري، تكلفة الدفعة الجديدة هي التكلفة المعتمدة.
library;

import 'package:governance/governance.dart';

import 'batches.dart';
import 'in_memory_db.dart';
import 'inventory_movement.dart';

/// تُرمى عند صرف كمية أكبر من الرصيد.
class InsufficientStockException implements Exception {
  final String itemId;
  final int requested;
  final int available;
  InsufficientStockException(this.itemId, this.requested, this.available);

  @override
  String toString() =>
      'InsufficientStockException: الصنف «$itemId» رصيده $available والطلب $requested — مخزون ناقص مرفوض';
}

/// تُرمى عند عملة مخالفة لدالة الصنف.
class ItemCurrencyMismatchException implements Exception {
  final String itemId;
  final String expected;
  final String actual;
  ItemCurrencyMismatchException(this.itemId, this.expected, this.actual);

  @override
  String toString() =>
      'ItemCurrencyMismatchException: الصنف «$itemId» عملته التعاقدية $expected والممرّر $actual';
}

/// خدمة المخزون — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class InventoryService {
  final InMemoryDb db;

  InventoryService(this.db);

  /// المتوسط المرجح بالوحدة الصغرى — القرار د2 بدقته الموثقة:
  /// مثال: (333 + 334) ÷ 2 → 334 (نصف وحدة أو أكثر لأعلى).
  static int weightedAverageCostMinor({
    required int currentQty,
    required int currentCostMinor,
    required int incomingQty,
    required int incomingUnitCostMinor,
  }) {
    if (currentQty < 0 || incomingQty < 0) {
      throw ArgumentError('الكميات لا تكون سالبة');
    }
    final total = currentQty * currentCostMinor + incomingQty * incomingUnitCostMinor;
    final q = currentQty + incomingQty;
    if (q <= 0) throw ArgumentError('مجموع الكميات موجب');
    return IntAudit.roundHalfUpDiv(total, q);
  }

  /// استلام بضاعة: يحدّث الكمية والتكلفة فوراً بنسخة واحدة (د3) ويسجل حركة.
  ///
  /// 6.6.0: ختم معلومات آخر شراء أجنبي ([foreignCostMinor] و[foreignRateMicro]
  /// استرشادية للعرض) وتعليم عملة WAC — لا تمس حساب المتوسط المرجح نفسه.
  ItemState receive({
    required String itemId,
    required int qty,
    required int unitCostMinor,
    required String currency,
    required int branchId,
    required int warehouseId,
    required String actor,
    required DateTime at,
    String docType = 'receive',
    required String docRef,
    int foreignCostMinor = 0,
    int foreignRateMicro = 0,
  }) {
    IntAudit.requirePositive(qty, name: 'qty');
    final existing = db.items[itemId];
    if (existing != null && existing.currency != currency) {
      throw ItemCurrencyMismatchException(itemId, existing.currency, currency);
    }
    final name = existing?.name ?? itemId;
    final newQty = (existing?.qty ?? 0) + qty;
    final newCost = existing == null || existing.qty == 0
        ? unitCostMinor // د6: رصيد صفري → تكلفة الدفعة الجديدة
        : weightedAverageCostMinor(
            currentQty: existing.qty,
            currentCostMinor: existing.costMinor,
            incomingQty: qty,
            incomingUnitCostMinor: unitCostMinor,
          );
    final state = ((existing ?? ItemState(
      id: itemId,
      name: name,
      qty: 0,
      costMinor: 0,
      currency: currency,
    )).withStock(qty: newQty, costMinor: newCost))
        .withMeta(wacCurrencyCode: currency)
        .withLastPurchase(
      foreignCostMinor: foreignCostMinor,
      rateMicro: foreignRateMicro,
    );
    db.items[itemId] = state;

    _appendMovement(
      itemId: itemId,
      itemName: name,
      type: InventoryMovementType.purchaseIn,
      qty: qty,
      unitCostMinor: unitCostMinor,
      currency: currency,
      branchId: branchId,
      warehouseId: warehouseId,
      docType: docType,
      docRef: docRef,
      at: at,
      actor: actor,
    );
    return state;
  }

  /// تعريف/تحديث بطاقة الصنف التجارية — إنشاء صنف جديد أو تحديث بيانات
  /// صنف قائم (الاسم، الوحدة، الأسعار الثلاثة، الحد الأدنى) دون أي حركة
  /// مخزون. صلاحية [Permission.manageProducts] (أمين المخزن والمدير).
  ///
  /// للصنف الجديد يُقبل باراميتر مخزون افتتاحي اختياري ([openingQty] مع
  /// [openingUnitCostMinor]) يُقيَّد كاستلام افتتاحي عبر [receive] — فلا
  /// يُنشأ صنف بلا تكلفة معلومة أبداً.
  ItemState defineItem({
    required UserSession session,
    required String itemId,
    required String name,
    required String currency,
    required int branchId,
    required int warehouseId,
    required DateTime at,
    String unit = 'قطعة',
    int minQty = 0,
    int retailPriceMinor = 0,
    int wholesalePriceMinor = 0,
    int halfWholesalePriceMinor = 0,
    bool isFixedPrice = false,
    int fixedSellingPriceMinor = 0,
    String sellingCurrencyCode = '',
    int openingQty = 0,
    int openingUnitCostMinor = 0,
    String docRef = 'define-item',
  }) {
    Rbac.check(session, Permission.manageProducts);
    if (name.trim().isEmpty) {
      throw ArgumentError('اسم الصنف إلزامي');
    }
    if (unit.trim().isEmpty) {
      throw ArgumentError('وحدة الصنف إلزامية');
    }
    if (minQty < 0) {
      throw ArgumentError('الحد الأدنى لا يكون سالباً');
    }
    IntAudit.requireIntMoney(retailPriceMinor, name: 'retailPriceMinor');
    IntAudit.requireIntMoney(
        wholesalePriceMinor, name: 'wholesalePriceMinor');
    IntAudit.requireIntMoney(
        halfWholesalePriceMinor, name: 'halfWholesalePriceMinor');
    IntAudit.requireIntMoney(
        fixedSellingPriceMinor, name: 'fixedSellingPriceMinor');
    if (retailPriceMinor < 0 ||
        wholesalePriceMinor < 0 ||
        halfWholesalePriceMinor < 0 ||
        fixedSellingPriceMinor < 0) {
      throw ArgumentError('الأسعار لا تكون سالبة');
    }
    if (isFixedPrice && fixedSellingPriceMinor <= 0) {
      throw ArgumentError('سعر البيع الثابت يجب أن يكون أكبر من صفر');
    }

    final existing = db.items[itemId];
    if (existing == null) {
      // صنف جديد: بمخزون افتتاحي عبر [receive]، أو برصيد صفري مباشرة
      // (receive يرفض الكمية صفر — فالإنشاء بلا مخزون مسار مستقل).
      final base = openingQty > 0
          ? receive(
              itemId: itemId,
              qty: openingQty,
              unitCostMinor: openingUnitCostMinor,
              currency: currency,
              branchId: branchId,
              warehouseId: warehouseId,
              actor: session.userId,
              at: at,
              docRef: docRef,
            )
          : ItemState(
              id: itemId,
              name: name.trim(),
              qty: 0,
              costMinor: 0,
              currency: currency,
            );
      final meta = base.withMeta(
        name: name.trim(),
        unit: unit.trim(),
        minQty: minQty,
        retailPriceMinor: retailPriceMinor,
        wholesalePriceMinor: wholesalePriceMinor,
        halfWholesalePriceMinor: halfWholesalePriceMinor,
        isFixedPrice: isFixedPrice,
        fixedSellingPriceMinor: fixedSellingPriceMinor,
        sellingCurrencyCode: sellingCurrencyCode,
      );
      db.items[itemId] = meta;
      return meta;
    }
    // صنف قائم: تحديث البيانات التجارية فقط — لا مساس بالمخزون والتكلفة،
    // وعملة الصنف محفوظة ولا تُستبدل بعملة أخرى.
    final meta = existing.withMeta(
      name: name.trim(),
      unit: unit.trim(),
      minQty: minQty,
      retailPriceMinor: retailPriceMinor,
      wholesalePriceMinor: wholesalePriceMinor,
      halfWholesalePriceMinor: halfWholesalePriceMinor,
      isFixedPrice: isFixedPrice,
      fixedSellingPriceMinor: fixedSellingPriceMinor,
      sellingCurrencyCode: sellingCurrencyCode,
    );
    db.items[itemId] = meta;
    return meta;
  }

  /// صرف بيع: يرفض المخزون الناقص، ويعيد تكلفة لقطة اللحظة (د4).
  ///
  /// بطاقة T10: عند وجود دفعات للصنف في المستودع يُصرف FEFO — الأقرب
  /// انتهاءً أولاً، والمنتهي الصلاحية لا يُصرف (يُتلف عبر writeOffExpired).
  int issueForSale({
    required String itemId,
    required int qty,
    required int branchId,
    required int warehouseId,
    required String actor,
    required DateTime at,
    required String docRef,
  }) {
    final item = _requireActiveItem(itemId);
    if (item.qty < qty) {
      throw InsufficientStockException(itemId, qty, item.qty);
    }
    // T10: الصرف FEFO من الدفعات عند وجود تتبّع للمستودع — بلا دفعات: كما هو.
    BatchService(db, this).consumeFefo(
      itemId: itemId,
      warehouseId: warehouseId,
      qty: qty,
      at: at,
      actor: actor,
      docType: 'invoice',
      docRef: docRef,
    );
    final unitCost = item.costMinor;
    db.items[itemId] = item.withStock(qty: item.qty - qty, costMinor: item.costMinor);
    _appendMovement(
      itemId: itemId,
      itemName: item.name,
      type: InventoryMovementType.saleOut,
      qty: qty,
      unitCostMinor: unitCost,
      currency: item.currency,
      branchId: branchId,
      warehouseId: warehouseId,
      docType: 'invoice',
      docRef: docRef,
      at: at,
      actor: actor,
    );
    return unitCost;
  }

  /// إرجاع مرتجع بيع للمخزون داخلًا — بتكلفة لقطة سطر الفاتورة،
  /// والتكلفة الحالية لا تتغير (نمط د5 الموثق لمرتجعات الجانب الآخر).
  void receiveFromSaleReturn({
    required String itemId,
    required int qty,
    required int unitCostMinor,
    required int branchId,
    required int warehouseId,
    required String actor,
    required DateTime at,
    required String docRef,
  }) {
    final item = db.items[itemId];
    if (item == null) {
      throw StateError('مرتجع بيع على صنف غير موجود في قاعدة البيانات ($itemId)');
    }
    if (item.currency.isEmpty) {
      throw StateError('الصنف بلا عملة موثقة');
    }
    db.items[itemId] = item.withStock(qty: item.qty + qty, costMinor: item.costMinor);
    // T10: مرتجع البيع يعود دفعة بلا صلاحية إن كان الصنف متتبّعاً بالدفعات.
    if (BatchService(db, this).isTracked(itemId)) {
      final batchId = 'BATCH-${db.nextSequence('batch')}';
      db.batches[batchId] = BatchState(
        id: batchId,
        itemId: itemId,
        qty: qty,
        unitCostMinor: unitCostMinor,
        currency: item.currency,
        branchId: branchId,
        warehouseId: warehouseId,
        expiryDate: null,
        receivedAt: at,
        sourceType: 'sale-return',
        docRef: docRef,
      );
    }
    _appendMovement(
      itemId: itemId,
      itemName: item.name,
      type: InventoryMovementType.saleReturnIn,
      qty: qty,
      unitCostMinor: unitCostMinor,
      currency: item.currency,
      branchId: branchId,
      warehouseId: warehouseId,
      docType: 'sale-return',
      docRef: docRef,
      at: at,
      actor: actor,
    );
  }

  /// تعطيل صنف (حذف منطقي — القاعدة 2): يبقى في الجدول بلا صرف.
  ItemState deactivateItem({
    required String itemId,
    required String by,
    required String reason,
  }) {
    final item = db.items[itemId];
    if (item == null) throw StateError('الصنف غير موجود ($itemId)');
    if (item.isDeleted) {
      throw DeletedEntityException('item', itemId, 'محذوف منطقياً سابقاً');
    }
    final updated = item.withDeletion(
      SoftDeleteState.deleted(
        deletedAt: DateTime.now().toUtc(),
        deletedBy: by,
        deletedReason: reason,
      ),
    );
    db.items[itemId] = updated;
    db.audit.append(
      actor: by,
      action: 'item-deactivated',
      docType: 'item',
      docRef: itemId,
      payload: {'reason': reason},
    );
    return updated;
  }

  ItemState _requireActiveItem(String itemId) {
    final item = db.items[itemId];
    if (item == null) throw StateError('الصنف غير موجود ($itemId)');
    if (item.isDeleted) {
      throw DeletedEntityException('item', itemId, item.deletion.deletedReason ?? '');
    }
    return item;
  }

  void _appendMovement({
    required String itemId,
    required String itemName,
    required InventoryMovementType type,
    required int qty,
    required int unitCostMinor,
    required String currency,
    required int branchId,
    required int warehouseId,
    required String docType,
    required String docRef,
    required DateTime at,
    required String actor,
  }) {
    final seq = db.nextSequence('inventory-movement');
    db.movements.add(InventoryMovement(
      id: 'mov-$seq',
      itemId: itemId,
      itemName: itemName,
      type: type,
      qty: qty,
      unitCostMinor: unitCostMinor,
      currency: currency,
      branchId: branchId,
      warehouseId: warehouseId,
      docType: docType,
      docRef: docRef,
      at: at,
    ));
    db.audit.append(
      actor: actor,
      action: 'inventory-${type.name}',
      docType: docType,
      docRef: docRef,
      payload: {'itemId': itemId, 'qty': qty, 'unitCostMinor': unitCostMinor},
      at: at,
    );
  }
}
