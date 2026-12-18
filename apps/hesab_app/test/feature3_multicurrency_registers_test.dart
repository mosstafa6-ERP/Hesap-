/// الميزة 3 — محرك العملات والصناديق النقدية: صندوق ل.س وصندوق \$،
/// تحويل بين العملتين بالسعر المعتمد بتقريب نصف وحدة لأعلى، وفواتير
/// بحقول currencyCode وexchangeRateMicro.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  group('الميزة 3 — الصناديق متعددة العملات ومحرك التحويل', () {
    test('إنشاء صندوقي ل.س ودولار بأرصدة مستقلة في فرع واحد', () {
      final h = Harness()..seedRegisters();
      final syp = h.db.cashRegisters['R-SYP']!;
      final usd = h.db.cashRegisters['R-USD']!;
      expect(syp.currencyCode, 'SYP');
      expect(usd.currencyCode, 'USD');
      expect(syp.balanceMinor, 500000000);
      expect(usd.balanceMinor, 200000);
      expect(h.cash.activeRegisters(branchId: 1).length, 2);
    });

    test('محرك التحويل: 150\$ ⇐ 2175000 ل.س بالضبط (int حصراً)', () {
      // السعر المعتمد: 14500 ل.س لكل دولار ⇒ ميكرو = 14500000000.
      const usdToSypMicro = 14500000000;
      expect(
        CurrencyExchange.convertMinor(15000, usdToSypMicro),
        217500000,
      );
      // السعر العكسي بتقريب نصف وحدة أو أكثر لأعلى: 1e12 ÷ 14500000000 → 69.
      expect(CurrencyExchange.inverseRateMicro(usdToSypMicro), 69);
      expect(
        CurrencyExchange.convertMinor(217500000, 69),
        15008, // 15007.5 → 15008 (نصف وحدة أو أكثر لأعلى — القرار د2)
      );
    });

    test('تحويل بين الصندوقين بالسعر المعتمد: قيدان متوازنان وأرصدة دقيقة', () {
      final h = Harness()..seedRegisters();
      final journalsBefore = h.db.journalEntries.length;
      const usdToSypMicro = 14500000000;

      final result = h.db.run('fx', (_) => h.cash.transferBetweenRegisters(
            session: h.manager,
            fromRegisterId: 'R-SYP',
            toRegisterId: 'R-USD',
            amountMinorInFromCurrency: 217500000, // 2,175,000 ل.س
            rateMicro: CurrencyExchange.inverseRateMicro(usdToSypMicro),
            memo: 'تجديد رصيد الدولار',
            at: Harness.t,
          ));

      expect(result.amountOutMinor, 217500000);
      expect(result.amountInMinor, 15008);
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor, 500000000 - 217500000);
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000 + 15008);
      // قيدا التحويل (خروج بعملة الليرة + دخول بعملة الدولار).
      expect(h.db.journalEntries.length, journalsBefore + 2);
      expect(h.db.audit.rows.last.action, 'cash-transfer');
      expect(h.db.audit.verify(), isTrue);
    });

    test('سحب يفوق الرصيد يرفض قبل أي كتابة', () {
      final h = Harness()..seedRegisters();
      final auditLen = h.db.audit.length;
      expect(
        () => h.db.run('wd', (_) => h.cash.withdraw(
              session: h.accountant,
              registerId: 'R-USD',
              amountMinor: 200001,
              memo: 'سحب مرفوض',
              at: Harness.t,
            )),
        throwsA(isA<InsufficientCashException>()),
      );
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000);
      expect(h.db.audit.length, auditLen);
    });

    test('بيع بفاتورة دولار يوثق currencyCode وexchangeRateMicro ويُحصَّل بصندوق الدولار', () {
      final h = Harness()..seedRegisters();
      const usdToSypMicro = 14500000000;
      final invoice = h.db.run('sale-usd', (_) => h.sales.sellCash(
            session: h.cashier,
            items: const [
              (itemId: 'IT-1', qty: 1, unitPriceMinor: 2000), // 20\$
            ],
            registerId: 'R-USD',
            currencyCode: 'USD',
            exchangeRateMicro: usdToSypMicro,
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));

      expect(invoice.currencyCode, 'USD');
      expect(invoice.exchangeRateMicro, usdToSypMicro);
      expect(invoice.registerId, 'R-USD');
      expect(invoice.totalMinor, 2000);
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000 + 2000);
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor, 500000000);
      // نفس العملة ⇒ قيدا البيع المتوازنان (التحصيل/الإيراد + تكلفة المبيعة T11).
      expect(
        h.db.journalEntries.where((j) => j.docId == invoice.id).length,
        2,
      );
      expect(h.db.audit.verify(), isTrue);
    });

    test('بيع بفاتورة ل.س يُحصَّل بصندوق الدولار: قيدان متوازنان عبر fx', () {
      final h = Harness()..seedRegisters();
      final journalsBefore = h.db.journalEntries.length;
      // فاتورة 1450000 ل.س (= 100\$) تُحصَّل في صندوق الدولار بالسعر العكسي 69.
      final invoice = h.db.run('sale-cross', (_) => h.sales.sellCash(
            session: h.cashier,
            items: const [
              (itemId: 'IT-1', qty: 1, unitPriceMinor: 145000000),
            ],
            registerId: 'R-USD',
            currencyCode: 'SYP',
            exchangeRateMicro: 1000000,
            rateToRegisterCurrencyMicro:
                CurrencyExchange.inverseRateMicro(14500000000),
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));

      expect(invoice.currencyCode, 'SYP');
      expect(invoice.totalMinor, 145000000);
      // التحصيل بعد التحويل: 145000000 × 69 ÷ 1e6 = 10005 (تقريب لأعلى).
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000 + 10005);
      // قيدا البيع: قيد الفاتورة بعملة الليرة + قيد التحصيل بعملة الصندوق.
      expect(
        h.db.journalEntries
            .where((j) => j.docId == invoice.id)
            .length,
        3,
      );
      expect(h.db.journalEntries.length, journalsBefore + 3);
      expect(h.db.audit.verify(), isTrue);
    });

    test('الكاشير محجوب من إدارة الصناديق والرفض بلا أي أثر', () {
      final h = Harness()..seedRegisters();
      final auditLen = h.db.audit.length;
      expect(
        () => h.db.run('rbac', (_) => h.cash.createRegister(
              session: h.cashier,
              id: 'R-3',
              name: 'صندوق مرفوض',
              currencyCode: 'EUR',
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
            )),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(h.db.cashRegisters.containsKey('R-3'), isFalse);
      expect(h.db.audit.length, auditLen);
    });

    test('تعطيل صندوق رصيده غير صفري مرفوض — لا تُهمل أموال حية', () {
      final h = Harness()..seedRegisters();
      expect(
        () => h.db.run('deact', (_) => h.cash.deactivateRegister(
              session: h.manager,
              registerId: 'R-USD',
              reason: 'إغلاق تجريبي',
              at: Harness.t,
            )),
        throwsA(isA<StateError>()),
      );
      expect(h.db.cashRegisters['R-USD']!.isDeleted, isFalse);
    });
  });
}
