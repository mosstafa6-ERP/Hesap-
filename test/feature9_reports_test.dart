/// الميزة 9 — بطاقة T11: القوائم المالية من القيود حصراً — قائمة الدخل
/// بالتكلفة المبيعة (COGS) والميزانية العمومية المتوازنة مع رأس المال
/// الافتتاحي، والرفض الصارم للحسابات غير المصنّفة.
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

  /// دورة كاملة محتبسة على صنف جديد IT-7: شراء P2P + بيعان نقديان +
  /// مرتجع + مصروف إيجار — كلها بقيود متوازنة.
  void buildLedger() {
    h.db.run('p2p', (_) {
      final po = purchases.createPurchaseOrder(
        session: h.warehouseKeeper,
        supplierId: 'SUP-1',
        items: [(itemId: 'IT-7', qty: 20, unitCostMinor: 600)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      purchases.approvePurchaseOrder(
          session: h.manager, poId: po.id, at: Harness.t);
      purchases.receiveGoods(session: h.warehouseKeeper, poId: po.id, at: Harness.t);
      purchases.createSupplierInvoice(session: h.accountant, poId: po.id, at: Harness.t);
      purchases.paySupplierInvoice(
          session: h.accountant, invoiceId: 'SI-1', registerId: 'R-SYP', at: Harness.t);
    });

    h.db.run('sales', (_) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-7', qty: 4, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-7', qty: 2, unitPriceMinor: 1100)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });

    h.db.run('return', (_) {
      SaleReturnService(h.db, PeriodLockingService(), h.inventory).createSaleReturn(
        session: h.cashier,
        actor: h.cashier.userId,
        invoiceId: 'INV-2',
        lines: [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'صنف معيب',
        at: Harness.t,
        branchId: 1,
        warehouseId: 1,
      );
    });

    h.db.run('expense', (_) {
      h.db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${h.db.nextSequence('journal')}',
        at: Harness.t,
        docType: 'manual',
        docId: 'RENT-1',
        lines: [
          JournalLine(
            account: 'expense-rent',
            debitMinor: 500,
            branchId: 1,
            warehouseId: 1,
            memo: 'إيجار المحل',
          ),
          JournalLine(
            account: 'cash-SYP-R-SYP',
            creditMinor: 500,
            branchId: 1,
            warehouseId: 1,
            memo: 'دفع الإيجار نقداً',
          ),
        ],
      ));
    });
  }

  group('T11 — القوائم المالية من القيود', () {
    test('قائمة الدخل: إيراد − مردودات − تكلفة مبيعة − مصاريف = صافي الربح', () {
      buildLedger();
      final income = IncomeStatement.of(h.db.journalEntries);
      expect(income.revenueMinor, 6200, reason: '4000 + 2200');
      expect(income.returnsMinor, 1100);
      expect(income.netRevenueMinor, 5100);
      expect(income.cogsMinor, 3000, reason: '2400 + 1200 − 600 مرتجع');
      expect(income.grossProfitMinor, 2100);
      expect(income.operatingExpensesMinor, 500);
      expect(income.otherIncomeMinor, 0);
      expect(income.netProfitMinor, 1600);
    });

    test('الميزانية العمومية متوازنة: الأصول = الالتزامات + حقوق الملكية', () {
      buildLedger();
      final bs = BalanceSheet.of(h.db.journalEntries, asOf: Harness.t);
      expect(bs.cashMinor, 500193700,
          reason: 'SYP: 500000000 + 6200 − 12000 − 500 = 499993700 وUSD: 200000');
      expect(bs.inventoryMinor, 9000, reason: '12000 شراء − 3600 مبيع + 600 مرتجع');
      expect(bs.totalAssetsMinor, 500202700);
      expect(bs.otherLiabilitiesMinor, 1100, reason: 'مردود الزبون العابر');
      expect(bs.ownerCapitalMinor, 500200000,
          reason: 'افتتاحي الصندوقين محتبس 500000000 + 200000');
      expect(bs.retainedEarningsMinor, 1600);
      expect(bs.equityMinor, 500201600);
      expect(bs.isBalanced, isTrue,
          reason: 'الأصول 500202700 = الالتزامات 1100 + حقوق الملكية 500201600');
      expect(h.db.audit.verify(), isTrue);
    });

    test('حساب غير مصنّف يرفض إصدار القوائم صراحة', () {
      buildLedger();
      h.db.run('mystery', (_) {
        h.db.journalEntries.add(JournalEntry.balanced(
          id: 'JE-${h.db.nextSequence('journal')}',
          at: Harness.t,
          docType: 'manual',
          docId: 'X-1',
          lines: [
            JournalLine(
              account: 'mystery-account',
              debitMinor: 100,
              branchId: 1,
              warehouseId: 1,
              memo: 'حساب بلا تصنيف',
            ),
            JournalLine(
              account: 'cash-SYP-R-SYP',
              creditMinor: 100,
              branchId: 1,
              warehouseId: 1,
              memo: 'مقابل',
            ),
          ],
        ));
      });
      expect(
        () => IncomeStatement.of(h.db.journalEntries),
        throwsStateError,
      );
      expect(
        () => BalanceSheet.of(h.db.journalEntries, asOf: Harness.t),
        throwsStateError,
      );
    });

    test('الفلترة بالتاريخ: قبل البداية كل شيء صفر والميزانية متوازنة', () {
      buildLedger();
      final before = Harness.t.subtract(const Duration(hours: 1));
      final income = IncomeStatement.of(h.db.journalEntries, to: before);
      expect(income.netProfitMinor, 0);
      final bs = BalanceSheet.of(h.db.journalEntries, asOf: before);
      expect(bs.cashMinor, 0);
      expect(bs.ownerCapitalMinor, 0);
      expect(bs.isBalanced, isTrue);
    });
  });
}
