/// اختبارات الوكيل الذكي — أوامر عربية تنفذ عبر طبقة الخدمة بذرّية كاملة.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  late AiAgentService agent;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final cashier = UserSession(userId: 'كاشير-1', role: Role.cashier, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    agent = AiAgentService(db, cash);
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 500000000,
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
      cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 14500000000,
        at: at,
      );
    });
  });

  test('السيناريو المرجعي: «أعط الموزع زياد 150\$» مع تحويل آلي من صندوق الليرة', () {
    // صندوق الدولار فارغ — الوكيل يحوّل آلياً من الليرة بالسعر المعتمد ثم يدفع.
    final result = agent.execute(manager, 'أعط الموزع زياد 150\$');
    expect(result.ok, isTrue, reason: result.message);
    expect(result.intent, 'pay-distributor');
    expect(result.steps.length, greaterThanOrEqualTo(2));

    expect(cash.requireActive('R-USD').balanceMinor, 8,
        reason: 'وصل 15008 (تقريب 217.5م ل.س ÷ 14500) ثم دُفع 15000 — فرق تقريب 8');
    // التغطية: 217,500,000 ل.س خرجت من صندوق الليرة.
    expect(cash.requireActive('R-SYP').balanceMinor, 500000000 - 217500000);
    expect(db.payments.length, greaterThanOrEqualTo(1));
    expect(db.audit.verify(), isTrue);
    expect(
      db.audit.rows.any((r) => r.action == 'ai-paid-distributor' &&
          r.payload['beneficiary'] == 'زياد' &&
          r.payload['amountMinor'] == 15000),
      isTrue,
    );
  });

  test('الكاشير يطلب دفعة من الوكيل → رفض طبقة الخدمة ولا أثر إطلاقاً', () {
    final auditBefore = db.audit.length;
    final result = agent.execute(cashier, 'أعط الموزع زياد 150\$');
    expect(result.ok, isFalse);
    expect(result.intent, 'denied');
    expect(result.message, contains('PermissionDenied'));
    // الذرّية أعادت كل شيء: لا سطر تدقيق ولا تحويل ولا دفعة.
    expect(db.audit.length, auditBefore);
    expect(cash.requireActive('R-SYP').balanceMinor, 500000000);
    expect(cash.requireActive('R-USD').balanceMinor, 0);
    expect(db.payments.isEmpty, isTrue);
    expect(db.audit.verify(), isTrue);
  });

  test('«رصيد الصناديق» تقرير بلا تعديل', () {
    final before = Map<String, int>.of({
      for (final r in db.cashRegisters.values) r.id: r.balanceMinor,
    });
    final result = agent.execute(manager, 'رصيد الصناديق');
    expect(result.ok, isTrue);
    expect(result.intent, 'balances');
    expect(result.message, contains('صندوق الليرة'));
    expect(result.message, contains('صندوق الدولار'));
    for (final entry in before.entries) {
      expect(cash.requireActive(entry.key).balanceMinor, entry.value,
          reason: 'قراءة لا تعديل');
    }
  });

  test('أمر غير مفهوم لا ينفّذ شيئاً ولا يلمس الصناديق', () {
    final result = agent.execute(manager, 'اطبع تقرير الموظفين الشهري');
    expect(result.ok, isFalse);
    expect(result.intent, 'unknown');
    expect(result.message, contains('غير مفهوم'), reason: 'نص بلا تشكيل لمتانة المقارنة');
    expect(cash.requireActive('R-SYP').balanceMinor, 500000000);
    expect(cash.requireActive('R-USD').balanceMinor, 0);
  });

  test('أمر التحويل المباشر: «حوّل 725000 ل.س من صندوق الليرة إلى صندوق الدولار»', () {
    final result = agent.execute(manager, 'حوّل 725000 ل.س من صندوق الليرة إلى صندوق الدولار');
    expect(result.ok, isTrue, reason: result.message);
    expect(result.intent, 'transfer-registers');
    // roundHalfUpDiv(72,500,000 × 69, 1e6) = 5003 وحدة مصغرة دولار.
    expect(cash.requireActive('R-USD').balanceMinor, 5003);
    expect(cash.requireActive('R-SYP').balanceMinor, 500000000 - 72500000);
    expect(db.audit.verify(), isTrue);
  });

  test('تحليل المبالغ بلا double: كسور منزلتين تُقبل وثلاث مرفوضة', () {
    final result = agent.execute(manager, 'ادفع للموزع سليم 150.5\$');
    expect(result.ok, isTrue, reason: result.message);
    // 150.5\$ = 15050 وحدة مصغرة: التغطية 218,225,000 ل.س → 15,058 وحدة مصغرة دولار.
    expect(cash.requireActive('R-USD').balanceMinor, 8,
        reason: '15,058 وصلت − 15,050 دُفعت = 8');
    expect(cash.requireActive('R-SYP').balanceMinor, 500000000 - 218225000);
    final rejected = agent.execute(manager, 'ادفع للموزع سليم 150.254\$');
    expect(rejected.ok, isFalse,
        reason: 'أقصى دقة منزلتان عشريتان — القاعدة 1');
    expect(cash.requireActive('R-SYP').balanceMinor, 500000000 - 218225000,
        reason: 'لا أثر للأمر المرفوض');
  });

  test('حصيلة الفشل الذرّي: دفع يفوق كل الأرصدة يترك المستودع كما كان', () {
    final result = agent.execute(manager, 'أعط الموزع فارس 999999\$');
    expect(result.ok, isFalse);
    expect(cash.requireActive('R-SYP').balanceMinor, 500000000);
    expect(cash.requireActive('R-USD').balanceMinor, 0);
    expect(db.audit.verify(), isTrue);
  });
}
