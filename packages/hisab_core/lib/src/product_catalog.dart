/// كتالوج المنتجات — سعر بيع ثابت مقابل تكلفة متغيرة مع إشعار الهامش السالب.
///
/// واجهة 2026 (بطاقة CI — تنفيذ مباشر بقرار المالك):
/// - كل منتج يحمل سعر بيع ثابتًا (fixedSalePriceMinor) وتكلفة متغيرة
///   (variableCostMinor) تتبع المتوسط المرجح للتكلفة عند كل استلام.
/// - عند أي إدخال يكون السعر أقل من التكلفة، تُرجع الخدمة إشعاراً صريحاً
///   «سالب الهامش» (البيع مسموح مع التحذير — قرار المالك: لا رفض).
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - الصلاحية: manageProducts (أمين المخزن والمدير) — الرفض في طبقة الخدمة.
/// - كل عملية ذرّية داخل [InMemoryDb.run] مع سطر تدقيق (القاعدة 8).
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';
import 'inventory_service.dart';

/// حالة منتج — غير قابلة للتعديل، تُستبدل بنسخة عند كل تحديث.
///
/// بطاقة T13: حقل [categoryId] للتصنيف بهامش القسم، و[soldByWeight]
/// للبيع بالوزن (الكمية بالغرام حصراً).
class ProductState {
  final String id;
  final String name;

  /// سعر البيع الثابت بالوحدة المصغرة (سعر الكيلو للمنتجات الموزونة).
  final int fixedSalePriceMinor;

  /// التكلفة المتغيرة (آخر متوسط مرجح) بالوحدة المصغرة.
  final int variableCostMinor;
  final String currency;
  final int branchId;
  final int warehouseId;

  /// التصنيف (القسم) المرتبط — null إن لم يُربط بعد (بطاقة T13).
  final String? categoryId;

  /// هل يُباع بالوزن؟ الكمية بالغرام حصراً عند التفعيل (بطاقة T13).
  final bool soldByWeight;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  ProductState({
    required this.id,
    required this.name,
    required int fixedSalePriceMinor,
    required int variableCostMinor,
    required this.currency,
    required this.branchId,
    required this.warehouseId,
    required this.createdAt,
    this.categoryId,
    this.soldByWeight = false,
    this.deletion = const SoftDeleteState(),
  })  : fixedSalePriceMinor =
            IntAudit.requireIntMoney(fixedSalePriceMinor, name: 'fixedSalePriceMinor'),
        variableCostMinor =
            IntAudit.requireIntMoney(variableCostMinor, name: 'variableCostMinor');
  // نمط PaymentState الموثق: بلا const — بوابة القاعدة 1 تُطبَّق في المُنشئ
  // نفسه فلا يُبنى منتج بمبلغ عشري إطلاقاً.

  bool get isDeleted => deletion.isDeleted;

  /// هامش الوحدة: سعر البيع الثابت − التكلفة المتغيرة (قد يكون سالباً).
  int get unitMarginMinor => fixedSalePriceMinor - variableCostMinor;

  /// هل الهامش سالب؟ (السعر أقل من التكلفة).
  bool get isNegativeMargin => fixedSalePriceMinor < variableCostMinor;

  ProductState withPricing({
    required int fixedSalePriceMinor,
    required int variableCostMinor,
  }) =>
      ProductState(
        id: id,
        name: name,
        fixedSalePriceMinor: fixedSalePriceMinor,
        variableCostMinor: variableCostMinor,
        currency: currency,
        branchId: branchId,
        warehouseId: warehouseId,
        createdAt: createdAt,
        categoryId: categoryId,
        soldByWeight: soldByWeight,
        deletion: deletion,
      );

  ProductState withDeletion(SoftDeleteState deletion) => ProductState(
        id: id,
        name: name,
        fixedSalePriceMinor: fixedSalePriceMinor,
        variableCostMinor: variableCostMinor,
        currency: currency,
        branchId: branchId,
        warehouseId: warehouseId,
        createdAt: createdAt,
        categoryId: categoryId,
        soldByWeight: soldByWeight,
        deletion: deletion,
      );
}

