/// الميزة 10 — كشف الصندوق وفارق العملة المحقق (بطاقة T12).
///
/// كشف حركة الصندوق من القيود حصراً، وفارق التحصيل بين السعر المطبَّق
/// والمعتمد، وأرصدة الصناديق بالعملة مع التحويل إلى الأساس.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('كشف الصندوق من القيود: افتتاحي + إيداع + تحويل + بيع نقدي بإغلاق منسجم', () {
    final h = Harness()..seedRegisters();
    h.db.run('ops', (db) {
      h.cash.deposit(
        session: h.manager,
        registerId: 'R-SYP',
        amountMinor: 100000,
        memo: 'إيداع تكميلي',
        at: Harness.t,
      );
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      h.cash.transferBetweenRegisters(
        session: h.manager,
        fromRegisterId: 'R-SYP',
        toRegisterId: 'R-USD',
        amountMinorInFromCurrency: 29000000,
        rateMicro: 14500000000,
        memo: 'سحب دولارات',
        at: Harness.t,
      );
    });

    final st = h.db.run('stmt', (_) {
      final svc = CashStatementService(h.db, h.cash);
      return svc.statementOf('R-SYP');
    });

    // الرصيد الافتتاحي قبل الأسطر = صفر لأن النطاق كامل والافتتاحي سطر قيد.
    expect(st.openingMinor, 0);
    // الإغلاق منسجم مع رصيد الصندوق الفعلي.
    expect(st.closingMinor, h.db.cashRegisters['R-SYP']!.balanceMinor);
    // الأسطر: افتتاحي + إيداع + تحصيل بيع + خروج تحويل (مدين حصراً للداخل).
    final deposits = st.rows.where((r) => r.docType == 'cash-deposit').length;
    expect(deposits, 1);
    final transfers = st.rows.where((r) => r.docType == 'cash-transfer').length;
    expect(transfers, 1);
    final sales = st.rows.where((r) => r.docType == 'cash-sale').length;
    expect(sales, 1);
    // آخر رصيد جاري = الإغلاق.
    expect(st.rows.last.runningMinor, st.closingMinor);
    // سطر التحويل خارج (دائن) بمقدار التحويل.
    final trRow = st.rows.firstWhere((r) => r.docType == 'cash-transfer');
    expect(trRow.creditMinor, 29000000);
    expect(trRow.debitMinor, 0);
  });

  test('نطاق زمني: الرصيد الافتتاحي قبل البداية يُحمل كسطر افتتاحي صحيح', () {
    final h = Harness()..seedRegisters();
    h.db.run('ops', (db) {
      h.cash.deposit(
        session: h.manager,
        registerId: 'R-SYP',
        amountMinor: 250000,
        memo: 'إيداع',
        at: Harness.t,
      );
    });
    final after = Harness.t.add(const Duration(hours: 1));
    final st = h.db.run('stmt-window', (_) {
      final svc = CashStatementService(h.db, h.cash);
      return svc.statementOf('R-SYP', from: after);
    });
    // الرصيد قبل النطاق = الافتتاحي + الإيداع.
    expect(st.openingMinor, 500000000 + 250000);
    expect(st.rows, isEmpty);
    expect(st.closingMinor, st.openingMinor);
  });

  test('فارق العملة المحقق: صفر بالسعر المعتمد وقيمة بمرور سعر مطبَّق مغاير', () {
    final h = Harness()..seedRegisters(usdOpeningMinor: 0);
    // اعتماد السعر العكسي رسمياً: 1 ل.س مصغرة ≈ 69 وحدة دولار مصغرة (رُقّ للأعلى).
    h.db.run('fx-inverse', (db) {
      h.cash.setExchangeRate(
        session: h.manager,
        fromCurrency: 'SYP',
        toCurrency: 'USD',
        rateMicro: 69,
        at: Harness.t,
      );
    });
    // بيع بعملة الفاتورة SYP إلى صندوق الدولار بالسعر المعتمد → فارق صفر.
    h.db.run('official', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1450000)],
        registerId: 'R-USD',
        currencyCode: 'SYP',
        rateToRegisterCurrencyMicro: 69,
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    expect(
      h.db.run('diff0', (_) {
        final svc = CashStatementService(h.db, h.cash);
        return svc.totalRealizedFxDifference(registerId: 'R-USD');
      }),
      0,
    );

    // بيع آخر بسعر مطبَّق مغاير (68 بدل 69) → خسارة محققة.
    h.db.run('deviated', (db) {
      h.sales.sellCash(
        session: h.cashier,
        items: [(itemId: 'IT-1', qty: 10, unitPriceMinor: 1450000)],
        registerId: 'R-USD',
        currencyCode: 'SYP',
        rateToRegisterCurrencyMicro: 68,
        branchId: 1,
        warehouseId: 1,
        at: Harness.t.add(const Duration(minutes: 5)),
      );
    });
    // الفاتورة 14500000 ل.س مصغرة بالمعتمد 69 → 1001 وحدة دولار مصغرة؛
    // بالمطبَّق 68 → 986 وحدة — الفارق المحقق = ‑15 (خسارة).
    final diffs = h.db.run('diffs', (_) {
      final svc = CashStatementService(h.db, h.cash);
      return svc.realizedFxDifferences(registerId: 'R-USD');
    });
    expect(diffs.length, 2);
    expect(diffs.first.diffMinor, 0);
    final deviated = diffs.last;
    expect(deviated.expectedMinor, 1001);
    expect(deviated.actualMinor, 986);
    expect(deviated.diffMinor, -15);
    expect(
      h.db.run('total', (_) {
        final svc = CashStatementService(h.db, h.cash);
        return svc.totalRealizedFxDifference(registerId: 'R-USD');
      }),
      -15,
    );
  });

  test('أرصدة الصناديق بالعملة: تحويل الأساس والرفض عند غياب سعر معتمد', () {
    final h = Harness()..seedRegisters(usdOpeningMinor: 200000);
    // بعملة الأساس SYP: صندوق الليرة كما هو، وصندوق الدولار يتحوّل بالمعتمد.
    final rows = h.db.run('balances', (_) {
      final svc = CashStatementService(h.db, h.cash);
      return svc.balancesByCurrency(baseCurrencyCode: 'SYP');
    });
    expect(rows.length, 2);
    final syp = rows.firstWhere((r) => r.currencyCode == 'SYP');
    expect(syp.isBaseCurrency, isTrue);
    expect(syp.convertedToBaseMinor, syp.balanceMinor);
    final usd = rows.firstWhere((r) => r.currencyCode == 'USD');
    expect(usd.convertedToBaseMinor, 200000 * 14500);

    expect(
      h.db.run('total-base', (_) {
        final svc = CashStatementService(h.db, h.cash);
        return svc.totalCashInBaseCurrency(baseCurrencyCode: 'SYP');
      }),
      500000000 + 200000 * 14500,
    );

    // صندوق بعملة ثالثة بلا سعر معتمد يمنع التجميع برسالة عربية.
    h.db.run('third', (db) {
      h.cash.createRegister(
        session: h.manager,
        id: 'R-EUR',
        name: 'صندوق اليورو',
        currencyCode: 'EUR',
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
    });
    expect(
      () => h.db.run('blocked', (_) {
        final svc = CashStatementService(h.db, h.cash);
        return svc.totalCashInBaseCurrency(baseCurrencyCode: 'SYP');
      }),
      throwsA(isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('EUR→SYP'),
      )),
    );
  });

  test('الرفض الصارم: صندوق غير موجود واكتشاف أي انفصام بين الكشف والرصيد', () {
    final h = Harness()..seedRegisters();
    expect(
      () => h.db.run('unknown', (_) {
        final svc = CashStatementService(h.db, h.cash);
        return svc.statementOf('R-NOPE');
      }),
      throwsA(isA<UnknownCashRegisterException>()),
    );
    // كشف بنطاق مغلق: الإغلاق يساوي مجموع الأسطر داخل النطاق زائد الافتتاحي.
    final before = Harness.t.subtract(const Duration(hours: 1));
    final after = Harness.t.add(const Duration(hours: 1));
    final st = h.db.run('range', (_) {
      final svc = CashStatementService(h.db, h.cash);
      return svc.statementOf('R-SYP', from: before, to: after);
    });
    expect(st.closingMinor, 500000000);
  });
}
