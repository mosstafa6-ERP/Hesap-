/// المنتجات المتقدمة — بطاقة T13 (التصنيفات وهامش القسم والباركود والوزن).
///
/// البند الإلزامي 5: تصنيفات بهامش على مستوى القسم، باركودات متعددة للصنف
/// الواحد، توليد باركود داخلي فريد، والبيع بالوزن (الكمية بالوحدة الصغرى للوزن
/// — غرام — حصراً، والسعر لكل غرام مشتق من سعر الكيلو بتقريب نصف وحدة لأعلى).
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - الصلاحية: manageProducts للتصنيفات والمنتجات، transferStock للباركود —
///   الرفض في طبقة الخدمة (البند 9).
/// - كل عملية ذرّية داخل [InMemoryDb.run] مع سطر تدقيق (القاعدة 8).
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';
import 'product_catalog.dart';

/// تصنيف منتجات (قسم) بهامش إلزامي على مستوى القسم بنقاط الأساس.
class ProductCategory {
  final String id;
  final String name;

  /// هامش القسم بالميكرو (250000 = 25%) فوق التكلفة المتغيرة.
  final int marginBpsMicro;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  ProductCategory({
    required this.id,
    required this.name,
    required int marginBps,
    required this.createdAt,
    this.deletion = const SoftDeleteState(),
  }) : marginBpsMicro = IntAudit.rateFromBasisPoints(marginBps) {
    if (id.trim().isEmpty) throw ArgumentError('معرّف التصنيف إلزامي');
    if (name.trim().isEmpty) throw ArgumentError('اسم التصنيف إلزامي');
  }

  bool get isDeleted => deletion.isDeleted;

  /// هامش القسم بنقاط الأساس كما أُدخل (2500 = 25%).
  int get marginBps => marginBpsMicro ~/ 100;

  /// السعر المقترح من التكلفة بهامش القسم — int حصراً بتقريب نصف وحدة لأعلى.
  int suggestedPriceMinor(int costMinor) {
    IntAudit.requireIntMoney(costMinor, name: 'costMinor');
    return IntAudit.roundHalfUpDiv(
        costMinor * (1000000 + marginBpsMicro), 1000000);
  }

  ProductCategory withDeletion(SoftDeleteState newState) => ProductCategory(
        id: id,
        name: name,
        marginBps: marginBps,
        createdAt: createdAt,
        deletion: newState,
      );
}

