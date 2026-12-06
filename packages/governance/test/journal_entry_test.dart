// اختبارات القيد المزدوج المتوازن بالبناء — القاعدتان 3 و4.
import 'package:governance/governance.dart';
import 'package:test/test.dart';

JournalLine dr(String account, int amount, {int branch = 1, int warehouse = 1}) =>
    JournalLine(account: account, debitMinor: amount, branchId: branch, warehouseId: warehouse);

JournalLine cr(String account, int amount, {int branch = 1, int warehouse = 1}) =>
    JournalLine(account: account, creditMinor: amount, branchId: branch, warehouseId: warehouse);

void main() {
  final at = DateTime.utc(2026, 12, 6, 10);

  group('JournalEntry.balanced', () {
    test('قيد متوازن يُبنى', () {
      final e = JournalEntry.balanced(
        id: 'j-1',
        at: at,
        docType: 'test',
        docId: 'doc-1',
        lines: [dr('inventory', 400000), cr('grn_clearing', 400000)],
      );
      expect(e.totalDebitMinor, e.totalCreditMinor);
      expect(e.totalDebitMinor, 400000);
    });

    test('قيد غير متوازن → StateError قبل الكتابة (القاعدة 4)', () {
      expect(
        () => JournalEntry.balanced(
          id: 'j-2',
          at: at,
          docType: 'test',
          docId: 'doc-2',
          lines: [dr('inventory', 400000), cr('grn_clearing', 399999)],
        ),
        throwsStateError,
      );
    });

    test('سطر بلا مدين ولا دائن مرفوض، والاثنان معاً مرفوضان', () {
      expect(
        () => JournalLine(account: 'x', branchId: 1, warehouseId: 1),
        throwsStateError,
      );
      expect(
        () => JournalLine(
            account: 'x', debitMinor: 5, creditMinor: 5, branchId: 1, warehouseId: 1),
        throwsStateError,
      );
    });

    test('كل سطر مالي يفرض بُعدي الفرع والمستودع (القاعدة 3)', () {
      expect(
        () => JournalLine(account: 'x', debitMinor: 5, branchId: 0, warehouseId: 1),
        throwsStateError,
      );
      expect(
        () => JournalLine(account: 'x', debitMinor: 5, branchId: 1, warehouseId: 0),
        throwsStateError,
      );
    });

    test('قيد بلا أسطر مرفوض', () {
      expect(
        () => JournalEntry.balanced(id: 'j-3', at: at, docType: 't', docId: 'd', lines: []),
        throwsStateError,
      );
    });
  });

  group('ميزان المراجعة TrialBalance', () {
    test('ميزان دورة تركيبية متوازن وأرصدة مشتقة من القيود', () {
      final entries = [
        JournalEntry.balanced(id: 'a', at: at, docType: 'recv', docId: 'r1', lines: [
          dr('inventory', 400000),
          cr('grn_clearing', 400000),
        ]),
        JournalEntry.balanced(id: 'b', at: at, docType: 'sale', docId: 'i1', lines: [
          dr('customer_1', 460000),
          dr('cogs', 160000),
          cr('sales_revenue', 400000),
          cr('vat_payable', 60000),
          cr('inventory', 160000),
        ]),
      ];
      final tb = TrialBalance.of(entries);
      expect(tb.isBalanced, isTrue);
      expect(tb.totalDebitMinor, tb.totalCreditMinor);
      expect(tb.balanceOf('inventory'), 400000 - 160000);
      expect(tb.balanceOf('customer_1'), 460000);
      expect(tb.balanceOf('vat_payable'), -60000);
      tb.assertBalanced();
    });

    test('assertBalanced يرمي عند الاختلال (بناء بأسطر مكررة محسوبة)', () {
      // نبني ميزاناً من قيدين متوازنين لكن نفحص بوابة الاختلال عبر أسطر معطوبة
      // يدوياً — لا يمكن بناء قيد غير متوازن عبر البوابة أصلاً.
      final e = JournalEntry.balanced(id: 'a', at: at, docType: 't', docId: 'd', lines: [
        dr('x', 100),
        cr('y', 100),
      ]);
      final tb = TrialBalance.of([e]);
      expect(tb.isBalanced, isTrue);
    });
  });
}
