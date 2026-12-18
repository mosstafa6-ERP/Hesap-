/// الميزة 18 — المنصة كخدمة (بطاقة T20): خطط واشتراكات مستأجرين وحدود
/// استخدام وفوترة شهرية بقيود متوازنة وسداد نقدي يصفّي الذمم كاملة.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('إنشاء خطة: بيانات محفوظة وسطر تدقيق إلحاقي', () {
    final h = Harness();
    final plan = h.db.run('plan', (db) {
      return h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 3,
        maxInvoicesPerMonth: 100,
        at: Harness.t,
      );
    });
    expect(plan.monthlyFeeMinor, 5000000);
    expect(plan.currency, 'SYP');
    expect(plan.maxUsers, 3);
    expect(h.db.saasPlans['PLAN-BASIC'], isNotNull);
    expect(
        h.db.audit.rows.last.action, 'saas-plan-created');
  });

  test('رفض خطة مكررة بنفس المعرّف', () {
    final h = Harness()..seedRegisters();
    h.db.run('plan', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 3,
        maxInvoicesPerMonth: 100,
        at: Harness.t,
      );
    });
    expect(
      () => h.db.run('plan2', (db) {
        h.saas.createPlan(
          session: h.manager,
          id: 'PLAN-BASIC',
          name: 'أخرى',
          monthlyFeeMinor: 100,
          currency: 'USD',
          maxUsers: 1,
          maxInvoicesPerMonth: 1,
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>()),
    );
  });

  test('إنشاء الخطة بالمحاسب والكاشير مرفوض — manageSaas للمدير حصراً', () {
    final h = Harness();
    expect(
      () => h.saas.createPlan(
        session: h.accountant,
        id: 'PLAN-X',
        name: 'س',
        monthlyFeeMinor: 1,
        currency: 'SYP',
        maxUsers: 1,
        maxInvoicesPerMonth: 1,
        at: Harness.t,
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(
      () => h.saas.createPlan(
        session: h.cashier,
        id: 'PLAN-Y',
        name: 'ص',
        monthlyFeeMinor: 1,
        currency: 'SYP',
        maxUsers: 1,
        maxInvoicesPerMonth: 1,
        at: Harness.t,
      ),
      throwsA(isA<PermissionDeniedException>()),
    );
    expect(h.db.saasPlans, isEmpty);
    expect(h.db.audit.rows, isEmpty);
  });

  test('اشتراك مستأجر: ترقيم تلقائي TENANT-000001 وفترة شهرية محسومة', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 2,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
    });
    final tenant = h.db.run('sub', (db) {
      return h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    expect(tenant.id, 'TENANT-000001');
    expect(tenant.status, SaasTenantStatus.active);
    expect(tenant.periodStart, Harness.t);
    expect(tenant.periodEnd, DateTime.utc(2027, 1, 14, 9, 0));
  });

  test('رفض اشتراك بخطة غير موجودة ورفض اسم مستأجر مكرر', () {
    final h = Harness();
    expect(
      () => h.saas.subscribe(
        session: h.manager,
        name: 'متجر',
        planId: 'PLAN-GHOST',
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 5,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    expect(
      () => h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('تسجيل المستخدمين حتى سقف الخطة ثم رفض التجاوز', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 2,
        maxInvoicesPerMonth: 5,
        at: Harness.t,
      );
    });
    final tenant = h.db.run('sub', (db) {
      return h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    expect(
        h.saas.enrollUser(
            session: h.manager,
            tenantId: tenant.id,
            userId: 'u-1',
            at: Harness.t),
        1);
    expect(
        h.saas.enrollUser(
            session: h.manager,
            tenantId: tenant.id,
            userId: 'u-2',
            at: Harness.t),
        2);
    expect(
      () => h.saas.enrollUser(
          session: h.manager,
          tenantId: tenant.id,
          userId: 'u-3',
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
  });

  test('تسجيل الاستخدام حتى سقف فواتير الشهر ثم رفض التجاوز', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 3,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    expect(
        h.saas.recordUsage(
            session: h.manager,
            tenantId: 'TENANT-000001',
            key: 'invoices',
            delta: 2,
            at: Harness.t),
        2);
    expect(
        h.saas.recordUsage(
            session: h.manager,
            tenantId: 'TENANT-000001',
            key: 'invoices',
            delta: 1,
            at: Harness.t),
        3);
    expect(
      () => h.saas.recordUsage(
          session: h.manager,
          tenantId: 'TENANT-000001',
          key: 'invoices',
          delta: 1,
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
  });

  test('رفض الاستخدام على فترة اشتراك منتهية — التجديد قبل الاستخدام', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 3,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    final afterPeriod = DateTime.utc(2027, 1, 20);
    expect(
      () => h.saas.recordUsage(
          session: h.manager,
          tenantId: 'TENANT-000001',
          key: 'invoices',
          delta: 1,
          at: afterPeriod),
      throwsA(isA<StateError>()),
    );
  });

  test('تجديد منتهٍ يولّد فاتورة SINV-000001 بقيد متوازن وفترة جديدة', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    final journalsBefore = h.db.journalEntries.length;
    final renewalAt = DateTime.utc(2027, 1, 14, 10, 0);
    final invoice = h.db.run('renew', (db) {
      return h.saas.renew(
        session: h.manager,
        tenantId: 'TENANT-000001',
        at: renewalAt,
      );
    });
    expect(invoice.id, 'SINV-000001');
    expect(invoice.periodKey, '2027-01');
    expect(invoice.amountMinor, 5000000);
    expect(invoice.currency, 'SYP');
    expect(invoice.paid, isFalse);
    final je = h.db.journalEntries.last;
    expect(h.db.journalEntries.length, journalsBefore + 1);
    expect(je.totalDebitMinor, je.totalCreditMinor);
    expect(je.lines.any((l) => l.account == 'accounts-receivable-tenant-TENANT-000001' && l.isDebit), isTrue);
    expect(je.lines.any((l) => l.account == 'saas-revenue' && !l.isDebit), isTrue);
    final tenant = h.db.saasTenants['TENANT-000001']!;
    expect(tenant.periodStart, DateTime.utc(2027, 1, 14, 9, 0));
    expect(tenant.periodEnd, DateTime.utc(2027, 2, 14, 9, 0));
  });

  test('التجديد المتسلسل: فاتورة لكل دورة والتجديد المبكر مرفوض', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    expect(
      () => h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: Harness.t),
      throwsA(isA<StateError>()),
    );
    final invoice1 = h.db.run('renew1', (db) {
      return h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 10, 0));
    });
    expect(invoice1.id, 'SINV-000001');
    // فاتورة الدورة نفسها مكررة: محاولة تجديد بفترة سارية مرفوضة.
    expect(
      () => h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 11, 0)),
      throwsA(isA<StateError>()),
    );
    // الدورة التالية بعد انتهاء الفترة تنتج فاتورة متسلسلة جديدة.
    final invoice2 = h.db.run('renew2', (db) {
      return h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 2, 14, 10, 0));
    });
    expect(invoice2.id, 'SINV-000002');
    expect(invoice2.periodKey, '2027-02');
    expect(h.db.saasInvoices.length, 2);
  });

  test('سداد الفاتورة من الصندوق: الرصيد يزيد والذمم تُصفّى والفاتورة مدفوعة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    final invoice = h.db.run('renew', (db) {
      return h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 10, 0));
    });
    final balanceBefore = h.db.cashRegisters['R-SYP']!.balanceMinor;
    final journalsBefore = h.db.journalEntries.length;
    final payment = h.db.run('pay', (db) {
      return h.saas.payInvoice(
        session: h.manager,
        invoiceId: invoice.id,
        registerId: 'R-SYP',
        at: DateTime.utc(2027, 1, 15, 9, 0),
      );
    });
    expect(payment.amountMinor, 5000000);
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, balanceBefore + 5000000);
    // قيد السداد: إيداع نقدي مقابل حساب التصفية نفسه — الميزان متوازن.
    final lastJe = h.db.journalEntries.last;
    expect(h.db.journalEntries.length, journalsBefore + 1);
    expect(lastJe.totalDebitMinor, lastJe.totalCreditMinor);
    final arBalance = h.db.journalEntries.fold<int>(0, (acc, e) {
      for (final l in e.lines) {
        if (l.account == 'accounts-receivable-tenant-TENANT-000001') {
          acc += l.isDebit ? l.debitMinor : -l.creditMinor;
        }
      }
      return acc;
    });
    expect(arBalance, 0);
    expect(h.db.saasInvoices.first.paid, isTrue);
    expect(h.db.saasInvoices.first.paymentRef, payment.id);
  });

  test('رفض سداد فاتورة مسددة مسبقاً — لا سداد مكرر', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
      h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 10, 0));
      h.saas.payInvoice(
          session: h.manager,
          invoiceId: 'SINV-000001',
          registerId: 'R-SYP',
          at: DateTime.utc(2027, 1, 15, 9, 0));
    });
    final balanceAfterPay = h.db.cashRegisters['R-SYP']!.balanceMinor;
    expect(
      () => h.saas.payInvoice(
          session: h.manager,
          invoiceId: 'SINV-000001',
          registerId: 'R-SYP',
          at: DateTime.utc(2027, 1, 16, 9, 0)),
      throwsA(isA<StateError>()),
    );
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, balanceAfterPay);
    expect(h.db.saasPayments.length, 1);
  });

  test('رفض السداد بعملة الصندوق المخالفة لعملة الفاتورة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-USD',
        name: 'الدولارية',
        monthlyFeeMinor: 5000,
        currency: 'USD',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-USD',
        at: Harness.t,
      );
      h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 10, 0));
    });
    expect(
      () => h.db.run('pay', (db) {
        return h.saas.payInvoice(
            session: h.manager,
            invoiceId: 'SINV-000001',
            registerId: 'R-SYP',
            at: DateTime.utc(2027, 1, 15, 9, 0));
      }),
      throwsA(isA<RegisterCurrencyMismatchException>()),
    );
    expect(h.db.saasInvoices.first.paid, isFalse);
    expect(h.db.saasPayments, isEmpty);
  });

  test('الذرّية الكاملة: سداد على صندوق غير موجود يفشل ويترك بلا أي أثر', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
      h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 10, 0));
    });
    final auditBefore = h.db.audit.length;
    expect(
      () => h.db.run('pay-fail', (db) {
        return h.saas.payInvoice(
            session: h.manager,
            invoiceId: 'SINV-000001',
            registerId: 'R-GHOST',
            at: DateTime.utc(2027, 1, 15, 9, 0));
      }),
      throwsA(isA<UnknownCashRegisterException>()),
    );
    expect(h.db.saasPayments, isEmpty);
    expect(h.db.saasInvoices.first.paid, isFalse);
    expect(h.db.audit.length, auditBefore);
    expect(h.db.saasUsage, isEmpty);
  });

  test('إيقاف مستأجر يمنع التسجيل والاستخدام والتجديد والسداد', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    h.db.run('suspend', (db) {
      h.saas.suspendTenant(
          session: h.manager, tenantId: 'TENANT-000001', at: Harness.t);
    });
    expect(h.db.saasTenants['TENANT-000001']!.status, SaasTenantStatus.suspended);
    expect(
      () => h.saas.enrollUser(
          session: h.manager,
          tenantId: 'TENANT-000001',
          userId: 'u-1',
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
    expect(
      () => h.saas.recordUsage(
          session: h.manager,
          tenantId: 'TENANT-000001',
          key: 'invoices',
          delta: 1,
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
    expect(
      () => h.saas.renew(
          session: h.manager,
          tenantId: 'TENANT-000001',
          at: DateTime.utc(2027, 1, 20)),
      throwsA(isA<StateError>()),
    );
    // الاستئناف يعيد النشاط الكامل.
    h.db.run('resume', (db) {
      h.saas.resumeTenant(
          session: h.manager, tenantId: 'TENANT-000001', at: Harness.t);
    });
    expect(h.db.saasTenants['TENANT-000001']!.isActive, isTrue);
    expect(
        h.saas.recordUsage(
            session: h.manager,
            tenantId: 'TENANT-000001',
            key: 'invoices',
            delta: 1,
            at: Harness.t),
        1);
  });

  test('رفض إيقاف مستأجر غير نشط ورفض استئناف غير موقوف', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 5,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    expect(
      () => h.saas.resumeTenant(
          session: h.manager, tenantId: 'TENANT-000001', at: Harness.t),
      throwsA(isA<StateError>()),
    );
    h.db.run('suspend', (db) {
      h.saas.suspendTenant(
          session: h.manager, tenantId: 'TENANT-000001', at: Harness.t);
    });
    expect(
      () => h.saas.suspendTenant(
          session: h.manager, tenantId: 'TENANT-000001', at: Harness.t),
      throwsA(isA<StateError>()),
    );
  });

  test('تعطيل خطة عليها مستأجرون نشطون مرفوض — وبعد الإيقاف مسموح', () {
    final h = Harness();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 5,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    expect(
      () => h.saas.deactivatePlan(
          session: h.manager, planId: 'PLAN-BASIC', at: Harness.t),
      throwsA(isA<StateError>()),
    );
    h.db.run('suspend', (db) {
      h.saas.suspendTenant(
          session: h.manager, tenantId: 'TENANT-000001', at: Harness.t);
    });
    final plan = h.saas.deactivatePlan(
        session: h.manager, planId: 'PLAN-BASIC', at: Harness.t);
    expect(plan.isDeleted, isTrue);
    expect(
      () => h.saas.subscribe(
          session: h.manager,
          name: 'آخر',
          planId: 'PLAN-BASIC',
          at: Harness.t),
      throwsA(isA<StateError>()),
    );
  });

  test('إلغاء المستأجر نهائي: يمنع السداد حتى على فاتورة قائمة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 5000000,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 10,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
      h.saas.renew(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 10, 0));
      h.saas.cancelTenant(
          session: h.manager, tenantId: 'TENANT-000001', at: DateTime.utc(2027, 1, 14, 11, 0));
    });
    expect(h.db.saasTenants['TENANT-000001']!.status, SaasTenantStatus.cancelled);
    expect(
      () => h.saas.payInvoice(
          session: h.manager,
          invoiceId: 'SINV-000001',
          registerId: 'R-SYP',
          at: DateTime.utc(2027, 1, 15, 9, 0)),
      throwsA(isA<StateError>()),
    );
  });

  test('الصلاحية على باقي عمليات المنصة: الكاشير والمحاسب محجوبان عن كل كتابة', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.saas.createPlan(
        session: h.manager,
        id: 'PLAN-BASIC',
        name: 'الأساسية',
        monthlyFeeMinor: 100,
        currency: 'SYP',
        maxUsers: 5,
        maxInvoicesPerMonth: 5,
        at: Harness.t,
      );
      h.saas.subscribe(
        session: h.manager,
        name: 'متجر النور',
        planId: 'PLAN-BASIC',
        at: Harness.t,
      );
    });
    for (final role in [h.cashier, h.accountant]) {
      expect(
        () => h.saas.subscribe(
            session: role, name: 'محاول', planId: 'PLAN-BASIC', at: Harness.t),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(
        () => h.saas.renew(
            session: role, tenantId: 'TENANT-000001', at: Harness.t),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(
        () => h.saas.payInvoice(
            session: role,
            invoiceId: 'SINV-000001',
            registerId: 'R-SYP',
            at: Harness.t),
        throwsA(isA<PermissionDeniedException>()),
      );
    }
    // سلسلة الهاش سليمة بعد كل الرفوض — لا أثر إطلاقاً.
    expect(AuditHashChain.verifyRows(h.db.audit.rows), isTrue);
    expect(h.db.saasTenants.length, 1);
    expect(h.db.saasInvoices, isEmpty);
  });
}
