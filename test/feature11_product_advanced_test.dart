/// الميزة 11 — المنتجات المتقدمة: التصنيفات وهامش القسم، الباركودات المتعددة
/// والباركود الداخلي، والبيع بالوزن (بطاقة T13).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('تصنيف بهامش قسم يحسب السعر المقترح من التكلفة، وربط المنتج بالتصنيف', () {
    final h = Harness()..seedRegisters();
    h.db.run('cats', (db) {
      h.advanced.createCategory(
        session: h.manager,
        id: 'CAT-DAIRY',
        name: 'قسم الألبان',
        marginBps: 2500,
        at: Harness.t,
      );
      h.products.addProduct(
        session: h.warehouseKeeper,
        id: 'IT-MILK',
        name: 'حليب',
        fixedSalePriceMinor: 900,
        variableCostMinor: 900,
        currency: 'SYP',
        at: Harness.t,
      );
      h.advanced.assignCategory(
        session: h.manager,
        productId: 'IT-MILK',
        categoryId: 'CAT-DAIRY',
        at: Harness.t,
      );
    });

    final product = h.db.products['IT-MILK']!;
    expect(product.categoryId, 'CAT-DAIRY');
    // هامش 25% فوق تكلفة 900 → 900 × 1.25 = 1125 بالضبط.
    expect(
      h.db.run('suggest', (_) => h.advanced.suggestedPriceFor('IT-MILK')),
      1125,
    );
    expect(h.advanced.activeCategories().length, 1);

    // المنتج الجديد مباشرة بتصنيف قائم يعمل من addProduct نفسه.
    h.db.run('add-cat', (db) {
      h.products.addProduct(
        session: h.warehouseKeeper,
        id: 'IT-YOG',
        name: 'لبن',
        fixedSalePriceMinor: 700,
        variableCostMinor: 500,
        currency: 'SYP',
        categoryId: 'CAT-DAIRY',
        at: Harness.t,
      );
    });
    expect(h.db.products['IT-YOG']!.categoryId, 'CAT-DAIRY');
    // التصنيف غير الموجود يرفض عند الإضافة.
    expect(
      () => h.db.run('bad-cat', (db) {
        h.products.addProduct(
          session: h.warehouseKeeper,
          id: 'IT-X',
          name: 'مجهول',
          fixedSalePriceMinor: 100,
          variableCostMinor: 50,
          currency: 'SYP',
          categoryId: 'CAT-NOPE',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('CAT-NOPE'))),
    );
  });

  test('تعطيل التصنيف منطقي يمنع الربط الجديد ولا يمس المنتجات المرتبطة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.advanced.createCategory(
        session: h.manager,
        id: 'CAT-SWEET',
        name: 'قسم الحلويات',
        marginBps: 1500,
        at: Harness.t,
      );
      h.products.addProduct(
        session: h.warehouseKeeper,
        id: 'IT-CAKE',
        name: 'كيك',
        fixedSalePriceMinor: 1200,
        variableCostMinor: 1000,
        currency: 'SYP',
        categoryId: 'CAT-SWEET',
        at: Harness.t,
      );
      h.advanced.deactivateCategory(
        session: h.manager,
        categoryId: 'CAT-SWEET',
        reason: 'إعادة تنظيم الأقسام',
        at: Harness.t,
      );
    });
    expect(h.db.categories['CAT-SWEET']!.isDeleted, isTrue);
    expect(h.db.products['IT-CAKE']!.categoryId, 'CAT-SWEET');
    expect(
      () => h.db.run('assign-dead', (db) {
        h.advanced.assignCategory(
          session: h.manager,
          productId: 'IT-CAKE',
          categoryId: 'CAT-SWEET',
          at: Harness.t,
        );
      }),
      throwsA(isA<DeletedEntityException>()),
    );
  });

  test('باركودات متعددة للصنف الواحد + توليد باركود داخلي فريد بالترقيم', () {
    final h = Harness()..seedRegisters();
    h.db.run('barcodes', (db) {
      h.advanced.registerItemBarcode(
        session: h.warehouseKeeper,
        barcode: 'BC-A',
        itemId: 'IT-1',
        at: Harness.t,
      );
      h.advanced.registerItemBarcode(
        session: h.warehouseKeeper,
        barcode: 'BC-B',
        itemId: 'IT-1',
        at: Harness.t,
      );
      expect(
        h.advanced.generateInternalBarcode(
          session: h.warehouseKeeper,
          itemId: 'IT-1',
          at: Harness.t,
        ),
        'HSP-000001',
      );
      expect(
        h.advanced.generateInternalBarcode(
          session: h.warehouseKeeper,
          itemId: 'IT-1',
          at: Harness.t,
        ),
        'HSP-000002',
      );
    });
    // البحث بأي باركود يعيد الصنف نفسه.
    expect(h.advanced.itemForBarcode('BC-A'), 'IT-1');
    expect(h.advanced.itemForBarcode('BC-B'), 'IT-1');
    expect(h.advanced.itemForBarcode('HSP-000001'), 'IT-1');
    expect(h.advanced.itemForBarcode('HSP-000002'), 'IT-1');
    expect(h.advanced.itemForBarcode('NOPE'), isNull);
    // كل باركودات الصنف الواحد مجتمعة (شاملاً باركود البذرة BC-100).
    expect(
      h.advanced.barcodesOfItem('IT-1'),
      ['BC-100', 'BC-A', 'BC-B', 'HSP-000001', 'HSP-000002'],
    );
    // الباركود المكرر يرفض حتى على الصنف نفسه.
    expect(
      () => h.db.run('dup', (db) {
        h.advanced.registerItemBarcode(
          session: h.warehouseKeeper,
          barcode: 'BC-A',
          itemId: 'IT-1',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('مسجّل مسبقاً'))),
    );
  });

  test('البيع بالوزن: سعر الغرام من سعر الكيلو وبيع 1500 غراماً يصرف المخزون غراماً', () {
    final h = Harness()..seedRegisters();
    h.db.run('weight-setup', (db) {
      h.products.addProduct(
        session: h.warehouseKeeper,
        id: 'IT-MEAT',
        name: 'لحم بالكيلو',
        fixedSalePriceMinor: 5000,
        variableCostMinor: 0,
        currency: 'SYP',
        at: Harness.t,
      );
      h.advanced.enableWeightSelling(
        session: h.manager,
        productId: 'IT-MEAT',
        at: Harness.t,
      );
      h.products.receiveStockForProduct(
        session: h.warehouseKeeper,
        productId: 'IT-MEAT',
        qty: 20000,
        unitCostMinor: 3000,
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
        docRef: 'seed-meat',
      );
    });
    expect(h.db.products['IT-MEAT']!.soldByWeight, isTrue);
    // سعر الكيلو 5000 → سعر الغرام 5 (تقريب نصف وحدة لأعلى).
    expect(ProductAdvancedService.unitPricePerGramFromPerKg(5000), 5);
    // 5.5 غرامياً → 6 بالتقريب نصف وحدة أو أكثر لأعلى.
    expect(ProductAdvancedService.unitPricePerGramFromPerKg(5500), 6);
    expect(ProductAdvancedService.unitPricePerGramFromPerKg(5001), 5);

    final invoice = h.db.run('weight-sale', (db) {
      return h.sales.sellCash(
        session: h.cashier,
        items: [
          (
            itemId: 'IT-MEAT',
            qty: 1500,
            unitPriceMinor: ProductAdvancedService.unitPricePerGramFromPerKg(5000)
          )
        ],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    expect(invoice.totalMinor, 1500 * 5);
    // المخزون صُرف بالغرام: 20000 − 1500 = 18500.
    expect(h.db.items['IT-MEAT']!.qty, 18500);
    // التفعيل المكرر يرفض.
    expect(
      () => h.db.run('dup-weight', (db) {
        h.advanced.enableWeightSelling(
          session: h.manager,
          productId: 'IT-MEAT',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>()),
    );
  });

  test('RBAC والذرّية: الكاشير محجوب، وفشل داخل المعاملة يتراجع عن التصنيف والباركود', () {
    final h = Harness()..seedRegisters();
    // الكاشير محجوب من إدارة التصنيفات والباركود.
    expect(
      () => h.db.run('rbac', (db) {
        h.advanced.createCategory(
          session: h.cashier,
          id: 'CAT-X',
          name: 'ممنوع',
          marginBps: 100,
          at: Harness.t,
        );
      }),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(
      () => h.db.run('rbac2', (db) {
        h.advanced.registerItemBarcode(
          session: h.cashier,
          barcode: 'BC-C',
          itemId: 'IT-1',
          at: Harness.t,
        );
      }),
      throwsA(isA<PermissionDeniedException>()),
    );
    // الذرّية: إنشاء تصنيف ثم خطأ باركود مكرر يتراجع عن كليهما بلا أثر.
    h.db.run('seed-bc', (db) {
      h.advanced.registerItemBarcode(
        session: h.warehouseKeeper,
        barcode: 'BC-SEED',
        itemId: 'IT-1',
        at: Harness.t,
      );
    });
    expect(
      () => h.db.run('atomic', (db) {
        h.advanced.createCategory(
          session: h.manager,
          id: 'CAT-ATOMIC',
          name: 'ذرّية',
          marginBps: 500,
          at: Harness.t,
        );
        h.advanced.registerItemBarcode(
          session: h.warehouseKeeper,
          barcode: 'BC-SEED',
          itemId: 'IT-1',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>()),
    );
    expect(h.db.categories.containsKey('CAT-ATOMIC'), isFalse);
    // باركود البذرة BC-100 والباركود المبذور باقيان، ولا أثر لعملية التراجع.
    expect(h.advanced.barcodesOfItem('IT-1'), ['BC-100', 'BC-SEED']);
    // سلسلة التدقيق سليمة بعد التراجع.
    expect(h.db.audit.verify(), isTrue);
  });
}