/// نتيجة إضافة/تحديث منتج — تحذيرات صريحة تعرضها الواجهة كإشعار.
class ProductResult {
  final ProductState product;

  /// إشعارات بالعربية (أبرزها: «سالب الهامش» عند سعر أقل من التكلفة).
  final List<String> warnings;

  const ProductResult({required this.product, this.warnings = const []});

  bool get hasNegativeMarginWarning =>
      warnings.any((w) => w.contains('سالب الهامش'));
}

/// خدمة كتالوج المنتجات — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class ProductCatalogService {
  final InMemoryDb db;
  final InventoryService inventory;

  ProductCatalogService(this.db, this.inventory);

  /// إشعار الهامش السالب القانوني الموحد.
  static String negativeMarginWarning({
    required int priceMinor,
    required int costMinor,
  }) =>
      'سالب الهامش: سعر البيع الثابت $priceMinor أقل من التكلفة المتغيرة '
      '$costMinor — الهامش ${priceMinor - costMinor} وحدة مصغرة على الوحدة';

  /// إضافة منتج: سعر بيع ثابت + تكلفة متغيرة أولية، مع تصنيف اختياري
  /// ووسم البيع بالوزن (بطاقة T13). يُقبل الإدخال بهامش سالب مع إشعار صريح
  /// (لا رفض — قرار المالك)، ويُسجل في التدقيق.
  ProductResult addProduct({
    required UserSession session,
    required String id,
    required String name,
    required int fixedSalePriceMinor,
    required int variableCostMinor,
    required String currency,
    int branchId = 1,
    int warehouseId = 1,
    String? categoryId,
    bool soldByWeight = false,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    IntAudit.requireIntMoney(fixedSalePriceMinor, name: 'fixedSalePriceMinor');
    IntAudit.requireIntMoney(variableCostMinor, name: 'variableCostMinor');
    if (id.trim().isEmpty || name.trim().isEmpty) {
      throw ArgumentError('معرّف المنتج واسمه إلزاميان');
    }
    if (currency.trim().isEmpty) {
      throw ArgumentError('عملة المنتج إلزامية');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    final categoryState = categoryId == null ? null : db.categories[categoryId];
    if (categoryId != null && (categoryState == null || categoryState.isDeleted)) {
      throw StateError('التصنيف غير موجود أو معطل ($categoryId) — أنشئه أولاً');
    }
    if (db.products.containsKey(id)) {
      throw StateError('المنتج موجود مسبقاً ($id) — استعمل تحديث السعر');
    }
    if (db.items.containsKey(id) && db.items[id]!.currency != currency) {
      throw StateError(
          'تعارض عملة مع صنف المخزون بنفس المعرّف ($id) — العملة التعاقدية لا تتغير');
    }
    final product = ProductState(
      id: id,
      name: name,
      fixedSalePriceMinor: fixedSalePriceMinor,
      variableCostMinor: variableCostMinor,
      currency: currency,
      branchId: branchId,
      warehouseId: warehouseId,
      categoryId: categoryId,
      soldByWeight: soldByWeight,
      createdAt: at,
    );
    db.products[id] = product;
    db.audit.append(
      actor: session.userId,
      action: 'product-added',
      docType: 'product',
      docRef: id,
      payload: {
        'name': name,
        'currency': currency,
        'fixedSalePriceMinor': fixedSalePriceMinor,
        'variableCostMinor': variableCostMinor,
        'negativeMargin': product.isNegativeMargin,
        'categoryId': categoryId,
        'soldByWeight': soldByWeight,
        'branchId': branchId,
        'warehouseId': warehouseId,
      },
      at: at,
    );
    return ProductResult(
      product: product,
      warnings: _warningsFor(product),
    );
  }

  /// استلام مخزون لمنتج قائم: يمر عبر [InventoryService.receive] (متوسط
  /// مرجح فوري — د3) ثم يزامن التكلفة المتغيرة، ويُنبه عند انقلاب الهامش.
  ProductResult receiveStockForProduct({
    required UserSession session,
    required String productId,
    required int qty,
    required int unitCostMinor,
    required int branchId,
    required int warehouseId,
    required DateTime at,
    required String docRef,
  }) {
    Rbac.check(session, Permission.manageProducts);
    final product = _requireActiveProduct(productId);
    inventory.receive(
      itemId: productId,
      qty: qty,
      unitCostMinor: unitCostMinor,
      currency: product.currency,
      branchId: branchId,
      warehouseId: warehouseId,
      actor: session.userId,
      at: at,
      docType: 'product-receive',
      docRef: docRef,
    );
    final item = db.items[productId]!;
    final updated = product.withPricing(
      fixedSalePriceMinor: product.fixedSalePriceMinor,
      variableCostMinor: item.costMinor,
    );
    db.products[productId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'product-stock-received',
      docType: 'product',
      docRef: productId,
      payload: {
        'qty': qty,
        'unitCostMinor': unitCostMinor,
        'variableCostMinor': updated.variableCostMinor,
        'fixedSalePriceMinor': updated.fixedSalePriceMinor,
        'negativeMargin': updated.isNegativeMargin,
      },
      at: at,
    );
    return ProductResult(product: updated, warnings: _warningsFor(updated));
  }

  /// تحديث سعر البيع الثابت — يُقبل مع إشعار الهامش السالب عند الاقتضاء.
  ProductResult updateSalePrice({
    required UserSession session,
    required String productId,
    required int newFixedSalePriceMinor,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    IntAudit.requireIntMoney(newFixedSalePriceMinor, name: 'newFixedSalePriceMinor');
    final product = _requireActiveProduct(productId);
    final updated = product.withPricing(
      fixedSalePriceMinor: newFixedSalePriceMinor,
      variableCostMinor: product.variableCostMinor,
    );
    db.products[productId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'product-price-updated',
      docType: 'product',
      docRef: productId,
      payload: {
        'oldPriceMinor': product.fixedSalePriceMinor,
        'newPriceMinor': newFixedSalePriceMinor,
        'variableCostMinor': product.variableCostMinor,
        'negativeMargin': updated.isNegativeMargin,
      },
      at: at,
    );
    return ProductResult(product: updated, warnings: _warningsFor(updated));
  }

  /// تعطيل منتج (حذف منطقي — القاعدة 2) — أمين المخزن والمدير.
  ProductState deactivateProduct({
    required UserSession session,
    required String productId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    final product = _requireActiveProduct(productId);
    final updated = product.withDeletion(SoftDeleteState.deleted(
      deletedAt: at,
      deletedBy: session.userId,
      deletedReason: reason,
    ));
    db.products[productId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'product-deactivated',
      docType: 'product',
      docRef: productId,
      payload: {'reason': reason},
      at: at,
    );
    return updated;
  }

  /// منتج نشط بالمعرّف.
  ProductState productOf(String productId) => _requireActiveProduct(productId);

  /// المنتجات النشطة (للواجهات).
  List<ProductState> activeProducts() {
    final list =
        db.products.values.where((p) => !p.isDeleted).toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  ProductState _requireActiveProduct(String productId) {
    final product = db.products[productId];
    if (product == null) {
      throw StateError('المنتج غير موجود ($productId) — أضفه أولاً');
    }
    if (product.isDeleted) {
      throw DeletedEntityException(
          'product', productId, product.deletion.deletedReason ?? '');
    }
    return product;
  }

  List<String> _warningsFor(ProductState product) {
    if (product.isNegativeMargin) {
      return [
        negativeMarginWarning(
          priceMinor: product.fixedSalePriceMinor,
          costMinor: product.variableCostMinor,
        ),
      ];
    }
    return const [];
  }
}
