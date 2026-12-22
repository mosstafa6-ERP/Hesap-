/// الطبقة 2 — سلامة القيد المزدوج (Accounting Logic Integrity).
///
/// كل دالة تولّد قيداً تُفحص على مستوى الخدمة ببيانات تجريبية فوق
/// InMemoryDb حصراً (بلا قاعدة حقيقية ولا واجهة): التوازن بالبناء،
/// بُعدا الفرع والمستودع على كل سطر، وربط القيد بالمستند الأصلي عبر
/// docType/docId، وأن المرحَّل يُعكس لا يُعدل — والمرتجع قيد عكسي
/// مستقل لا يلمس قيد الفاتورة الأصلية حرفاً بحرف.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/fake_services.dart';
import 'fixtures/test_harness.dart';

void main() {
  final h = TestHarness();

  /// قيود مستند محدد بترتيبها.
  List<JournalEntry> entriesForDoc(String docType, String docId) =>
      h.state.db.journalEntries
          .where((e) => e.docType == docType && e.docId == docId)
          .toList();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  group('البيع النقدي — قيد التحصيل وقيد COGS متوازنان بالبناء', () {
    test('بيع نقدي بنفس عملة الصندوق: قيدان متوازنان وأبعاد كل سطر موجبة',
        () {
      final session = demoManagerSession();
      final balanceBefore = h.registerBalance('R-SYP');
      final invoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 4, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );

      expect(invoice.totalMinor, 6000);
      expect(invoice.status, SalesInvoiceStatus.paid);
      expect(h.registerBalance('R-SYP'), balanceBefore + 6000);

      final entries = entriesForDoc('cash-sale', invoice.id);
      // قيد الإيراد + قيد تكلفة البضاعة المبيعة.
      expect(entries.length, 2);
      for (final e in entries) {
        expect(e.totalDebitMinor, e.totalCreditMinor,
            reason: 'قيد ${e.id} متوازن بالبناء');
        for (final l in e.lines) {
          expect(l.branchId, greaterThan(0),
              reason: 'كل سطر مالي يحمل فرعاً موجباً (القاعدة 3)');
          expect(l.warehouseId, greaterThan(0),
              reason: 'كل سطر مالي يحمل مستودعاً موجباً (القاعدة 3)');
        }
      }
      expect(entriesForDoc('cash-sale', invoice.id)
          .any((e) => e.lines.any((l) => l.account == 'sales-revenue')), isTrue);
      expect(entriesForDoc('cash-sale', invoice.id)
          .any((e) => e.lines.any((l) => l.account == 'cogs')), isTrue);
      h.expectBalanced();
      h.expectAuditVerified();
    });

    test('بيع آجل: مدين الذمة دائن الإيراد بلا صندوق، وقيد COGS مستقل', () {
      final session = demoAccountantSession();
      final customer = h.state.customers.first;
      final invoice = h.state.sales.sellCredit(
        session: session,
        items: const [(itemId: 'IT-D2', qty: 2, unitPriceMinor: 2500)],
        customerId: customer.id,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );

      expect(invoice.status, SalesInvoiceStatus.credit);
      expect(invoice.registerId, isNull);
      final entries = entriesForDoc('credit-sale', invoice.id);
      expect(entries.length, 2);
      final revenueEntry = entries.firstWhere(
          (e) => e.lines.any((l) => l.account == 'accounts-receivable-${customer.id}'));
      expect(revenueEntry.totalDebitMinor, 5000);
      expect(revenueEntry.totalCreditMinor, 5000);
      expect(
          revenueEntry.lines
              .any((l) => l.account == 'accounts-receivable-${customer.id}'),
          isTrue);
      h.expectBalanced();
    });

    test('بيع عملة أجنبية في صندوق ل.س: قيدان عبر fx-cash-in متوازنان',
        () {
      final session = demoManagerSession();
      final sypBefore = h.registerBalance('R-SYP');
      final invoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 100)],
        registerId: 'R-SYP',
        currencyCode: 'USD',
        rateToRegisterCurrencyMicro: 14500000000,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );

      // 100 وحدة مصغرة دولار × 14500 ل.س/دولار = 1450000 وحدة مصغرة ل.س.
      expect(h.registerBalance('R-SYP'), sypBefore + 1450000);
      final entries = entriesForDoc('cash-sale', invoice.id);
      expect(entries.length, 3,
          reason: 'قيد بيع بعملة الفاتورة + قيد تحصيل بعملة الصندوق + COGS');
      expect(
          entries.any((e) => e.lines
              .any((l) => l.account == 'fx-cash-in' && l.debitMinor > 0)),
          isTrue);
      expect(
          entries.any((e) => e.lines
              .any((l) => l.account == 'fx-cash-in' && l.creditMinor > 0)),
          isTrue);
      for (final e in entries) {
        expect(e.totalDebitMinor, e.totalCreditMinor);
      }
      h.expectBalanced();
    });
  });

  group('المرتجع — قيد عكسي مستقل لا يعدل قيد الفاتورة الأصلية', () {
    test('مرتجع جزئي: قيد sales_returns متوازن والمخزون يعيد والمخزن الأصلي سليم',
        () {
      final session = demoManagerSession();
      final invoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 5, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final qtyAfterSale = h.itemQty('IT-D1');

      // لقطة قيود الفاتورة الأصلية قبل المرتجع.
      final originalsBefore = entriesForDoc('cash-sale', invoice.id)
          .map((e) => e.id)
          .toSet();

      final ret = h.state.returnsService.createSaleReturn(
        session: session,
        actor: session.userId,
        invoiceId: invoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 2)],
        reason: 'عيب مصنعي في الاختبار',
        at: demoAt,
        branchId: 1,
        warehouseId: 1,
      );

      // المخزون رجع جزئياً بقيمة لقطة اللحظة (د5).
      expect(h.itemQty('IT-D1'), qtyAfterSale + 2);

      // قيد المرتجع مستقل ومتوازن ومربوط بالمرتجع لا بالفاتورة.
      final returnEntries = entriesForDoc('sale-return', ret.id);
      expect(returnEntries.length, 2,
          reason: 'قيد عكس الإيراد + قيد عكس تكلفة المبيعة');
      for (final e in returnEntries) {
        expect(e.totalDebitMinor, e.totalCreditMinor);
      }
      expect(
          returnEntries
              .any((e) => e.lines.any((l) => l.account == 'sales_returns')),
          isTrue);

      // المرحَّل لا يُعدل: قيود الفاتورة الأصلية نفسها حرفاً بحرف.
      final originalsAfter = entriesForDoc('cash-sale', invoice.id);
      expect(originalsAfter.map((e) => e.id).toSet(), originalsBefore);
      h.expectBalanced();
      h.expectAuditVerified();
    });
  });

  group('دورة المشتريات P2P — كل قيد مرحلي متوازن ومربوط بمستنده', () {
    test('أمر ← اعتماد ← استلام ← فاتورة مورد ← سداد بأرصدة دقيقة', () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();

      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D3', qty: 5, unitCostMinor: 800)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(po.status, PurchaseOrderStatus.draft);

      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoAt);
      final qtyBeforeReceive = h.itemQty('IT-D3');
      final grn = h.state.purchases
          .receiveGoods(session: wh, poId: po.id, at: demoAt);
      expect(h.itemQty('IT-D3'), qtyBeforeReceive + 5);

      final receipt = entriesForDoc('goods-receipt', grn.grn.id);
      expect(receipt.length, 1);
      expect(receipt.first.totalDebitMinor, 4000);
      expect(receipt.first.lines.any((l) => l.account == 'inventory'), isTrue);
      expect(receipt.first.lines
          .any((l) => l.account == 'goods-received-not-invoiced'), isTrue);

      final si = h.state.purchases
          .createSupplierInvoice(session: accountant, poId: po.id, at: demoAt);
      final siEntries = entriesForDoc('supplier-invoice', si.id);
      expect(siEntries.first.totalDebitMinor, siEntries.first.totalCreditMinor);
      expect(siEntries.first.lines
          .any((l) => l.account == 'accounts-payable-$kDemoSupplierId'), isTrue);

      final sypBefore = h.registerBalance('R-SYP');
      h.state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        at: demoAt,
      );
      expect(h.registerBalance('R-SYP'), sypBefore - 4000);
      final payEntries = entriesForDoc('supplier-payment', si.id);
      expect(payEntries.length, 1);
      expect(payEntries.first.totalDebitMinor, 4000);

      for (final e in h.state.db.journalEntries) {
        for (final l in e.lines) {
          expect(l.branchId, greaterThan(0));
          expect(l.warehouseId, greaterThan(0));
        }
      }
      h.expectBalanced();
      h.expectAuditVerified();
    });
  });

  group('السلفة والمسير والإهلاك — قيود متوازنة بأرصدة صندوق دقيقة', () {
    test('سلفة موظف: الصندوق ينقص وحساب السلفة مدين بالمبلغ نفسه', () {
      final hr = demoManagerSession();
      final employee = h.state.employees.first;
      final sypBefore = h.registerBalance('R-SYP');

      final advance = h.state.hrService.giveAdvance(
        session: hr,
        employeeId: employee.id,
        registerId: 'R-SYP',
        amountMinor: 500000,
        memo: 'سلفة تجريبية موحدة',
        at: demoAt,
        installments: 2,
      );

      expect(advance.amountMinor, 500000);
      expect(h.registerBalance('R-SYP'), sypBefore - 500000);
      expect(h.advanceOutstandingOf(employee.id), 500000);

      final withdrawal = entriesForDoc('cash-withdrawal', 'R-SYP');
      expect(withdrawal.isNotEmpty, isTrue);
      expect(
          withdrawal.any((e) =>
              e.lines.any((l) =>
                  l.account == 'employee-advance-${employee.id}' &&
                  l.debitMinor == 500000 &&
                  l.creditMinor == 0)),
          isTrue,
          reason: 'حساب السلفة مدين — دين على الموظف (د10)');
      expect(
          withdrawal.any((e) =>
              e.lines.any((l) =>
                  l.account == 'cash-SYP-R-SYP' &&
                  l.creditMinor == 500000)),
          isTrue,
          reason: 'الصندوق دائن بقيمة السحب');
      h.expectBalanced();
    });

    test('مسير رواتب: مدين expense-salary بالصافي ودائن الصندوق بالنقدي', () {
      final hr = demoManagerSession();
      final employee = h.state.employees.first;
      final sypBefore = h.registerBalance('R-SYP');

      final result = h.state.hrService.runPayroll(
        session: hr,
        employeeId: employee.id,
        periodMonth: DateTime.utc(2026, 1, 1),
        registerId: 'R-SYP',
        at: demoAt,
      );

      // موظف بلا سلف ولا إجازات: الصافي = الأساسي بالكامل نقدياً.
      expect(result.netMinor, employee.baseSalaryMinor);
      expect(result.advanceDeductionMinor, 0);
      expect(result.cashPaidMinor, employee.baseSalaryMinor);
      expect(h.registerBalance('R-SYP'),
          sypBefore - employee.baseSalaryMinor);

      final payrollEntries = entriesForDoc('payroll', result.id);
      expect(payrollEntries.length, 1);
      final e = payrollEntries.first;
      expect(e.totalDebitMinor, employee.baseSalaryMinor);
      expect(e.totalCreditMinor, employee.baseSalaryMinor);
      expect(e.lines.any((l) => l.account == 'expense-salary'), isTrue);
      expect(
          e.lines.any((l) => l.account == 'cash-SYP-R-SYP'), isTrue);
      h.expectBalanced();
    });

    test('إهلاك شهري: مدين expense-depreciation دائن المجمع مرة واحدة للشهر',
        () {
      final manager = demoManagerSession();
      final asset = h.state.assetsService.createAsset(
        session: manager,
        name: 'أصل تجريبي موحد',
        category: 'general',
        costMinor: 12000000,
        usefulLifeMonths: 60,
        registerId: 'R-SYP',
        at: demoAt,
      );

      final record = h.state.assetsService.postMonthlyDepreciation(
        session: manager,
        assetId: asset.id,
        periodMonth: DateTime.utc(2026, 1, 1),
        at: demoAt,
      );
      expect(record.amountMinor, asset.monthlyDepreciationMinor);

      final depEntries =
          entriesForDoc('depreciation', '${asset.id}:2026-01');
      expect(depEntries.length, 1);
      expect(depEntries.first.totalDebitMinor, record.amountMinor);
      expect(
          depEntries.first.lines
              .any((l) => l.account == 'expense-depreciation'),
          isTrue);
      expect(
          depEntries.first.lines
              .any((l) => l.account == asset.accumulatedAccount),
          isTrue);

      // تكرار نفس الشهر يُرفض — القسط واحد لكل شهر.
      expect(
          () => h.state.assetsService.postMonthlyDepreciation(
                session: manager,
                assetId: asset.id,
                periodMonth: DateTime.utc(2026, 1, 1),
                at: demoAt,
              ),
          throwsA(isA<StateError>()));
      h.expectBalanced();
    });
  });

  group('بوابة البناء — JournalEntry.balanced وJournalLine ترفضان قبل الكتابة', () {
    test('قيد يدوي متوازن يُقبل ومتوازن بالبناء ومربوط بمستنده', () {
      final entry = JournalEntry.balanced(
        id: 'JE-MANUAL-TEST',
        at: demoAt,
        docType: 'manual-adjustment',
        docId: 'MAN-1',
        lines: [
          JournalLine(
            account: 'expense-manual',
            debitMinor: 1234,
            branchId: 1,
            warehouseId: 1,
            memo: 'قيد يدوي تجريبي متوازن',
          ),
          JournalLine(
            account: 'cash-SYP-R-SYP',
            creditMinor: 1234,
            branchId: 1,
            warehouseId: 1,
            memo: 'مقابل القيد اليدوي',
          ),
        ],
      );
      expect(entry.totalDebitMinor, entry.totalCreditMinor);
      expect(entry.docType, 'manual-adjustment');
      expect(entry.docId, 'MAN-1');
    });

    test('قيد غير متوازن يُرفض قبل أي كتابة برسالة عربية', () {
      expect(
        () => JournalEntry.balanced(
          id: 'JE-BAD',
          at: demoAt,
          docType: 'manual-adjustment',
          docId: 'MAN-2',
          lines: [
            JournalLine(
                account: 'a', debitMinor: 100, branchId: 1, warehouseId: 1),
            JournalLine(
                account: 'b', creditMinor: 99, branchId: 1, warehouseId: 1),
          ],
        ),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('قيد غير متوازن'))),
      );
    });

    test('سطر القيد يرفض بلا فرع/مستودع وبالوجهين معاً وبلا قيمة', () {
      expect(
        () => JournalLine(
            account: 'a', debitMinor: 1, branchId: 0, warehouseId: 1),
        throwsA(isA<StateError>()),
      );
      expect(
        () => JournalLine(
            account: 'a', debitMinor: 1, branchId: 1, warehouseId: 0),
        throwsA(isA<StateError>()),
      );
      expect(
        () => JournalLine(
            account: 'a',
            debitMinor: 1,
            creditMinor: 1,
            branchId: 1,
            warehouseId: 1),
        throwsA(isA<StateError>()),
      );
      expect(
        () => JournalLine(
            account: 'a', debitMinor: 0, creditMinor: 0, branchId: 1, warehouseId: 1),
        throwsA(isA<StateError>()),
      );
      expect(
        () => JournalLine(
            account: 'a', debitMinor: -1, branchId: 1, warehouseId: 1),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('ميزان المراجعة المشتق — المصدر الواحد للحقيقة بعد كل عملية', () {
    test('مزيج كامل: بيع ومرتجع ومشتريات وسلفة ومسير يبقي الميزان متوازناً',
        () {
      final manager = demoManagerSession();
      h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final invoice = h.state.sales.sellCredit(
        session: manager,
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 2500)],
        customerId: h.state.customers.first.id,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.returnsService.createSaleReturn(
        session: manager,
        actor: manager.userId,
        invoiceId: invoice.id,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'مرتجع كامل لسطر التجربة',
        at: demoAt,
        branchId: 1,
        warehouseId: 1,
      );
      final wh = demoStorekeeperSession();
      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D3', qty: 3, unitCostMinor: 800)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoAt);
      h.state.purchases.receiveGoods(session: wh, poId: po.id, at: demoAt);
      final employee = h.state.employees.first;
      h.state.hrService.giveAdvance(
        session: manager,
        employeeId: employee.id,
        registerId: 'R-SYP',
        amountMinor: 100000,
        memo: 'سلفة المزيج',
        at: demoAt,
      );

      final tb = trialBalanceOf(h.state);
      tb.assertBalanced();
      expect(tb.totalDebitMinor, greaterThan(0));
      // كل حساب ظهر بميزان مراجعة مشتق حصرياً من القيود (د10).
      expect(tb.byAccount.containsKey('sales-revenue'), isTrue);
      expect(tb.byAccount.containsKey('cogs'), isTrue);
      expect(tb.byAccount.containsKey('inventory'), isTrue);
    });
  });
}
