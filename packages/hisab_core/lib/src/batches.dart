/// الدفعات والتواريخ FEFO وتسويات الجرد — بطاقة T10 (تنفيذ مباشر بقرار المالك).
///
/// - كل دفعة تحمل تاريخ صلاحية؛ الصرف يتبع «الأقرب انتهاءً أولاً» (FEFO)،
///   والمنتهي الصلاحية لا يُصرف بيعاً ولا يُحوّل إلا كحالة استثنائية موثقة.
/// - تسوية الجرد تقارن الإحصاء الفعلي بالرصيد المشتق من الحركات لكل مستودع،
///   وتسجل حركة adjustmentIn/adjustmentOut وقيداً متوازناً (فارق جرد).
/// - الإتلاف writeOffExpired يخرج الدفعات المنتهية بقيمتها الدفترية إلى حساب
///   العهدة الناقصة، ويحدّث حالة الصنف والدفعة معاً ذرّياً.
/// - المال int بالوحدة الصغرى حصراً (القاعدة 1)، وكل دالة داخل [InMemoryDb.run].
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';
import 'inventory_movement.dart';
import 'inventory_service.dart';

/// دفعة مخزنية بتاريخ صلاحية — غير قابلة للتعديل، تُستبدل بنسخة عند كل تحديث.
class BatchState {
  final String id;
  final String itemId;
  final int qty;
  final int unitCostMinor;
  final String currency;
  final int branchId;
  final int warehouseId;

  /// تاريخ انتهاء الصلاحية — null تعني «بلا صلاحية موثقة» وتُصرف أخيراً.
  final DateTime? expiryDate;

  /// لحظة دخول الدفعة للسجل.
  final DateTime receivedAt;

  /// مصدر الدفعة: receive | adjust | transfer | sale-return.
  final String sourceType;

  /// مرجع المستند المولّد للدفعة.
  final String docRef;

  BatchState({
    required this.id,
    required this.itemId,
    required int qty,
    required this.unitCostMinor,
    required this.currency,
    required this.branchId,
    required this.warehouseId,
    required this.expiryDate,
    required this.receivedAt,
    required this.sourceType,
    required this.docRef,
  }) : qty = qty < 0
            ? throw ArgumentError('كمية الدفعة لا تكون سالبة')
            : qty {
    if (itemId.trim().isEmpty) throw ArgumentError('معرّف الصنف إلزامي على الدفعة');
    IntAudit.requireIntMoney(unitCostMinor, name: 'unitCostMinor');
    if (currency.trim().isEmpty) throw ArgumentError('عملة الدفعة إلزامية');
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية على الدفعة (القاعدة 3)');
    }
    if (docRef.trim().isEmpty) throw ArgumentError('مرجع مستند الدفعة إلزامي');
  }

  bool get isDepleted => qty == 0;

  bool isExpiredAt(DateTime at) =>
      expiryDate != null && expiryDate!.isBefore(at);

  BatchState withQty(int newQty) => BatchState(
        id: id,
        itemId: itemId,
        qty: newQty,
        unitCostMinor: unitCostMinor,
        currency: currency,
        branchId: branchId,
        warehouseId: warehouseId,
        expiryDate: expiryDate,
        receivedAt: receivedAt,
        sourceType: sourceType,
        docRef: docRef,
      );
}

/// حصة صرف FEFO من دفعة واحدة.
class FefoAllocation {
  final String batchId;
  final int qty;
  final DateTime? expiryDate;

  const FefoAllocation({
    required this.batchId,
    required this.qty,
    required this.expiryDate,
  });
}

