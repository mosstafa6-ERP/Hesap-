/// الميزة 7 — بطاقة T9: المطابقة الثلاثية P2P (أمر الشراء ↔ سند الاستلام ↔
/// فاتورة المورد). حاجز قبل اعتماد الفاتورة وقبل السداد: الاستلام الزائد
/// وفوارق السعر وفوارق الإجمالي تُحجب، والتسليم الجزئي مسموح، والفارق المسموح
/// يُسجل بحساب purchase-variance.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  late Harness h;
  late PurchasesService purchases;

  setUp(() {
    h = Harness();
    purchases = PurchasesService(h.db, h.inventory, h.cash);
    h.seedRegisters();
  });

  /// دورة قياسية حتى الاستلام: أمر IT-1 بـ 1000 ل.س للوحدة.
  ({String poId, String grnId}) cycleToReceived({
    int qty = 10,
    int unitCostMinor = 1000,
    List<({String itemId, int qty, int unitCostMinor})>? overrides,
  }) {
    return h.db.run('cycle', (_) {
      final po = purchases.createPurchaseOrder(
        session: h.warehouseKeeper,
        supplierId: 'SUP-1',
        items: [(itemId: 'IT-1', qty: qty, unitCostMinor: unitCostMinor)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      purchases.approvePurchaseOrder(
          session: h.manager, poId: po.id, at: Harness.t);
      final grn = purchases
          .receiveGoods(
            session: h.warehouseKeeper,
            poId: po.id,
            at: Harness.t,
            overrides: overrides,
          )
          .grn;
      return (poId: po.id, grnId: grn.id);
    });
  }

  group('T9 — المطابقة الثلاثية P2P', () {
    test('فاتورة مطابقة تماماً تعبر الحاجز وتُسدد من الصندوق', () {
      final c = cycleToReceived();
      final si = h.db.run('invoice', (_) => purchases.createSupplierInvoice(
            session: h.accountant,
            poId: c.poId,
            at: Harness.t,
          ));
      expect(si.totalMinor, 10000);
      expect(si.status, SupplierInvoiceStatus.unpaid);

      final paid = h.db.run('pay', (_) => purchases.paySupplierInvoice(
            session: h.accountant,
            invoiceId: si.id,
            registerId: 'R-SYP',
            at: Harness.t,
          ));
      expect(paid.status, SupplierInvoiceStatus.paid);
      expect(h.cash.requireActive('R-SYP').balanceMinor, 500000000 - 10000);

      final tb = TrialBalance.of(h.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('goods-received-not-invoiced'), 0);
      expect(tb.balanceOf('accounts-payable-SUP-1'), 0);
      expect(h.db.audit.verify(), isTrue);
    });

    test('إجمالي معلن أعلى بلا سماح → رفض إنشاء الفاتورة كلياً', () {
      final c = cycleToReceived();
      expect(
        () => h.db.run('invoice-blocked',
            (_) => purchases.createSupplierInvoice(
                  session: h.accountant,
                  poId: c.poId,
                  at: Harness.t,
                  declaredTotalMinor: 10500,
                )),
        throwsA(isA<InvoiceMismatchException>()),
      );
      expect(h.db.supplierInvoices, isEmpty);
      expect(h.db.purchaseOrders[c.poId]!.status, PurchaseOrderStatus.received);
      expect(h.db.audit.verify(), isTrue);
    });

    test('سماح 2.5% يقبل فارقاً في الحد مع سطر فارق مشتريات في القيد', () {
      final c = cycleToReceived(); // المستلَم 10000
      final declared = 10250; // فارق 250 = 2.5% بالضبط — داخل السماح.
      final si = h.db.run('invoice-tolerance',
          (_) => purchases.createSupplierInvoice(
                session: h.accountant,
                poId: c.poId,
                at: Harness.t,
                declaredTotalMinor: declared,
                totalToleranceBps: 250,
              ));
      expect(si.totalMinor, declared);
      final tb = TrialBalance.of(h.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('purchase-variance'), 250,
          reason: 'الإجمالي المعلن أعلى — فارق مشتريات مدين');
      expect(tb.balanceOf('goods-received-not-invoiced'), 0,
          reason: 'GRNI حُوّل كاملاً رغم الفارق');
    });

    test('التسليم الجزئي مسموح: فاتورة على المستلَم فعلاً تعبر', () {
      final c = cycleToReceived(overrides: [
        (itemId: 'IT-1', qty: 8, unitCostMinor: 1000),
      ]);
      final si = h.db.run('invoice-partial',
          (_) => purchases.createSupplierInvoice(
                session: h.accountant,
                poId: c.poId,
                at: Harness.t,
              ));
      expect(si.totalMinor, 8000);
    });

    test('الاستلام الزائد يحجب الفاتورة', () {
      final c = cycleToReceived(overrides: [
        (itemId: 'IT-1', qty: 12, unitCostMinor: 1000),
      ]);
      expect(
        () => h.db.run('invoice-over',
            (_) => purchases.createSupplierInvoice(
                  session: h.accountant,
                  poId: c.poId,
                  at: Harness.t,
                )),
        throwsA(isA<InvoiceMismatchException>()),
      );
      expect(h.db.supplierInvoices, isEmpty);
    });

    test('فارق سعر الاستلام عن أمر الشراء يحجب الفاتورة', () {
      final c = cycleToReceived(overrides: [
        (itemId: 'IT-1', qty: 10, unitCostMinor: 1100),
      ]);
      expect(
        () => h.db.run('invoice-price',
            (_) => purchases.createSupplierInvoice(
                  session: h.accountant,
                  poId: c.poId,
                  at: Harness.t,
                )),
        throwsA(isA<InvoiceMismatchException>()),
      );
    });
  });
}
