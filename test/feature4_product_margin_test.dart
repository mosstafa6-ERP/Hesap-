/// الميزة 4 — إضافة منتج: سعر بيع ثابت + تكلفة متغيرة، مع إشعار
/// «سالب الهامش» الإلزامي عند انقلاب الهامش (متطلب المالك الملزم).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  group('الميزة 4 — كتالوج المنتجات والهامش', () {
    test('إضافة منتج بهامش موجب: بلا إشعارات وهامش الوحدة دقيق', () {
      final h = Harness();
      final r = h.db.run('p-ok', (_) => h.products.addProduct(
            session: h.warehouseKeeper,
            id: 'PRD-1',
            name: 'شاي أخضر 500غ',
            fixedSalePriceMinor: 120000,
            variableCostMinor: 90000,
            currency: 'SYP',
            at: Harness.t,
          ));

      expect(r.hasNegativeMarginWarning, isFalse);
      expect(r.warnings, isEmpty);
      expect(r.product.unitMarginMinor, 30000);
      expect(r.product.isNegativeMargin, isFalse);
      expect(h.products.productOf('PRD-1').name, 'شاي أخضر 500غ');
      expect(h.db.audit.verify(), isTrue);
    });

    test('التحقق الملزم: سعر أقل من التكلفة يظهر إشعار «سالب الهامش» صراحة', () {
      final h = Harness();
      final r = h.db.run('p-neg', (_) => h.products.addProduct(
            session: h.manager,
            id: 'PRD-2',
            name: 'سكر ناعم 1كغ',
            fixedSalePriceMinor: 8000,
            variableCostMinor: 9000,
            currency: 'SYP',
            at: Harness.t,
          ));

      // ← المتطلب الملزم من المالك: الاختبار يتحقق من ظهور الإشعار.
      expect(r.hasNegativeMarginWarning, isTrue);
      expect(r.warnings.single, contains('سالب الهامش'));
      expect(r.warnings.single, contains('-1000'));
      expect(r.product.isNegativeMargin, isTrue);
      expect(r.product.unitMarginMinor, -1000);
      // الإدخال وُثّق في التدقيق بعلم الهامش السالب (سجل إلحاقي — القاعدة 8).
      final row =
          h.db.audit.rows.lastWhere((row) => row.docRef == 'PRD-2');
      expect(row.payload['negativeMargin'], isTrue);
      expect(h.db.audit.verify(), isTrue);
    });

    test('الاستلام يرفع التكلفة المتغيرة بالمعدل المرجح وقد يقلب الهامش سالباً',
        () {
      final h = Harness();
      h.db.run('p-seed', (_) {
        h.products.addProduct(
          session: h.manager,
          id: 'PRD-3',
          name: 'زيت دوار الشمس',
          fixedSalePriceMinor: 120000,
          variableCostMinor: 90000,
          currency: 'SYP',
          at: Harness.t,
        );
      });

      // دفعة أولى 100 وحدة بـ 90000 ⇒ التكلفة المتغيرة 90000.
      final r1 = h.db.run('p-in1', (_) => h.products.receiveStockForProduct(
            session: h.warehouseKeeper,
            productId: 'PRD-3',
            qty: 100,
            unitCostMinor: 90000,
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
            docRef: 'GRN-1',
          ));
      expect(r1.product.variableCostMinor, 90000);
      expect(r1.hasNegativeMarginWarning, isFalse);

      // دفعة ثانية 200 وحدة بـ 150000 ⇒ متوسط مرجح
      // (100×90000 + 200×150000) ÷ 300 = 130000 ⇒ الهامش −10000 سالب.
      final r2 = h.db.run('p-in2', (_) => h.products.receiveStockForProduct(
            session: h.warehouseKeeper,
            productId: 'PRD-3',
            qty: 200,
            unitCostMinor: 150000,
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
            docRef: 'GRN-2',
          ));

      expect(r2.product.variableCostMinor, 130000);
      expect(r2.product.isNegativeMargin, isTrue);
      expect(r2.hasNegativeMarginWarning, isTrue);
      expect(r2.warnings.single, contains('سالب الهامش'));
      // المخزون الخام ارتفع مع الاستلامين.
      expect(h.db.items['PRD-3']!.qty, 300);
      expect(h.db.audit.verify(), isTrue);
    });

    test('تحديث سعر البيع الثابت يعيد حساب الهامش ويُصدر الإشعار عند الحاجة',
        () {
      final h = Harness();
      h.db.run('p-seed2', (_) {
        h.products.addProduct(
          session: h.manager,
          id: 'PRD-4',
          name: 'أرز بسمتي',
          fixedSalePriceMinor: 100000,
          variableCostMinor: 80000,
          currency: 'SYP',
          at: Harness.t,
        );
      });

      // خفض السعر تحت التكلفة ⇒ إشعار الهامش السالب.
      final r = h.db.run('p-cut', (_) => h.products.updateSalePrice(
            session: h.manager,
            productId: 'PRD-4',
            newFixedSalePriceMinor: 70000,
            at: Harness.t,
          ));

      expect(r.product.fixedSalePriceMinor, 70000);
      expect(r.product.isNegativeMargin, isTrue);
      expect(r.hasNegativeMarginWarning, isTrue);
    });

    test('بوابة القاعدة 1: أي قيمة عشرية في مسار مالي تُرفض فوراً', () {
      expect(
        () => IntAudit.requireIntMoney(12.5, name: 'fixedSalePriceMinor'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
      expect(
        () => IntAudit.requireIntMoney(0.25, name: 'variableCostMinor'),
        throwsA(isA<DoubleMoneyForbiddenException>()),
      );
    });

    test('الكاشير محجوب من إدارة المنتجات والرفض في طبقة الخدمة', () {
      final h = Harness();
      expect(
        () => h.db.run('p-deny', (_) => h.products.addProduct(
              session: h.cashier,
              id: 'PRD-X',
              name: 'محاول مرفوضة',
              fixedSalePriceMinor: 1000,
              variableCostMinor: 500,
              currency: 'SYP',
              at: Harness.t,
            )),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(h.db.products.containsKey('PRD-X'), isFalse);
    });

    test('منتج مكرر المعرّف يرفض، والتعطيل منطقي لا نهائي (القاعدة 2)', () {
      final h = Harness();
      h.db.run('p-dup', (_) => h.products.addProduct(
            session: h.manager,
            id: 'PRD-5',
            name: 'قهوة',
            fixedSalePriceMinor: 50000,
            variableCostMinor: 30000,
            currency: 'SYP',
            at: Harness.t,
          ));
      expect(
        () => h.db.run('p-dup2', (_) => h.products.addProduct(
              session: h.manager,
              id: 'PRD-5',
              name: 'قهوة ثانية',
              fixedSalePriceMinor: 60000,
              variableCostMinor: 30000,
              currency: 'SYP',
              at: Harness.t,
            )),
        throwsA(isA<StateError>()),
      );

      final deactivated = h.db.run('p-off', (_) => h.products.deactivateProduct(
            session: h.manager,
            productId: 'PRD-5',
            reason: 'إيقاف الصنف',
            at: Harness.t,
          ));
      expect(deactivated.isDeleted, isTrue);
      // لا يُعرض في النشطة ولا يُقبل عليه استلام.
      expect(
        h.products.activeProducts().map((p) => p.id),
        isNot(contains('PRD-5')),
      );
      expect(
        () => h.db.run('p-in3', (_) => h.products.receiveStockForProduct(
              session: h.warehouseKeeper,
              productId: 'PRD-5',
              qty: 1,
              unitCostMinor: 30000,
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
              docRef: 'GRN-3',
            )),
        throwsA(isA<DeletedEntityException>()),
      );
    });
  });
}
