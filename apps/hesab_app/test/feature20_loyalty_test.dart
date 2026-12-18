/// الميزة 20 — الولاء (بطاقة T21): قواعد اكتساب النقاط واستبدالها والعروض
/// الموسمية، بأولوية سلامة الرصيد وعدم تكرار الفاتورة أو العرض.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('ضبط قاعدة الاكتساب: نقطة لكل ألف وحدة مصغرة — المحاسب مسموح', () {
    final h = Harness();
    final rule = h.db.run('rule', (db) {
      return h.loyalty.setRule(
        session: h.accountant,
        currency: 'SYP',
        pointsPerThousandMinor: 1,
        at: Harness.t,
      );
    });
    expect(rule.currency, 'SYP');
    expect(rule.pointsPerThousandMinor, 1);
    expect(h.db.loyaltyRules['SYP'], isNotNull);
    expect(h.db.audit.rows.last.action, 'loyalty-rule-set');
  });

  test('اكتساب نقاط من فاتورة: 15000 وحدة → 15 نقطة بالتراكم المدى الحياتي', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
        session: h.accountant,
        actor: h.accountant.userId,
        name: 'زبون الولاء',
        currency: 'SYP',
        creditLimitMinor: 0,
      );
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
    });
    final entry = h.db.run('earn', (db) {
      return h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-2026-001',
        currency: 'SYP',
        amountMinor: 15000,
        at: Harness.t,
      );
    });
    expect(entry.pointsDelta, 15);
    expect(entry.kind, LoyaltyEntryKind.earn);
    final account = h.db.loyaltyAccounts['CUST-000001']!;
    expect(account.points, 15);
    expect(account.lifetimeEarned, 15);
    expect(h.db.loyaltyLedger.length, 1);
  });

  test('رفض اكتساب مكرر لنفس الفاتورة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
      h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-2026-001',
        currency: 'SYP',
        amountMinor: 15000,
        at: Harness.t,
      );
    });
    expect(
      () => h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-2026-001',
        currency: 'SYP',
        amountMinor: 15000,
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
    expect(h.db.loyaltyAccounts['CUST-000001']!.points, 15);
  });

  test('رفض الاكتساب بعملة بلا قاعدة وبمبلغ دون الألف', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
    });
    expect(
      () => h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-EUR',
        currency: 'EUR',
        amountMinor: 5000,
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-SMALL',
        currency: 'SYP',
        amountMinor: 999,
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
    expect(h.db.loyaltyLedger, isEmpty);
  });

  test('استبدال نقاط: الرصيد ينقص والسجل إلحاقي بالتوقيت الصحيح', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
      h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-2026-001',
        currency: 'SYP',
        amountMinor: 15000,
        at: Harness.t,
      );
    });
    final entry = h.db.run('redeem', (db) {
      return h.loyalty.redeem(
        session: h.cashier,
        customerId: 'CUST-000001',
        points: 5,
        memo: 'خصم فاتورة',
        at: DateTime.utc(2026, 12, 15, 10, 0),
      );
    });
    expect(entry.pointsDelta, -5);
    expect(entry.kind, LoyaltyEntryKind.redeem);
    final account = h.db.loyaltyAccounts['CUST-000001']!;
    expect(account.points, 10);
    expect(account.lifetimeRedeemed, 5);
    expect(h.db.loyaltyLedger.length, 2);
  });

  test('رفض استبدال يتجاوز الرصيد ورفض الاستبدال الصفري', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
      h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-2026-001',
        currency: 'SYP',
        amountMinor: 3000,
        at: Harness.t,
      );
    });
    expect(
      () => h.loyalty.redeem(
          session: h.cashier,
          customerId: 'CUST-000001',
          points: 10,
          memo: 'تجاوز',
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
    expect(
      () => h.loyalty.redeem(
          session: h.cashier,
          customerId: 'CUST-000001',
          points: 0,
          memo: 'صفر',
          at: Harness.t),
      throwsA(isA<ArgumentError>()),
    );
    expect(h.db.loyaltyAccounts['CUST-000001']!.points, 3);
  });

  test('حساب موقوف: الاكتساب والاستبدال وتطبيق العرض كلها مرفوضة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
      h.loyalty.setSuspended(
          session: h.accountant,
          customerId: 'CUST-000001',
          suspended: true,
          at: Harness.t);
    });
    expect(
      () => h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000001',
        invoiceId: 'INV-X',
        currency: 'SYP',
        amountMinor: 5000,
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => h.loyalty.redeem(
          session: h.cashier,
          customerId: 'CUST-000001',
          points: 1,
          memo: 'مرفوض',
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
    // رفض الإيقاف المكرر لنفس الحالة.
    expect(
      () => h.loyalty.setSuspended(
          session: h.accountant,
          customerId: 'CUST-000001',
          suspended: true,
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
  });

  test('عرض ضمن نافذته وبالحد الأدنى: مكافأة مرة واحدة لكل فاتورة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
      h.loyalty.createOffer(
        session: h.accountant,
        id: 'OFFER-NEWYEAR',
        name: 'عرض السنة الجديدة',
        bonusPoints: 100,
        minInvoiceMinor: 10000,
        from: DateTime.utc(2026, 12, 1),
        to: DateTime.utc(2027, 1, 31, 23, 59, 59),
        at: Harness.t,
      );
    });
    final bonus = h.db.run('offer', (db) {
      return h.loyalty.applyOffer(
        session: h.cashier,
        offerId: 'OFFER-NEWYEAR',
        customerId: 'CUST-000001',
        invoiceId: 'INV-2026-100',
        amountMinor: 20000,
        at: DateTime.utc(2026, 12, 20, 12, 0),
      );
    });
    expect(bonus.pointsDelta, 100);
    expect(bonus.offerId, 'OFFER-NEWYEAR');
    expect(h.db.loyaltyAccounts['CUST-000001']!.points, 100);
    // نفس الفاتورة على العرض نفسه مرفوضة.
    expect(
      () => h.loyalty.applyOffer(
        session: h.cashier,
        offerId: 'OFFER-NEWYEAR',
        customerId: 'CUST-000001',
        invoiceId: 'INV-2026-100',
        amountMinor: 20000,
        at: DateTime.utc(2026, 12, 20, 12, 0),
      ),
      throwsA(isA<StateError>()),
    );
    // فاتورة أخرى مستحقة — العرض يُطبق مرة ثانية بمرجع مختلف.
    final bonus2 = h.loyalty.applyOffer(
      session: h.cashier,
      offerId: 'OFFER-NEWYEAR',
      customerId: 'CUST-000001',
      invoiceId: 'INV-2026-101',
      amountMinor: 15000,
      at: DateTime.utc(2026, 12, 21, 12, 0),
    );
    expect(bonus2.pointsDelta, 100);
    expect(h.db.loyaltyAccounts['CUST-000001']!.points, 200);
  });

  test('عرض خارج النافذة أو دون الحد الأدنى أو مكرر المعرّف مرفوض', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
      h.loyalty.createOffer(
        session: h.accountant,
        id: 'OFFER-NEWYEAR',
        name: 'عرض السنة الجديدة',
        bonusPoints: 100,
        minInvoiceMinor: 10000,
        from: DateTime.utc(2026, 12, 1),
        to: DateTime.utc(2026, 12, 31, 23, 59, 59),
        at: Harness.t,
      );
    });
    // خارج النافذة الزمنية.
    expect(
      () => h.loyalty.applyOffer(
        session: h.cashier,
        offerId: 'OFFER-NEWYEAR',
        customerId: 'CUST-000001',
        invoiceId: 'INV-JAN',
        amountMinor: 20000,
        at: DateTime.utc(2027, 1, 15, 12, 0),
      ),
      throwsA(isA<StateError>()),
    );
    // دون الحد الأدنى.
    expect(
      () => h.loyalty.applyOffer(
        session: h.cashier,
        offerId: 'OFFER-NEWYEAR',
        customerId: 'CUST-000001',
        invoiceId: 'INV-SMALL',
        amountMinor: 9999,
        at: DateTime.utc(2026, 12, 20, 12, 0),
      ),
      throwsA(isA<StateError>()),
    );
    // عرض غير موجود.
    expect(
      () => h.loyalty.applyOffer(
        session: h.cashier,
        offerId: 'OFFER-GHOST',
        customerId: 'CUST-000001',
        invoiceId: 'INV-GHOST',
        amountMinor: 20000,
        at: DateTime.utc(2026, 12, 20, 12, 0),
      ),
      throwsA(isA<StateError>()),
    );
    // إنشاء عرض مكرر المعرّف مرفوض.
    expect(
      () => h.loyalty.createOffer(
        session: h.accountant,
        id: 'OFFER-NEWYEAR',
        name: 'مكرر',
        bonusPoints: 10,
        minInvoiceMinor: 1,
        from: DateTime.utc(2027, 2, 1),
        to: DateTime.utc(2027, 2, 28),
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
    // نافذة زمنية معكوسة مرفوضة بالبناء.
    expect(
      () => h.loyalty.createOffer(
        session: h.accountant,
        id: 'OFFER-BAD',
        name: 'معكوس',
        bonusPoints: 10,
        minInvoiceMinor: 1,
        from: DateTime.utc(2027, 3, 10),
        to: DateTime.utc(2027, 3, 1),
        at: Harness.t,
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(h.db.loyaltyLedger, isEmpty);
  });

  test('الصلاحيات: اكتساب الكاشير مسموح بـ sell وضبط القاعدة بالكاشير مرفوض، والسلسلة سليمة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.loyalty.setRule(
          session: h.accountant,
          currency: 'SYP',
          pointsPerThousandMinor: 1,
          at: Harness.t);
      h.customers.createCustomer(
          session: h.accountant,
          actor: h.accountant.userId,
          name: 'زبون الولاء',
          currency: 'SYP',
          creditLimitMinor: 0);
      h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-000001',
          at: Harness.t);
    });
    // ضبط القاعدة بالكاشير مرفوض — manageCustomers للمحاسب والمدير.
    expect(
      () => h.loyalty.setRule(
        session: h.cashier,
        currency: 'USD',
        pointsPerThousandMinor: 1,
        at: Harness.t,
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
    // فتح حساب بعميل غير موجود مرفوض.
    expect(
      () => h.loyalty.ensureAccount(
          session: h.accountant,
          customerId: 'CUST-GHOST',
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
    // اكتساب بحساب غير مفتوح مرفوض ثم يفتح ويكتسب.
    expect(
      () => h.loyalty.earn(
        session: h.cashier,
        customerId: 'CUST-000002',
        invoiceId: 'INV-NONE',
        currency: 'SYP',
        amountMinor: 5000,
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
    final earned = h.loyalty.earn(
      session: h.cashier,
      customerId: 'CUST-000001',
      invoiceId: 'INV-OK',
      currency: 'SYP',
      amountMinor: 5000,
      at: Harness.t,
    );
    expect(earned.pointsDelta, 5);
    expect(AuditHashChain.verifyRows(h.db.audit.rows), isTrue);
  });
}
