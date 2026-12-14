/// الميزة 5 — الوكيل الذكي: أوامر عربية تُفك وتُنفَّذ عبر طبقة الخدمة
/// (تحويل آلي بين الصناديق عند نقص الرصيد، تقارير، أوامر مجهولة تُرفض).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  group('الميزة 5 — الوكيل الذكي (الوكيل المالي بالأوامر العربية)', () {
    test('«أعط الموزع زياد 150\$» يدفع من صندوق الدولار عند كفاية الرصيد', () {
      final h = Harness()..seedRegisters(usdOpeningMinor: 200000); // 2000$
      final sypBefore = h.db.cashRegisters['R-SYP']!.balanceMinor;

      final r = h.agent.execute(h.manager, 'أعط الموزع زياد 150\$');

      expect(r.ok, isTrue);
      expect(r.intent, 'pay-distributor');
      expect(r.message, contains('زياد'));
      // خرجت 150$ = 15000 وحدة مصغرة من صندوق الدولار حصراً.
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000 - 15000);
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor, sypBefore);
      final paid = h.db.audit.rows
          .lastWhere((row) => row.action == 'ai-paid-distributor');
      expect(paid.payload['beneficiary'], 'زياد');
      expect(paid.payload['amountMinor'], 15000);
      expect(paid.payload['currencyCode'], 'USD');
      expect(paid.payload['autoConvertedFrom'], isFalse);
      expect(h.db.audit.verify(), isTrue);
    });

    test('نقص رصيد الدولار ⇒ تحويل آلي من صندوق الليرة بالسعر المعتمد ثم الدفع',
        () {
      final h = Harness()..seedRegisters(usdOpeningMinor: 5000); // 50$ فقط
      final r = h.agent.execute(h.manager, 'أعط الموزع زياد 150\$');

      expect(r.ok, isTrue);
      expect(r.intent, 'pay-distributor');
      expect(r.steps.join(' | '), contains('حوّل آلياً'));
      // التغطية المطلوبة: 15000 م.د × 14500 = 217500000 م.ل من صندوق الليرة.
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor,
          500000000 - 217500000);
      // الدولار: 5000 + 15008 (التحويل بتقريب نصف وحدة لأعلى) − 15000.
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 5008);
      final paid = h.db.audit.rows
          .lastWhere((row) => row.action == 'ai-paid-distributor');
      expect(paid.payload['autoConvertedFrom'], isTrue);
      expect(h.db.audit.verify(), isTrue);
    });

    test('تحليل المبالغ نصي بحت: «150.25\$» ⇒ 15025 وحدة مصغرة بلا double', () {
      final h = Harness()..seedRegisters();
      final r = h.agent.execute(h.manager, 'أعط الموزع زياد 150.25\$');
      expect(r.ok, isTrue);
      final paid = h.db.audit.rows
          .lastWhere((row) => row.action == 'ai-paid-distributor');
      expect(paid.payload['amountMinor'], 15025);
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000 - 15025);
    });

    test('أمر تحويل بين الصندوقين عبر الوكيل ينفذ بنفس السعر المعتمد', () {
      final h = Harness()..seedRegisters();
      final r = h.agent.execute(
        h.manager,
        'حوّل 100000 ل.س من صندوق الليرة إلى صندوق الدولار',
      );
      expect(r.ok, isTrue);
      expect(r.intent, 'transfer-registers');
      // «100000» ⇒ 10000000 وحدة مصغرة ل.س، والسعر العكسي 69 ميكرو ⇒ 690 م.د.
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor, 500000000 - 10000000);
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000 + 690);
    });

    test('أمر غير مفهوم لا يُنفَّذ: لا دفعات ولا قيود ولا حركة أرصدة', () {
      final h = Harness()..seedRegisters();
      final usdBefore = h.db.cashRegisters['R-USD']!.balanceMinor;
      final sypBefore = h.db.cashRegisters['R-SYP']!.balanceMinor;
      final paymentsBefore = h.db.payments.length;
      final journalsBefore = h.db.journalEntries.length;

      final r = h.agent.execute(h.manager, 'اهدم كل شيء واحرق السجلات');

      expect(r.ok, isFalse);
      expect(r.intent, 'unknown');
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, usdBefore);
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor, sypBefore);
      expect(h.db.payments.length, paymentsBefore);
      expect(h.db.journalEntries.length, journalsBefore);
    });

    test('الأمر الفارغ يعيد intent=empty مع مثال الاستخدام', () {
      final h = Harness()..seedRegisters();
      final r = h.agent.execute(h.manager, '   ');
      expect(r.ok, isFalse);
      expect(r.intent, 'empty');
      expect(r.message, contains('أعط الموزع'));
    });

    test('أمر الكاشير يُرفض في طبقة الخدمة والذرّية تعيد كل شيء', () {
      final h = Harness()..seedRegisters();
      final r = h.agent.execute(h.cashier, 'أعط الموزع زياد 150\$');
      expect(r.ok, isFalse);
      expect(r.intent, 'denied');
      // لا رصيد تحرك ولا سطر تدقيق متروك (ROLLBACK-RESTORE).
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000);
      expect(h.db.audit.rows
          .where((row) => row.action == 'payment-outgoing'), isEmpty);
      expect(h.db.audit.verify(), isTrue);
    });

    test('تقرير أرصدة الصناديق نصي منظّم بلا أي تعديل', () {
      final h = Harness()..seedRegisters();
      final r = h.agent.execute(h.manager, 'رصيد الصناديق');
      expect(r.ok, isTrue);
      expect(r.intent, 'balances');
      expect(r.message, contains('صندوق الليرة'));
      expect(r.message, contains('صندوق الدولار'));
      expect(h.db.audit.rows.last.action, 'ai-command');
    });

    test('اعتماد سعر الصرف بأمر نصي يُسجل ويُستعمل في التحويل التالي', () {
      final h = Harness()..seedRegisters();
      final r = h.agent.execute(h.manager, 'اعتمد سعر الصرف 15000');
      expect(r.ok, isTrue);
      expect(r.intent, 'set-rate');
      // «15000» ⇒ 1500000 م.ل، والسعر بالميكرو = 1500000 × 10000 = 1.5e10.
      expect(h.cash.exchangeRateMicro('USD', 'SYP'), 15000000000);
      // أمر تحويل تالٍ يترجم بالسعر الجديد:
      // السعر العكسي = roundHalfUpDiv(1e12, 1.5e10) = 67،
      // «150000 ل.س» ⇒ 15000000 م.ل × 67 ÷ 1e6 = 1005 م.د بالضبط.
      final r2 = h.agent.execute(
        h.manager,
        'حوّل 150000 ل.س من صندوق الليرة إلى صندوق الدولار',
      );
      expect(r2.ok, isTrue);
      expect(h.db.cashRegisters['R-USD']!.balanceMinor, 200000 + 1005);
    });
  });
}
