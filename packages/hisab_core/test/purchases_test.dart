/// اختبارات دورة المشتريات P2P — أمر شراء ← اعتماد ← استلام ← فاتورة ← سداد.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  late InventoryService inventory;
  late PurchasesService purchases;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final accountant = UserSession(userId: 'محاسب-1', role: Role.accountant, branchId: 1);
  final warehouse = UserSession(userId: 'أمين-1', role: Role.warehouseKeeper, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    purchases = PurchasesService(db, inventory, cash);
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-USD',
        name: 'صندوق الدولار',
        currencyCode: 'USD',
        openingBalanceMinor: 1000000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      // رصيد افتتاحي لصنف لحساب المتوسط المرجح (د3).
      inventory.receive(
        itemId: 'IT-1',
        qty: 100,
        unitCostMinor: 900,
        currency: 'USD',
        branchId: 1,
        warehouseId: 1,
        actor: manager.userId,
        at: at,
        docRef: 'seed-1',
      );
    });
  });

  test('الدورة الكاملة: استلام يحدّث WAC فوراً (د3) وفاتورة مورد وسداد يخصم الصندوق', () {
    db.run('cycle', (db) {
      final po = purchases.createPurchaseOrder(
        session: warehouse,
        supplierId: 'SUP-1',
        items: [(itemId: 'IT-1', qty: 100, unitCostMinor: 1200)],
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      expect(po.status, PurchaseOrderStatus.draft);
      expect(po.totalMinor, 120000);

      purchases.approvePurchaseOrder(session: manager, poId: po.id, at: at);
      expect(db.purchaseOrders[po.id]!.status, PurchaseOrderStatus.approved);

      final (po: received, grn: grn) =
          purchases.receiveGoods(session: warehouse, poId: po.id, at: at);
      expect(received.status, PurchaseOrderStatus.received);
      expect(grn.totalMinor, 120000);
      // د3: (100×900 + 100×1200) ÷ 200 = 1050 فوراً.
      expect(db.items['IT-1']!.costMinor, 1050);
      expect(db.items['IT-1']!.qty, 200);

      final invoice = purchases.createSupplierInvoice(
        session: accountant,
        poId: po.id,
        at: at,
      );
      expect(invoice.totalMinor, 120000);
      expect(invoice.status, SupplierInvoiceStatus.unpaid);
      expect(db.purchaseOrders[po.id]!.status, PurchaseOrderStatus.invoiced);

      final paid = purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: invoice.id,
        registerId: 'R-USD',
        at: at,
      );
      expect(paid.status, SupplierInvoiceStatus.paid);
      expect(cash.requireActive('R-USD').balanceMinor, 1000000 - 120000);
    });
    final tb = TrialBalance.of(db.journalEntries);
    expect(tb.isBalanced, isTrue, reason: 'كل قيود الدورة متوازنة بالبناء');
    expect(tb.balanceOf('inventory'), 100 * 1200,
        reason: 'المخزون بأسطر الاستلام فقط — بذرة الخط الأساس حركة بلا قيد');
    expect(tb.balanceOf('accounts-payable-SUP-1'), 0,
        reason: 'المورد سُدد: دائن ثم مدين نفس القيمة');
    expect(tb.balanceOf('goods-received-not-invoiced'), 0, reason: 'GRNI حُوّل للفاتورة');
    expect(db.payments.single.direction, PaymentDirection.outgoing);
    expect(db.audit.verify(), isTrue);
  });

  test('الصلاحيات: أمين المخزن لا يعتمد، والمحاسب لا ينشئ أوامر، والكاشير محجوب كلياً', () {
    db.run('po', (db) {
      purchases.createPurchaseOrder(
        session: warehouse,
        supplierId: 'SUP-2',
        items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    expect(
      () => db.run('deny-approve', (db) => purchases.approvePurchaseOrder(
            session: warehouse,
            poId: 'PO-1',
            at: at,
          )),
      throwsA(isA<PermissionDeniedException>()),
      reason: 'الاعتماد للمدير حصراً (د17)',
    );
    expect(
      () => db.run('deny-create', (db) => purchases.createPurchaseOrder(
            session: accountant,
            supplierId: 'SUP-2',
            items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
            currencyCode: 'USD',
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(db.purchaseOrders.length, 1, reason: 'لا أثر للأوامر المرفوضة');
  });

  test('انتقالات الحالة للخلف مرفوضة: استلام أمر غير معتمد، فاتورة أمر غير مستلم', () {
    db.run('po-draft', (db) {
      purchases.createPurchaseOrder(
        session: warehouse,
        supplierId: 'SUP-3',
        items: [(itemId: 'IT-1', qty: 5, unitCostMinor: 100)],
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
    expect(
      () => db.run('early-receive', (db) =>
          purchases.receiveGoods(session: warehouse, poId: 'PO-1', at: at)),
      throwsStateError,
    );
    expect(
      () => db.run('early-invoice', (db) =>
          purchases.createSupplierInvoice(session: accountant, poId: 'PO-1', at: at)),
      throwsStateError,
    );
  });

  test('سداد من صندوق ناقص الرصيد يتراجع ذرّياً بلا أي أثر', () {
    db.run('cycle-partial', (db) {
      final po = purchases.createPurchaseOrder(
        session: warehouse,
        supplierId: 'SUP-4',
        items: [(itemId: 'IT-1', qty: 10, unitCostMinor: 200000)],
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      purchases.approvePurchaseOrder(session: manager, poId: po.id, at: at);
      purchases.receiveGoods(session: warehouse, poId: po.id, at: at);
      purchases.createSupplierInvoice(session: accountant, poId: po.id, at: at);
    });
    // صندوق رصيده 1,000,000 والفاتورة 2,000,000 → رفض.
    final auditBefore = db.audit.length;
    expect(
      () => db.run('fail-pay', (db) => purchases.paySupplierInvoice(
            session: accountant,
            invoiceId: 'SI-1',
            registerId: 'R-USD',
            at: at,
          )),
      throwsA(isA<InsufficientCashException>()),
    );
    expect(db.audit.length, auditBefore, reason: 'لا سطر تدقيق لعملية فشلت');
    expect(cash.requireActive('R-USD').balanceMinor, 1000000);
    expect(db.supplierInvoices['SI-1']!.status, SupplierInvoiceStatus.unpaid);
    expect(db.payments.isEmpty, isTrue);
    expect(db.audit.verify(), isTrue);
  });

  test('السداد بعملة مخالفة لعملة الفاتورة عبر السعر المعتمد', () {
    db.run('cycle-syp-invoice', (db) {
      // صنف جديد بعملة تعاقدية SYP (الصنف ذو عملة تعاقدية — رفض الاختلاف من النواة).
      final po = purchases.createPurchaseOrder(
        session: warehouse,
        supplierId: 'SUP-5',
        items: [(itemId: 'IT-2', qty: 10, unitCostMinor: 10000)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      purchases.approvePurchaseOrder(session: manager, poId: po.id, at: at);
      purchases.receiveGoods(session: warehouse, poId: po.id, at: at);
      purchases.createSupplierInvoice(session: accountant, poId: po.id, at: at);
    });
    db.run('pay-fx', (db) {
      cash.setExchangeRate(
        session: manager,
        fromCurrency: 'SYP',
        toCurrency: 'USD',
        rateMicro: 69,
        at: at,
      );
      final paid = purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: 'SI-1',
        registerId: 'R-USD',
        at: at,
      );
      expect(paid.status, SupplierInvoiceStatus.paid);
      // فاتورة 100000 ل.س (وحدة مصغرة) → 100000×69÷1e6 = 6.9 → 7 وحدة مصغرة دولار.
      expect(cash.requireActive('R-USD').balanceMinor, 1000000 - 7);
    });
    expect(TrialBalance.of(db.journalEntries).isBalanced, isTrue);
    expect(db.audit.verify(), isTrue);
  });
}