/// خدمة الدفعات FEFO — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class BatchService {
  final InMemoryDb db;
  final InventoryService inventory;

  BatchService(this.db, this.inventory);

  /// استلام دفعة بتاريخ صلاحية — أمين المخزن أو المدير (manageProducts).
  ///
  /// يمر عبر [InventoryService.receive] لتحديث الكمية والتكلفة بالمتوسط
  /// المرجح فوراً (د3)، ثم يسجل الدفعة في جدول الدفعات.
  BatchState receiveBatch({
    required UserSession session,
    required String itemId,
    required int qty,
    required int unitCostMinor,
    required String currency,
    required int branchId,
    required int warehouseId,
    required DateTime? expiryDate,
    required DateTime at,
    String docRef = 'batch-receive',
  }) {
    Rbac.check(session, Permission.manageProducts);
    if (expiryDate != null && expiryDate.isBefore(at)) {
      throw ArgumentError(
          'لا يُستلام دفعة منتهية الصلاحية ($expiryDate) — التاريخ قبل لحظة الاستلام');
    }
    inventory.receive(
      itemId: itemId,
      qty: qty,
      unitCostMinor: unitCostMinor,
      currency: currency,
      branchId: branchId,
      warehouseId: warehouseId,
      actor: session.userId,
      at: at,
      docType: 'batch-receive',
      docRef: docRef,
    );
    final id = 'BATCH-${db.nextSequence('batch')}';
    final batch = BatchState(
      id: id,
      itemId: itemId,
      qty: qty,
      unitCostMinor: unitCostMinor,
      currency: currency,
      branchId: branchId,
      warehouseId: warehouseId,
      expiryDate: expiryDate,
      receivedAt: at,
      sourceType: 'receive',
      docRef: docRef,
    );
    db.batches[id] = batch;
    db.audit.append(
      actor: session.userId,
      action: 'batch-received',
      docType: 'batch',
      docRef: id,
      payload: {
        'itemId': itemId,
        'qty': qty,
        'unitCostMinor': unitCostMinor,
        'expiryDate': expiryDate?.toIso8601String(),
        'warehouseId': warehouseId,
      },
      at: at,
    );
    return batch;
  }

  /// دفعات الصنف القابلة للصرف في مستودع — مرتبة FEFO: الأقرب انتهاءً
  /// أولاً، و«بلا صلاحية» أخيراً. المنتهي مستبعد حصراً هنا.
  List<BatchState> availableFefo({
    required String itemId,
    required int warehouseId,
    required DateTime at,
  }) {
    final pool = db.batches.values
        .where((b) =>
            b.itemId == itemId &&
            b.warehouseId == warehouseId &&
            !b.isDepleted &&
            !b.isExpiredAt(at))
        .toList()
      ..sort(_fefoCompare(at));
    return List.unmodifiable(pool);
  }

  /// إجمالي المتاح القابل للصرف (غير المنتهي) في مستودع.
  int totalAvailable({
    required String itemId,
    required int warehouseId,
    required DateTime at,
  }) =>
      availableFefo(itemId: itemId, warehouseId: warehouseId, at: at)
          .fold(0, (acc, b) => acc + b.qty);

  /// هل للصنف أي دفعة موجبة الكمية في هذا المستودع (منتهية أو لا)؟
  bool hasPositiveBatches({
    required String itemId,
    required int warehouseId,
  }) =>
      db.batches.values
          .any((b) => b.itemId == itemId && b.warehouseId == warehouseId && b.qty > 0);

  /// هل الصنف متتبّع بالدفعات في أي مستودع؟
  bool isTracked(String itemId) =>
      db.batches.values.any((b) => b.itemId == itemId);

  /// بناء حصص الصرف FEFO — يرمي [InsufficientStockException] عند النقص.
  List<FefoAllocation> allocateFefo({
    required String itemId,
    required int warehouseId,
    required int qty,
    required DateTime at,
    required bool allowExpired,
    required bool expiredFirst,
  }) {
    final pool = db.batches.values
        .where((b) =>
            b.itemId == itemId &&
            b.warehouseId == warehouseId &&
            !b.isDepleted &&
            (allowExpired || !b.isExpiredAt(at)))
        .toList()
      ..sort(_fefoCompare(at, expiredFirst: expiredFirst, allowExpired: allowExpired));
    final total = pool.fold(0, (acc, b) => acc + b.qty);
    if (total < qty) {
      throw InsufficientStockException(itemId, qty, total);
    }
    final allocations = <FefoAllocation>[];
    var remaining = qty;
    for (final b in pool) {
      if (remaining <= 0) break;
      final take = remaining < b.qty ? remaining : b.qty;
      allocations.add(FefoAllocation(
        batchId: b.id,
        qty: take,
        expiryDate: b.expiryDate,
      ));
      remaining -= take;
    }
    return allocations;
  }

  /// صرف FEFO من الدفعات — يستدعيه الصرف والبيع والتحويل عند وجود تتبّع.
  ///
  /// عند غياب أي دفعة موجبة للمستودع: لا عمل (الصنف غير متتبّع هنا).
  /// عند وجود دفعات موجبة لكن المتاح المسموح أقل من المطلوب: رفض صارم.
  List<FefoAllocation> consumeFefo({
    required String itemId,
    required int warehouseId,
    required int qty,
    required DateTime at,
    required String actor,
    required String docType,
    required String docRef,
    bool allowExpired = false,
    bool expiredFirst = true,
  }) {
    if (!hasPositiveBatches(itemId: itemId, warehouseId: warehouseId)) {
      return const [];
    }
    final allocations = allocateFefo(
      itemId: itemId,
      warehouseId: warehouseId,
      qty: qty,
      at: at,
      allowExpired: allowExpired,
      expiredFirst: expiredFirst,
    );
    for (final a in allocations) {
      final b = db.batches[a.batchId]!;
      db.batches[a.batchId] = b.withQty(b.qty - a.qty);
    }
    db.audit.append(
      actor: actor,
      action: 'batches-consumed',
      docType: docType,
      docRef: docRef,
      payload: {
        'itemId': itemId,
        'warehouseId': warehouseId,
        'qty': qty,
        'allocations': allocations
            .map((a) => {
                  'batchId': a.batchId,
                  'qty': a.qty,
                  'expiry': a.expiryDate?.toIso8601String(),
                })
            .toList(),
      },
      at: at,
    );
    return allocations;
  }

  /// تسوية جرد — الإحصاء الفعلي مقابل الرصيد المشتق من الحركات للمستودع.
  ///
  /// الزيادة: adjustmentIn + قيد (مدين المخزون / دائن فارق جرد) + دفعة بلا
  /// صلاحية إن كان الصنف متتبّعاً. النقص: adjustmentOut + قيد (مدين العهدة
  /// الناقصة / دائن المخزون) + صرف النقص من الدفعات بالمنتهي أولاً.
  ({int delta, String? adjustmentId}) adjustStock({
    required UserSession session,
    required String itemId,
    required int warehouseId,
    required int branchId,
    required int countedQty,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    if (countedQty < 0) {
      throw ArgumentError('الإحصاء الفعلي لا يكون سالباً');
    }
    final item = db.items[itemId];
    if (item == null) {
      throw StateError('الصنف غير موجود ($itemId)');
    }
    if (item.isDeleted) {
      throw DeletedEntityException('item', itemId, item.deletion.deletedReason ?? '');
    }
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب التسوية إلزامي');
    }
    final derived = _derivedStockInWarehouse(itemId: itemId, warehouseId: warehouseId);
    final delta = countedQty - derived;
    if (delta == 0) {
      db.audit.append(
        actor: session.userId,
        action: 'stock-count-matched',
        docType: 'stock-count',
        docRef: itemId,
        payload: {'warehouseId': warehouseId, 'countedQty': countedQty},
        at: at,
      );
      return (delta: 0, adjustmentId: null);
    }

    if (delta < 0 && isTracked(itemId)) {
      final batchTotal = db.batches.values
          .where((b) => b.itemId == itemId && b.warehouseId == warehouseId)
          .fold(0, (acc, b) => acc + b.qty);
      if (batchTotal < -delta) {
        throw StateError(
            'دفاتر الدفعات غير متسقة مع سجل الحركات: متاح الدفعات $batchTotal والنقص ${-delta}');
      }
    }

    final adjId = 'ADJ-${db.nextSequence('stock-adjustment')}';
    final valueMinor = delta.abs() * item.costMinor;

    db.movements.add(InventoryMovement(
      id: 'mov-$adjId',
      itemId: itemId,
      itemName: item.name,
      type: delta > 0
          ? InventoryMovementType.adjustmentIn
          : InventoryMovementType.adjustmentOut,
      qty: delta.abs(),
      unitCostMinor: item.costMinor,
      currency: item.currency,
      branchId: branchId,
      warehouseId: warehouseId,
      docType: 'stock-adjustment',
      docRef: adjId,
      at: at,
    ));

    db.items[itemId] =
        item.withStock(qty: item.qty + delta, costMinor: item.costMinor);

    if (delta < 0) {
      BatchService(db, inventory).consumeFefo(
        itemId: itemId,
        warehouseId: warehouseId,
        qty: -delta,
        at: at,
        actor: session.userId,
        docType: 'stock-adjustment',
        docRef: adjId,
        allowExpired: true,
        expiredFirst: true,
      );
    } else if (isTracked(itemId)) {
      final batchId = 'BATCH-${db.nextSequence('batch')}';
      db.batches[batchId] = BatchState(
        id: batchId,
        itemId: itemId,
        qty: delta,
        unitCostMinor: item.costMinor,
        currency: item.currency,
        branchId: branchId,
        warehouseId: warehouseId,
        expiryDate: null,
        receivedAt: at,
        sourceType: 'adjust',
        docRef: adjId,
      );
    }

    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'stock-adjustment',
      docId: adjId,
      lines: delta > 0
          ? [
              JournalLine(
                account: 'inventory',
                debitMinor: valueMinor,
                branchId: branchId,
                warehouseId: warehouseId,
                memo: 'زيادة جرد للصنف $itemId ($reason)',
              ),
              JournalLine(
                account: 'inventory-adjustment',
                creditMinor: valueMinor,
                branchId: branchId,
                warehouseId: warehouseId,
                memo: 'مقابل فارق جرد دائن',
              ),
            ]
          : [
              JournalLine(
                account: 'inventory-shrinkage',
                debitMinor: valueMinor,
                branchId: branchId,
                warehouseId: warehouseId,
                memo: 'عهدة ناقصة للصنف $itemId ($reason)',
              ),
              JournalLine(
                account: 'inventory',
                creditMinor: valueMinor,
                branchId: branchId,
                warehouseId: warehouseId,
                memo: 'نقص جرد من المخزون',
              ),
            ],
    ));

    db.audit.append(
      actor: session.userId,
      action: 'stock-adjustment',
      docType: 'stock-adjustment',
      docRef: adjId,
      payload: {
        'itemId': itemId,
        'warehouseId': warehouseId,
        'delta': delta,
        'valueMinor': valueMinor,
        'reason': reason,
      },
      at: at,
    );
    return (delta: delta, adjustmentId: adjId);
  }

  /// إتلاف الدفعات المنتهية الصلاحية كاملة — أمين المخزن أو المدير.
  ///
  /// يخرجها بحركات adjustmentOut وقيد متوازن: مدين العهدة الناقصة بقيمتها
  /// الدفترية (تكلفة كل دفعة)، ودائن المخزون.
  ({int writtenOffQty, int valueMinor}) writeOffExpired({
    required UserSession session,
    required String itemId,
    required int warehouseId,
    required int branchId,
    required DateTime at,
    String reason = 'انتهاء صلاحية',
  }) {
    Rbac.check(session, Permission.manageProducts);
    final item = db.items[itemId];
    if (item == null) {
      throw StateError('الصنف غير موجود ($itemId)');
    }
    if (item.isDeleted) {
      throw DeletedEntityException('item', itemId, item.deletion.deletedReason ?? '');
    }
    final expired = db.batches.values
        .where((b) =>
            b.itemId == itemId &&
            b.warehouseId == warehouseId &&
            !b.isDepleted &&
            b.isExpiredAt(at))
        .toList()
      ..sort((a, b) => a.expiryDate!.compareTo(b.expiryDate!));
    if (expired.isEmpty) {
      return (writtenOffQty: 0, valueMinor: 0);
    }
    final totalQty = expired.fold(0, (acc, b) => acc + b.qty);
    if (item.qty < totalQty) {
      throw StateError(
          'حالة الصنف الإجمالية (${item.qty}) أقل من كمية المنتهي المُتلف ($totalQty)');
    }
    final valueMinor = expired.fold(0, (acc, b) => acc + b.qty * b.unitCostMinor);

    final woId = 'WO-${db.nextSequence('write-off')}';
    db.movements.add(InventoryMovement(
      id: 'mov-$woId',
      itemId: itemId,
      itemName: item.name,
      type: InventoryMovementType.adjustmentOut,
      qty: totalQty,
      unitCostMinor: IntAudit.roundHalfUpDiv(valueMinor, totalQty),
      currency: item.currency,
      branchId: branchId,
      warehouseId: warehouseId,
      docType: 'batch-write-off',
      docRef: woId,
      at: at,
    ));

    for (final b in expired) {
      db.batches[b.id] = b.withQty(0);
    }
    db.items[itemId] =
        item.withStock(qty: item.qty - totalQty, costMinor: item.costMinor);

    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'batch-write-off',
      docId: woId,
      lines: [
        JournalLine(
          account: 'inventory-shrinkage',
          debitMinor: valueMinor,
          branchId: branchId,
          warehouseId: warehouseId,
          memo: 'إتلاف منتهي الصلاحية للصنف $itemId ($reason)',
        ),
        JournalLine(
          account: 'inventory',
          creditMinor: valueMinor,
          branchId: branchId,
          warehouseId: warehouseId,
          memo: 'مقابل دفعات منتهية خرجت من المخزون',
        ),
      ],
    ));

    db.audit.append(
      actor: session.userId,
      action: 'expired-written-off',
      docType: 'batch-write-off',
      docRef: woId,
      payload: {
        'itemId': itemId,
        'warehouseId': warehouseId,
        'writtenOffQty': totalQty,
        'valueMinor': valueMinor,
        'batches': expired.map((b) => b.id).toList(),
      },
      at: at,
    );
    return (writtenOffQty: totalQty, valueMinor: valueMinor);
  }

  /// الرصيد المشتق لصنف في مستودع من سجل الحركات (نفس منطق التحويلات).
  int _derivedStockInWarehouse({
    required String itemId,
    required int warehouseId,
  }) {
    var qty = 0;
    for (final m in db.movements) {
      if (m.itemId != itemId || m.warehouseId != warehouseId) continue;
      qty += m.isInbound ? m.qty : -m.qty;
    }
    return qty;
  }

  /// مقارنة FEFO: الأقرب انتهاءً أولاً، و«بلا صلاحية» في آخر الطابور.
  int Function(BatchState, BatchState) _fefoCompare(DateTime at,
      {bool allowExpired = false, bool expiredFirst = true}) {
    final farFuture = DateTime(9999, 12, 31);
    int key(BatchState b) {
      final expired = b.isExpiredAt(at);
      if (allowExpired && expiredFirst) {
        // المنتهي أولاً — إتلاف ونقص الجرد يخرجان الأعوال أولاً.
        return 0;
      }
      if (allowExpired && !expiredFirst) {
        // المنتهي أخيراً — التحويل يفضّل الصالح ثم الاستثناء الموثق.
        return expired ? 1 : 0;
      }
      return expired ? 1 : 0;
    }

    return (a, b) {
      final ka = key(a);
      final kb = key(b);
      if (ka != kb) return ka.compareTo(kb);
      final ea = a.expiryDate ?? farFuture;
      final eb = b.expiryDate ?? farFuture;
      final c = ea.compareTo(eb);
      if (c != 0) return c;
      return a.id.compareTo(b.id);
    };
  }
}
