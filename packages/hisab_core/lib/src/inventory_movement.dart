/// حركة المخزون — كل تحويل كمية/تكلفة يوثق بحركة موقعة بالأبعاد (القاعدة 3).
/// أنواع الحركات تتوسع لكل بطاقة (نمط supplierReturnOut في T7 وsaleReturnIn في T8).
library;

import 'package:governance/governance.dart';

/// أنواع حركات المخزون الموثقة.
enum InventoryMovementType {
  /// استلام شراء (T5/T7) — داخل، يحدّث التكلفة بالمتوسط المرجح.
  purchaseIn,

  /// مرتجع مورد (T7) — خارج، بسعر الاستلام الأصلي ولا يعيد تسعير WAC (د5).
  supplierReturnOut,

  /// بيع (T6/T8) — خارج، بتكلفة لقطة اللحظة (د4).
  saleOut,

  /// مرتجع بيع (T8) — داخل، بتكلفة لقطة سطر الفاتورة ولا يعيد تسعير WAC.
  saleReturnIn,

  /// تسوية جرد داخلًا (T5).
  adjustmentIn,

  /// تسوية جرد خارجًا (T5).
  adjustmentOut,

  /// تحويل مستودعات — خروج من المستودع المصدر (واجهة 2026).
  transferOut,

  /// تحويل مستودعات — دخول إلى المستودع الهدف بنفس تكلفة الخروج.
  transferIn,
}

/// حركة مخزون واحدة — غير قابلة للتعديل بعد الإنشاء.
class InventoryMovement {
  final String id;
  final String itemId;
  final String itemName;
  final InventoryMovementType type;
  final int qty;
  final int unitCostMinor;
  final String currency;
  final int branchId;
  final int warehouseId;
  final String docType;
  final String docRef;
  final DateTime at;

  InventoryMovement({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.type,
    required int qty,
    required this.unitCostMinor,
    required this.currency,
    required this.branchId,
    required this.warehouseId,
    required this.docType,
    required this.docRef,
    required this.at,
  })  : qty = IntAudit.requirePositive(qty, name: 'qty') {
    if (itemId.trim().isEmpty) throw ArgumentError('معرّف الصنف إلزامي');
    if (itemName.trim().isEmpty) throw ArgumentError('اسم الصنف إلزامي');
    IntAudit.requireIntMoney(unitCostMinor, name: 'unitCostMinor');
    if (currency.trim().isEmpty) throw ArgumentError('عملة الحركة إلزامية');
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية على كل حركة مخزنية (القاعدة 3)');
    }
    if (docType.trim().isEmpty || docRef.trim().isEmpty) {
      throw ArgumentError('مرجع المستند إلزامي على كل حركة');
    }
  }

  bool get isInbound =>
      type == InventoryMovementType.purchaseIn ||
      type == InventoryMovementType.saleReturnIn ||
      type == InventoryMovementType.adjustmentIn ||
      type == InventoryMovementType.transferIn;

  bool get isOutbound => !isInbound;
}
