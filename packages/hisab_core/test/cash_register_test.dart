/// اختبارات الصناديق النقدية متعددة العملات — واجهة 2026.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final cashier = UserSession(userId: 'كاشير-1', role: Role.cashier, branchId: 1);
  final accountant = UserSession(userId: 'محاسب-1', role: Role.accountant, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 1000000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      cash.createRegister(
        session: manager,
        id: 'R-USD',
        name: 'صندوق الدولار',
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
    });
  });

  test('تحويل العملات: 150\$ بسعر 14500 → 2,175,000 وحدة مصغرة ل.س', () {
    // 14500 ل.س لكل دولار ⇒ rateMicro = 14500/100 × 1e6 = 14.5 مليار.
    const rate = 14500000000;
    expect(CurrencyExchange.convertMinor(15000, rate), 217500000);
    expect(cash.requireActive('R-SYP').balanceMinor, 1000000);
  });

  test('السعر العكسي دقيق ومستدير لأعلى', () {
    final inverse = CurrencyExchange.inverseRateMicro(14500000000);
    expect(inverse, 69, reason: '1e12 ÷ 1.45e10 = 68.97 → 69');
    // تحويل عكسي: 217,500,000 ل.س → 15,008 وحدة مصغرة دولار (≈ 150.08\$).
    expect(CurrencyExchange.convertMinor(217500000, inverse), 15008);
  });

  test('إنشاء صندوق: المدير فقط — الكاشير مرفوض في طبقة الخدمة', () {
    expect(
      () => db.run('x', (db) => cash.createRegister(
            session: cashier,
            id: 'R-X',
            name: 'صندوق',
            currencyCode: 'SYP',
            branchId: 1,
            warehouseId: 1,
            at: at,
          )),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(db.cashRegisters.containsKey('R-X'), isFalse, reason: 'لا أثر لعملية مرفوضة');
    expect(db.audit.length, 2, reason: 'سطرا إنشاء الصندوقين الاصليين فقط');
  });

  test('إيداع وسحب: رصيد صحيح + قيد متوازن + دفعة مرتبطة بالصندوق', () {
    db.run('ops', (db) {
      cash.deposit(
        session: accountant,
        registerId: 'R-USD',
        amountMinor: 50000,
        memo: 'تعبئة أولية',
        at: at,
      );
      final after = cash.withdraw(
        session: accountant,
        registerId: 'R-USD',
        amountMinor: 20000,
        memo: 'مصروف نثريات',
        at: at,
      );
      expect(after.balanceMinor, 30000);
    });
    expect(db.payments.length, 2);
    expect(db.payments.first.direction, PaymentDirection.incoming);
    expect(db.payments.last.registerId, 'R-USD');
    final tb = TrialBalance.of(db.journalEntries);
    expect(tb.isBalanced, isTrue, reason: 'القيود متوازنة بالبناء');
    expect(db.audit.verify(), isTrue);
  });

  test('double مرفوض فوراً في أي مسار مالي (القاعدة 1)', () {
    // البوابة تُمسك القيم العشرية القادمة من مسارات ديناميكية (JSON/شبكة):
    // في compile-time النوع int يمنع double، وفي runtime المُنشئات والخدمات
    // تستدعي بوابة IntAudit التي ترمي الاستثناء الموثق.
    expect(
      () => IntAudit.requireIntMoney(1.5, name: 'amountMinor'),
      throwsA(isA<DoubleMoneyForbiddenException>()),
    );
    expect(
      () => IntAudit.requirePositive(2.5, name: 'amountMinor'),
      throwsA(isA<DoubleMoneyForbiddenException>()),
    );
    // بوابات المُنشئات تحمي مسارات JSON الديناميكية: أي قيمة عشرية تصل
    // عبر Object? تُرمى فوراً قبل الكتابة (نمط requireIntMoney في PaymentState).
  });

  test('سحب يفوق الرصيد يُرفض ذرّياً بلا أثر', () {
    final auditBefore = db.audit.length;
    expect(
      () => db.run('fail', (db) => cash.withdraw(
            session: accountant,
            registerId: 'R-SYP',
            amountMinor: 999999999,
            memo: 'سحب خيالي',
            at: at,
          )),
      throwsA(isA<InsufficientCashException>()),
    );
    expect(db.audit.length, auditBefore, reason: 'لا سطر تدقيق لعملية فشلت');
    expect(cash.requireActive('R-SYP').balanceMinor, 1000000);
    expect(db.audit.verify(), isTrue);
  });

  test('تحويل بين صندوق ل.س وصندوق \$: خروج ودخول بعملتين وقيدان متوازنان', () {
    db.run('transfer', (db) {
      // تمويل صندوق الليرة أولاً (1,000,000 ل.س إضافية).
      cash.deposit(
        session: accountant,
        registerId: 'R-SYP',
        amountMinor: 100000000,
        memo: 'تمويل للتحويل',
        at: at,
      );
      cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 14500000000,
        at: at,
      );
      // نحول 725,000 ل.س إلى صندوق الدولار بالسعر العكسي.
      final result = cash.transferBetweenRegisters(
        session: manager,
        fromRegisterId: 'R-SYP',
        toRegisterId: 'R-USD',
        amountMinorInFromCurrency: 72500000, // 725,000 ل.س
        rateMicro: CurrencyExchange.inverseRateMicro(14500000000), // ل.س → دولار
        memo: 'تعبئة صندوق الدولار',
        at: at,
      );
      expect(result.amountOutMinor, 72500000);
      expect(result.amountInMinor, 5003,
          reason: '72,500,000 × 69 ÷ 1e6 = 5002.5 → تقريب نصف وحدة أو أكثر لأعلى');
      expect(cash.requireActive('R-SYP').balanceMinor,
          1000000 + 100000000 - 72500000, reason: 'الافتتاحي + التمويل − التحويل');
      expect(cash.requireActive('R-USD').balanceMinor, 5003);
    });
    final transferEntries =
        db.journalEntries.where((e) => e.docType == 'cash-transfer').toList();
    expect(transferEntries.length, 2, reason: 'قيد خروج بعملة المصدر + قيد دخول بعملة الهدف');
    for (final e in transferEntries) {
      expect(e.totalDebitMinor, e.totalCreditMinor);
    }
    expect(TrialBalance.of(db.journalEntries).isBalanced, isTrue);
    expect(db.audit.verify(), isTrue);
  });

  test('تعطيل صندوق برصيد غير صفري مرفوض (لا تُهمل أموال حية)', () {
    expect(
      () => db.run('x', (db) => cash.deactivateRegister(
            session: manager,
            registerId: 'R-SYP',
            reason: 'إغلاق',
            at: at,
          )),
      throwsStateError,
    );
    expect(cash.requireActive('R-SYP').isDeleted, isFalse);
  });
}
