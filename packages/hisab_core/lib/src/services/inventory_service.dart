import 'package:governance/governance.dart';

import '../db/app_transaction.dart';
import '../models/product.dart';
import 'service_exceptions.dart';

/// صف عرض مخزون — الأسعار والتكاليف تُظهر **فقط** لمن يملك
/// [Permission.viewCosts] (مدير/محاسب). أمين المخزن يرى الكميات حصراً.
class InventoryRow {
  const InventoryRow({
    required this.productId,
    required this.name,
    required this.qty,
    required this.deleted,
    this.priceMinor,
    this.costMinor,
  });

  final int productId;
  final String name;
  final int qty;
  final bool deleted;

  /// سعر البيع — null لمن لا يملك صلاحية رؤية الأسعار.
  final int? priceMinor;

  /// التكلفة — null لمن لا يملك [Permission.viewCosts].
  final int? costMinor;
}

/// **خدمة المخزون** — الجرد، الحذف المنطقي، وعرض بدون أسعار لأمين المخزن.
class InventoryService {
  const InventoryService();

  /// تسوية جرد: تعديل الكمية بفارق (موجب/سالب). الناتج لا يقل عن صفر.
  Future<Product> adjustStock(
    UserSession session, {
    required int productId,
    required int deltaQty,
    required String reason,
    required AppTransactionProvider db,
  }) {
    return db.transaction<Product>((txn) async {
      RbacGuard.require(
        session,
        Permission.adjustInventory,
        operation: 'InventoryService.adjustStock',
      );
      final product = await txn.getProduct(productId);
      if (product == null) {
        throw ProductNotFoundException(productId);
      }
      SoftDeleteGuard.requireActive<Product>(
        product,
        operation: 'adjustStock',
      );
      IntAudit.requireNonNegative(deltaQty.abs(), field: 'deltaQty.abs');
      final newQty = deltaQty >= 0
          ? IntAudit.add(product.stockQty, deltaQty, op: 'stockAdjust+')
          : IntAudit.subtract(product.stockQty, -deltaQty, op: 'stockAdjust-');
      if (newQty < 0) {
        throw InsufficientStockException(
          productId,
          -deltaQty,
          product.stockQty,
        );
      }
      final updated = product.withStock(newQty);
      await txn.saveProduct(updated);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'adjustStock',
        entityType: 'product',
        entityId: productId,
        beforeState: 'stock=${product.stockQty}',
        afterState: 'stock=$newQty',
        reason: reason,
      );
      return updated;
    });
  }

  /// عرض المخزون — **بدون أسعار** لأمين المخزن (ميثاق: لا أسعار).
  Future<List<InventoryRow>> inventoryList(
    UserSession session, {
    required AppTransactionProvider db,
  }) {
    return db.transaction<List<InventoryRow>>((txn) async {
      RbacGuard.require(
        session,
        Permission.viewInventory,
        operation: 'InventoryService.inventoryList',
      );
      final canSeePrices = RbacGuard.sessionCan(session, Permission.viewCosts);
      final rows = <InventoryRow>[];
      for (final p in await txn.listProducts()) {
        rows.add(InventoryRow(
          productId: p.id,
          name: p.name,
          qty: p.stockQty,
          deleted: p.deleted,
          priceMinor: canSeePrices ? p.priceMinor : null,
          costMinor: canSeePrices ? p.costMinor : null,
        ));
      }
      return rows;
    });
  }

  /// حذف صنف — **منطقي حصراً** ([SoftDeletable.markDeleted])، المدير فقط
  /// في المصفوفة، والسبب يُسجّل في audit_log.
  Future<Product> deleteProduct(
    UserSession session, {
    required int productId,
    required String reason,
    required AppTransactionProvider db,
  }) {
    return db.transaction<Product>((txn) async {
      RbacGuard.require(
        session,
        Permission.deleteProduct,
        operation: 'InventoryService.deleteProduct',
      );
      final product = await txn.getProduct(productId);
      if (product == null) {
        throw ProductNotFoundException(productId);
      }
      SoftDeleteGuard.requireActive<Product>(
        product,
        operation: 'deleteProduct',
      );
      final deleted = product.markDeleted(reason);
      await txn.saveProduct(deleted);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'deleteProduct',
        entityType: 'product',
        entityId: productId,
        beforeState: 'deleted=false',
        afterState: 'deleted=true',
        reason: reason,
      );
      return deleted;
    });
  }
}