/// خدمة المنتجات المتقدمة — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class ProductAdvancedService {
  final InMemoryDb db;
  final ProductCatalogService catalog;

  ProductAdvancedService(this.db, this.catalog);

  // ── التصنيفات وهامش القسم ──

  /// إنشاء تصنيف بهامش قسم — أمين المخزن والمدير.
  ProductCategory createCategory({
    required UserSession session,
    required String id,
    required String name,
    required int marginBps,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    if (marginBps < 0 || marginBps > 10000) {
      throw ArgumentError('هامش القسم بنقاط الأساس بين 0 و 10000');
    }
    if (db.categories.containsKey(id)) {
      throw StateError('التصنيف موجود مسبقاً ($id)');
    }
    final category = ProductCategory(
      id: id,
      name: name,
      marginBps: marginBps,
      createdAt: at,
    );
    db.categories[id] = category;
    db.audit.append(
      actor: session.userId,
      action: 'product-category-created',
      docType: 'product-category',
      docRef: id,
      payload: {'name': name, 'marginBps': marginBps},
      at: at,
    );
    return category;
  }

  /// تعطيل تصنيف (حذف منطقي — القاعدة 2).
  ProductCategory deactivateCategory({
    required UserSession session,
    required String categoryId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    final category = _requireActiveCategory(categoryId);
    final updated = category.withDeletion(SoftDeleteState.deleted(
      deletedAt: at,
      deletedBy: session.userId,
      deletedReason: reason,
    ));
    db.categories[categoryId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'product-category-deactivated',
      docType: 'product-category',
      docRef: categoryId,
      payload: {'reason': reason},
      at: at,
    );
    return updated;
  }

  /// التصنيفات النشطة (للواجهات).
  List<ProductCategory> activeCategories() {
    final list = db.categories.values.where((c) => !c.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// ربط منتج بتصنيف — يفرض وجود التصنيف النشط ويحمل حقول المنتج كما هي.
  ProductResult assignCategory({
    required UserSession session,
    required String productId,
    required String categoryId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    final category = _requireActiveCategory(categoryId);
    final product = catalog.productOf(productId);
    final updated = ProductState(
      id: product.id,
      name: product.name,
      fixedSalePriceMinor: product.fixedSalePriceMinor,
      variableCostMinor: product.variableCostMinor,
      currency: product.currency,
      branchId: product.branchId,
      warehouseId: product.warehouseId,
      createdAt: product.createdAt,
      categoryId: category.id,
      soldByWeight: product.soldByWeight,
      deletion: product.deletion,
    );
    db.products[productId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'product-category-assigned',
      docType: 'product',
      docRef: productId,
      payload: {
        'categoryId': categoryId,
        'categoryMarginBps': category.marginBps,
        'suggestedPriceMinor': category.suggestedPriceMinor(updated.variableCostMinor),
      },
      at: at,
    );
    return ProductResult(product: updated, warnings: const []);
  }

  /// السعر المقترح لمنتج بهامش تصنيفه — عرض فقط، القرار للمالك.
  int suggestedPriceFor(String productId) {
    final product = catalog.productOf(productId);
    final category = product.categoryId == null
        ? null
        : db.categories[product.categoryId];
    if (category == null) {
      throw StateError('المنتج «$productId» بلا تصنيف بهامش');
    }
    return category.suggestedPriceMinor(product.variableCostMinor);
  }

  // ── الباركودات المتعددة والباركود الداخلي ──

  /// تسجيل باركود إضافي للصنف الواحد — الباركود فريد عالمياً، والصنف الواحد
  /// يقبل عدداً غير محدود من الباركودات (النمط: barcode → itemId).
  String registerItemBarcode({
    required UserSession session,
    required String barcode,
    required String itemId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.transferStock);
    final b = barcode.trim();
    if (b.isEmpty) throw ArgumentError('الباركود إلزامي');
    _requireItemOrProduct(itemId);
    if (db.itemBarcodes.containsKey(b)) {
      throw StateError('الباركود مسجّل مسبقاً على الصنف '
          '«${db.itemBarcodes[b]}» — لا يمكن تسجيله مرتين ($b)');
    }
    db.itemBarcodes[b] = itemId;
    db.audit.append(
      actor: session.userId,
      action: 'item-barcode-registered',
      docType: 'item-barcode',
      docRef: b,
      payload: {'itemId': itemId},
      at: at,
    );
    return b;
  }

  /// توليد باركود داخلي فريد للصنف بالترقيم التلقائي HSP-XXXXXX —
  /// العداد الذري داخل المعاملة: فشل التسجيل يستعيد الرقم («لا استهلاك
  /// دون حاجة» — قاعدة بروتوكول العمل 6).
  String generateInternalBarcode({
    required UserSession session,
    required String itemId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.transferStock);
    _requireItemOrProduct(itemId);
    String barcode;
    var seq = db.peekSequence('internal-barcode');
    do {
      barcode = 'HSP-${(seq + 1).toString().padLeft(6, '0')}';
      if (!db.itemBarcodes.containsKey(barcode)) break;
      seq++;
    } while (true);
    db.itemBarcodes[barcode] = itemId;
    db.nextSequence('internal-barcode');
    db.audit.append(
      actor: session.userId,
      action: 'internal-barcode-generated',
      docType: 'item-barcode',
      docRef: barcode,
      payload: {'itemId': itemId},
      at: at,
    );
    return barcode;
  }

  /// الصنف/المنتج لباركود — null إن لم يوجد (القراءة لا ترفض).
  String? itemForBarcode(String barcode) => db.itemBarcodes[barcode.trim()];

  /// كل باركودات صنف واحد (الواجهات).
  List<String> barcodesOfItem(String itemId) {
    final list = db.itemBarcodes.entries
        .where((e) => e.value == itemId)
        .map((e) => e.key)
        .toList()
      ..sort();
    return List.unmodifiable(list);
  }

  // ── البيع بالوزن ──

  /// تحويل سعر الكيلو (بالوحدة المصغرة) إلى سعر الغرام — تقريب نصف وحدة
  /// لأعلى (د2). الكمية في البيع بالوزن بالغرام int حصراً.
  static int unitPricePerGramFromPerKg(int perKgMinor) {
    IntAudit.requireIntMoney(perKgMinor, name: 'perKgMinor');
    return IntAudit.roundHalfUpDiv(perKgMinor, 1000);
  }

  /// تفعيل البيع بالوزن لمنتج — الكمية تُدار بالغرام من الاستلام إلى البيع.
  ProductState enableWeightSelling({
    required UserSession session,
    required String productId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageProducts);
    final product = catalog.productOf(productId);
    if (product.soldByWeight) {
      throw StateError('المنتج «$productId» مفعّل للبيع بالوزن مسبقاً');
    }
    final updated = ProductState(
      id: product.id,
      name: product.name,
      fixedSalePriceMinor: product.fixedSalePriceMinor,
      variableCostMinor: product.variableCostMinor,
      currency: product.currency,
      branchId: product.branchId,
      warehouseId: product.warehouseId,
      createdAt: product.createdAt,
      categoryId: product.categoryId,
      soldByWeight: true,
      deletion: product.deletion,
    );
    db.products[productId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'product-weight-selling-enabled',
      docType: 'product',
      docRef: productId,
      payload: {'unit': 'gram', 'perKgPriceMinor': product.fixedSalePriceMinor},
      at: at,
    );
    return updated;
  }

  ProductCategory _requireActiveCategory(String categoryId) {
    final category = db.categories[categoryId];
    if (category == null) {
      throw StateError('التصنيف غير موجود ($categoryId) — أنشئه أولاً');
    }
    if (category.isDeleted) {
      throw DeletedEntityException(
          'product-category', categoryId, category.deletion.deletedReason ?? '');
    }
    return category;
  }

  void _requireItemOrProduct(String itemId) {
    final item = db.items[itemId];
    final product = db.products[itemId];
    final itemDeleted = item != null && item.isDeleted;
    final productDeleted = product != null && product.isDeleted;
    if (itemDeleted || productDeleted) {
      throw DeletedEntityException('product', itemId, 'صنف محذوف منطقياً');
    }
    if (item == null && product == null) {
      throw StateError('الصنف غير موجود ($itemId) — سجّله أولاً');
    }
  }
}
