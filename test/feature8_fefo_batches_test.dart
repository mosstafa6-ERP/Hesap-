/// الميزة 8 — بطاقة T10: الدفعات FEFO وتواريخ الصلاحية وتسويات الجرد.
///
/// - الصرف بالبيع يتبع الأقرب انتهاءً أولاً، والمنتهي لا يُصرف حصراً.
/// - تسوية الجرد تقارن بالرصيد المشتق من الحركات وتسجل قيداً متوازناً.
/// - الإتلاف يخرج المنتهي للعهدة الناقصة بقيمته الدفترية.
/// - التحويل يصرف من دفعات المصدر (الصالح أولاً) وينشئ دفعة في الهدف.
/// - الصنف بلا دفعات يبقى سلوكه القديم كما هو، والتراجع الذري بلا أثر.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  late Harness h;
  late BatchService batches;

  setUp(() {
    h = Harness();
    batches = BatchService(h.db, h.inventory);
    h.seedRegisters();
  });

  group('T10 — الدفعات FEFO والصلاحية وتسويات الجرد', () {
    test('الصرف يتبع الأقرب انتهاءً أولاً عبر البيع', () {
      h.db.run('receive', (_) {
        batches.receiveBatch(
          session: h.warehouseKeeper,
          itemId: 'IT-1',
          qty: 10,
          unitCostMinor: 1000,
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          expiryDate: DateTime.utc(2027, 1, 5),
          at: Harness.t,
          docRef: 'B-receive-1',
        );
        batches.receiveBatch(
          session: h.warehouseKeeper,
          itemId: 'IT-1',
          qty: 10,
          unitCostMinor: 1000,
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          expiryDate: DateTime.utc(2026, 12, 20),
          at: Harness.t,
          docRef: 'B-receive-2',
        );
      });
      h.db.run('sell', (_) => h.inventory.issueForSale(
            itemId: 'IT-1',
            qty: 15,
            branchId: 1,
            warehouseId: 1,
            actor: h.cashier.userId,
            at: Harness.t,
            docRef: 'INV-FEFO',
          ));
      final remaining = h.db.batches.values
          .where((b) => b.itemId == 'IT-1')
          .toList()
        ..sort((a, b) => a.expiryDate!.compareTo(b.expiryDate!));
      expect(remaining[0].expiryDate, DateTime.utc(2026, 12, 20));
      expect(remaining[0].qty, 0, reason: 'الأقرب انتهاءً صُرف أولاً حتى نفاده');
      expect(remaining[1].qty, 5, reason: 'اللاحقة صُرف منها الباقي');
      expect(h.db.items['IT-1']!.qty, 105, reason: '100 بذرة + 20 دفعات − 15 بيع');
      expect(h.db.audit.verify(), isTrue);
    });

    test('المنتهي الصلاحية لا يُصرف بيعاً حتى لو كفى الرصيد الكلي', () {
      h.db.run('receive', (_) => batches.receiveBatch(
            session: h.warehouseKeeper,
            itemId: 'IT-1',
            qty: 10,
            unitCostMinor: 1000,
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            expiryDate: Harness.t.add(const Duration(hours: 1)),
            at: Harness.t,
          ));
      final later = Harness.t.add(const Duration(hours: 2));
      expect(
        () => h.db.run('sell-expired', (_) => h.inventory.issueForSale(
              itemId: 'IT-1',
              qty: 5,
              branchId: 1,
              warehouseId: 1,
              actor: h.cashier.userId,
              at: later,
              docRef: 'INV-EXP',
            )),
        throwsA(isA<InsufficientStockException>()),
      );
      final wo = h.db.run('write-off', (_) => batches.writeOffExpired(
            session: h.manager,
            itemId: 'IT-1',
            warehouseId: 1,
            branchId: 1,
            at: later,
          ));
      expect(wo.writtenOffQty, 10);
      expect(wo.valueMinor, 10000);
      final tb = TrialBalance.of(h.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('inventory-shrinkage'), 10000,
          reason: 'العهدة الناقصة مدينة بقيمة المنتهي المُتلف');
      h.db.run('sell-after', (_) => h.inventory.issueForSale(
            itemId: 'IT-1',
            qty: 5,
            branchId: 1,
            warehouseId: 1,
            actor: h.cashier.userId,
            at: later,
            docRef: 'INV-OK',
          ));
      expect(h.db.items['IT-1']!.qty, 95, reason: '100 بذرة + 10 دفعة − 10 إتلاف − 5 بيع');
      expect(h.db.audit.verify(), isTrue);
    });

    test('تسوية جرد بالزيادة: حركة داخلية وقيد دائن فارق جرد ودفعة تسوية', () {
      h.db.run('receive', (_) => batches.receiveBatch(
            session: h.warehouseKeeper,
            itemId: 'IT-2',
            qty: 10,
            unitCostMinor: 500,
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            expiryDate: null,
            at: Harness.t,
          ));
      // المشتق من الحركات: 10 من الدفعة حصراً (لا بذرة لـ IT-2 في العدة) → إحصاء 15: زيادة 5.
      final r = h.db.run('adjust-up', (_) => batches.adjustStock(
            session: h.manager,
            itemId: 'IT-2',
            warehouseId: 1,
            branchId: 1,
            countedQty: 15,
            reason: 'إحصاء فعلي',
            at: Harness.t,
          ));
      expect(r.delta, 5);
      expect(r.adjustmentId, isNotNull);
      expect(h.db.items['IT-2']!.qty, 15);
      final tb = TrialBalance.of(h.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('inventory'), 2500, reason: 'مدين المخزون 5×500');
      expect(tb.balanceOf('inventory-adjustment'), -2500,
          reason: 'دائن فارق الجرد');
      expect(
        h.db.batches.values.where((b) => b.sourceType == 'adjust').length,
        1,
        reason: 'الزيادة تنشأ دفعة تسوية بلا صلاحية',
      );
      expect(h.db.audit.verify(), isTrue);
    });

    test('تسوية جرد بالنقص تُصرف من الدفعات بالأقرب انتهاءً', () {
      h.db.run('receive', (_) {
        batches.receiveBatch(
          session: h.warehouseKeeper,
          itemId: 'IT-2',
          qty: 10,
          unitCostMinor: 500,
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          expiryDate: DateTime.utc(2026, 12, 20),
          at: Harness.t,
        );
        batches.receiveBatch(
          session: h.warehouseKeeper,
          itemId: 'IT-2',
          qty: 5,
          unitCostMinor: 500,
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          expiryDate: null,
          at: Harness.t,
        );
      });
      // المشتق: 10 + 5 = 15 → إحصاء 12: نقص 3 يُخرج من الأقرب انتهاءً.
      final r = h.db.run('adjust-down', (_) => batches.adjustStock(
            session: h.manager,
            itemId: 'IT-2',
            warehouseId: 1,
            branchId: 1,
            countedQty: 12,
            reason: 'نقص إحصاء',
            at: Harness.t,
          ));
      expect(r.delta, -3);
      final b1 =
          h.db.batches.values.firstWhere((b) => b.expiryDate != null);
      final b2 =
          h.db.batches.values.firstWhere((b) => b.expiryDate == null);
      expect(b1.qty, 7, reason: 'النقص صُرف من الأقرب انتهاءً');
      expect(b2.qty, 5, reason: 'بلا صلاحية تُصرف أخيراً');
      expect(h.db.items['IT-2']!.qty, 12);
      final tb = TrialBalance.of(h.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('inventory-shrinkage'), 1500,
          reason: 'مدين العهدة الناقصة 3×500');
      expect(h.db.audit.verify(), isTrue);
    });

    test('التحويل يصرف من دفعات المصدر وينشئ دفعة في الهدف', () {
      h.db.run('setup', (_) => batches.receiveBatch(
            session: h.warehouseKeeper,
            itemId: 'IT-2',
            qty: 10,
            unitCostMinor: 500,
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            expiryDate: DateTime.utc(2026, 12, 20),
            at: Harness.t,
          ));
      h.db.run('transfer', (_) => h.transfers.transferStock(
            session: h.warehouseKeeper,
            itemId: 'IT-2',
            qty: 4,
            branchId: 1,
            fromWarehouseId: 1,
            toWarehouseId: 2,
            at: Harness.t,
          ));
      final src =
          h.db.batches.values.firstWhere((b) => b.warehouseId == 1);
      final dst =
          h.db.batches.values.firstWhere((b) => b.warehouseId == 2);
      expect(src.qty, 6);
      expect(dst.qty, 4);
      expect(dst.expiryDate, isNull);
      expect(dst.sourceType, 'transfer');
      expect(h.db.audit.verify(), isTrue);
    });

    test('صنف بلا دفعات يبقى سلوكه كما هو — بلا صفوف دفعات', () {
      h.db.run('receive', (_) => h.inventory.receive(
            itemId: 'IT-9',
            qty: 20,
            unitCostMinor: 300,
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            actor: h.warehouseKeeper.userId,
            at: Harness.t,
            docRef: 'seed-it9',
          ));
      h.db.run('sell', (_) => h.inventory.issueForSale(
            itemId: 'IT-9',
            qty: 5,
            branchId: 1,
            warehouseId: 1,
            actor: h.cashier.userId,
            at: Harness.t,
            docRef: 'INV-PLAIN',
          ));
      expect(h.db.batches, isEmpty);
      expect(h.db.items['IT-9']!.qty, 15);
      expect(h.db.audit.verify(), isTrue);
    });

    test('التراجع الذري: فشل التسوية يترك دفتر الدفعات والحركات بلا أثر', () {
      h.db.run('receive', (_) => batches.receiveBatch(
            session: h.warehouseKeeper,
            itemId: 'IT-2',
            qty: 10,
            unitCostMinor: 500,
            currency: 'SYP',
            branchId: 1,
            warehouseId: 1,
            expiryDate: null,
            at: Harness.t,
          ));
      expect(
        () => h.db.run('boom', (_) {
          batches.adjustStock(
            session: h.manager,
            itemId: 'IT-2',
            warehouseId: 1,
            branchId: 1,
            countedQty: 15,
            reason: 'فاشلة',
            at: Harness.t,
          );
          throw StateError('انقطاع أثناء الترحيل');
        }),
        throwsStateError,
      );
      expect(h.db.batches.length, 1);
      expect(h.db.batches.values.first.qty, 10);
      expect(h.db.items['IT-2']!.qty, 10, reason: 'التراجع الذري أعاد ما قبل التسوية: 10 من الدفعة حصراً');
      expect(
        h.db.journalEntries
            .where((j) => j.docType == 'stock-adjustment'),
        isEmpty,
      );
      expect(h.db.audit.verify(), isTrue);
    });
  });
}
