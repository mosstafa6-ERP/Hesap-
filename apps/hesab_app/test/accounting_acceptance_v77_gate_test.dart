/// بوابة القبول المحاسبية — 7.3.0+77 (طبقة 3 إضافية فوق الاختبارات القائمة).
///
/// هذه البوابة تغطي معايير القبول حرفياً بلا أي حذف من الاختبارات القائمة:
/// • WAC الموثق: (100×900 + 100×1200) ÷ 200 = 1050 بتقريب نصف وحدة أو
///   أكثر لأعلى — بدالة النواة نفسها ومسار الاستلام الكامل معاً.
/// • فوارق العملة عند السداد: ذمة 100\$ على 15000 تسدَّد على 15500 →
///   خسارة 50,000 ل.س بدفع نقدي إضافي، وقيود متوازنة دائماً؛ والمقابل
///   التحصيلي الموثق عبر CashStatementService.
/// • أبعاد كل قيد: branchId/warehouseId موجبة وdocType/docId معبأة.
/// • حدود البيع: صفر وسالب وأبعاد ناقصة تُرفض قبل أي كتابة.
/// • سلسلة التدقيق بعد 50 عملية + التلاعب يُكشف + فشل المعاملة لا يترك
///   صفاً معلقاً ولا مالاً متحركاً.
/// • مصفوفة RBAC: لكل صلاحية السماح لكل دور مسموح والرفض لبقية الأدوار
///   مع خطاف الرفض المركزي.
/// • مُقفِل الفترات على مسار البيع الجديد (7.3.0+77): بيع فترة مقفلة
///   يرفض PeriodClosedException وبعد الفتح يقبل.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/fake_services.dart';
import 'fixtures/test_harness.dart';

void main() {
  final h = TestHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  group('WAC الموثق — (100×900 + 100×1200) ÷ 200 = 1050', () {
    test('الدالة الصرفة تنتج 1050 بدقة القرار د2', () {
      expect(
        InventoryService.weightedAverageCostMinor(
          currentQty: 100,
          currentCostMinor: 900,
          incomingQty: 100,
          incomingUnitCostMinor: 1200,
        ),
        1050,
        reason: '(100×900 + 100×1200) ÷ 200 = 1050 حرفاً',
      );
    });

    test('مسار الاستلام الكامل بالوحدة المصغرة: 90000 ثم 120000 → 105000',
        () {
      final ids = demoItems(h.state, count: 0);
      expect(ids, isEmpty);
      h.state.inventory.defineItem(
        session: demoManagerSession(),
        itemId: 'IT-WAC',
        name: 'صنف WAC الموثق',
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
        unit: 'قطعة',
        minQty: 5,
        retailPriceMinor: 2000,
        openingQty: 100,
        openingUnitCostMinor: 90000, // 900.00 ل.س
        docRef: 'wac-open',
      );
      expect(h.state.db.items['IT-WAC']!.costMinor, 90000);

      final after = h.state.inventory.receive(
        itemId: 'IT-WAC',
        qty: 100,
        unitCostMinor: 120000, // 1,200.00 ل.س
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: demoManagerSession().userId,
        at: demoAt,
        docRef: 'wac-receive-2',
      );
      expect(after.qty, 200);
      expect(after.costMinor, 105000,
          reason: '(100×90000 + 100×120000) ÷ 200 = 105000 وحدة مصغرة '
              '= 1050.00 ل.س');
      trialBalanceOf(h.state).assertBalanced();
    });
  });

  group('فوارق العملة عند السداد — 100\$ على 15000 سدُدت على 15500', () {
    test('سداد مورد: خسارة 50,000 ل.س بدفع إضافي وقيود متوازنة', () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();

      // صنف بعقد دولار — وحدة واحدة بـ 10000 مصغر = 100.00$.
      h.state.inventory.defineItem(
        session: wh,
        itemId: 'IT-USD-FX',
        name: 'صنف فوارق العملة',
        currency: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
        unit: 'قطعة',
        retailPriceMinor: 20000,
        openingQty: 0,
        openingUnitCostMinor: 0,
        docRef: 'fx-item',
      );
      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-USD-FX', qty: 1, unitCostMinor: 10000)],
        currencyCode: 'USD',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.purchases.approvePurchaseOrder(session: manager, poId: po.id, at: demoAt);
      h.state.purchases.receiveGoods(session: wh, poId: po.id, at: demoAt);
      final si = h.state.purchases.createSupplierInvoice(
          session: accountant, poId: po.id, at: demoAt);
      expect(si.totalMinor, 10000, reason: 'الذمة 100.00\$ بالوحدة المصغرة');

      // السعر المعتمد لحظة التعاقد: 15,000 ل.س/دولار.
      h.state.cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 15000 * 1000000,
        at: demoAt,
      );
      final sypBefore = h.registerBalance('R-SYP');
      // القيمة الدفترية المتوقعة للذمة بالسعر المعتمد: 100×15000 = 1,500,000 ل.س.
      final expectedMinor = 10000 * 15000;

      // السداد على 15,500 — الدائن يسدد أكثر بالدينار فتتحقق الخسارة.
      h.state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        rateToRegisterCurrencyMicro: 15500 * 1000000,
        at: demoAt,
      );

      final paidOut = sypBefore - h.registerBalance('R-SYP');
      expect(paidOut, 15500 * 10000,
          reason: 'خرج فعلي 1,550,000.00 ل.س من الصندوق');
      final loss = paidOut - expectedMinor;
      expect(loss, 5000000,
          reason: 'الخسارة المحققة 5,000,000 مصغر = 50,000.00 ل.س — '
              'السداد على 15500 بعد التعاقد على 15000');
      // الذمة أُغلقت والقيد متوازن والسلسلة سليمة.
      expect(
        trialBalanceOf(h.state).balanceOf('accounts-payable-$kDemoSupplierId'),
        0,
      );
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });

    test('المقابل التحصيلي: عميل دولار سُدِّد على 15500 والفارق الموثق '
        'عبر CashStatementService = +50,000 ل.س', () {
      final manager = demoManagerSession();
      final customer = h.state.customersService.createCustomer(
        session: manager,
        actor: manager.userId,
        name: 'عميل فوارق دولار',
        currency: 'USD',
        creditLimitMinor: 100000000,
        phone: '0991111111',
      );
      final invoice = h.state.sales.sellCredit(
        session: manager,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 10000)],
        customerId: customer.id,
        currencyCode: 'USD',
        exchangeRateMicro: 15000 * 1000000,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(invoice.totalMinor, 10000, reason: 'ذمة 100.00\$');
      h.state.cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 15000 * 1000000,
        at: demoAt,
      );
      final sypBefore = h.registerBalance('R-SYP');
      h.state.sales.paySalesInvoice(
        session: manager,
        invoiceId: invoice.id,
        registerId: 'R-SYP',
        rateToRegisterCurrencyMicro: 15500 * 1000000,
        at: demoAt,
      );
      expect(h.registerBalance('R-SYP') - sypBefore, 155000000,
          reason: 'دخل فعلي 1,550,000.00 ل.س مقابل ذمة تعاقدت على 1,500,000');
      // الخدمة الموثقة تعلن الفارق المحقق: +5,000,000 مصغر = 50,000 ل.س.
      final service = CashStatementService(h.state.db, h.state.cash);
      expect(service.totalRealizedFxDifference(registerId: 'R-SYP'), 5000000,
          reason: 'الفارق الموثق موجب بمقدار 50,000.00 ل.س (المحصَّل فوق '
              'المتوقع بالسعر المعتمد) — والقيود متوازنة');
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });

  group('أبعاد كل قيد — فرع ومستودع موجبان ومستند معبأ', () {
    test('كل قيود يوم كامل تحمل branchId>0 وwarehouseId>0 وdocType/docId',
        () {
      final cashier = demoCashierSession();
      final manager = demoManagerSession();
      h.state.sales.sellCash(
        session: cashier,
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final invoice = h.state.sales.sellCredit(
        session: manager,
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 5000)],
        customerId: h.state.customers.first.id,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.directPurchase.createDirectPurchase(
        session: manager,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D3', qty: 5, unitCostMinor: 400)],
        currencyCode: 'SYP',
        paymentMode: DirectPurchasePaymentMode.cash,
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );

      final entries = h.state.db.journalEntries
          .where((e) => e.docId == invoice.id || e.docType == 'credit-sale')
          .toList();
      expect(entries, isNotEmpty);
      for (final e in h.state.db.journalEntries) {
        expect(e.docType, isNotEmpty, reason: 'قيد ${e.id} بلا docType');
        expect(e.docId, isNotEmpty, reason: 'قيد ${e.id} بلا docId');
        for (final l in e.lines) {
          expect(l.branchId, greaterThan(0),
              reason: 'سطر قيد ${e.id} بلا فرع موجب');
          expect(l.warehouseId, greaterThan(0),
              reason: 'سطر قيد ${e.id} بلا مستودع موجب');
        }
      }
      trialBalanceOf(h.state).assertBalanced();
    });
  });

  group('حدود البيع — الصفر والسالب والأبعاد الناقصة تُرفض قبل الكتابة', () {
    test('كمية صفر مرفوضة وسالب سعر مرفوض وفرع صفر مرفوض — بلا أثر إطلاقاً',
        () {
      final cashier = demoCashierSession();
      final invoicesBefore = salesInvoicesCount(h.state);
      final cashBefore = h.registerBalance('R-SYP');
      final auditBefore = h.state.db.audit.length;
      final movementsBefore = h.state.db.movements.length;
      final stockBefore = h.itemQty('IT-D1');

      // الهجمات عبر runOp — المسار الحقيقي للتطبيق بذرّية كاملة:
      // أي رمي داخل المعاملة يتراجع بكل شيء فلا أثر جزئي أبداً.
      final r1 = h.state.runOp('attack-qty-zero', () {
        h.state.sales.sellCash(
            session: cashier,
            items: const [(itemId: 'IT-D1', qty: 0, unitPriceMinor: 1000)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt);
        return 'غير متوقع';
      });
      expect(r1.ok, isFalse,
          reason: 'الكمية صفر مرفوضة بمنطق requirePositive');

      final r2 = h.state.runOp('attack-negative-price', () {
        h.state.sales.sellCash(
            session: cashier,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: -500)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt);
        return 'غير متوقع';
      });
      expect(r2.ok, isFalse, reason: 'السعر السالب مرفوض قبل الترحيل');

      final r3 = h.state.runOp('attack-zero-branch', () {
        h.state.sales.sellCash(
            session: cashier,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
            registerId: 'R-SYP',
            branchId: 0,
            warehouseId: 1,
            at: demoAt);
        return 'غير متوقع';
      });
      expect(r3.ok, isFalse,
          reason: 'القاعدة 3: أبعاد الفرع والمستودع إلزامية');

      // لا فاتورة ولا مال تحرك ولا حركة مخزون ولا صف تدقيق معلق
      // بعد الرفوض الثلاث — التراجع الذري كامل.
      expect(salesInvoicesCount(h.state), invoicesBefore);
      expect(h.registerBalance('R-SYP'), cashBefore);
      expect(h.itemQty('IT-D1'), stockBefore,
          reason: 'حتى صرف المخزون الجزئي يتراجع مع المعاملة الفاشلة');
      expect(h.state.db.movements.length, movementsBefore);
      expect(h.state.db.audit.length, auditBefore,
          reason: 'الرفض داخل المعاملة لا يترك أثراً في سجل التدقيق');
      h.expectAuditVerified();
    });
  });

  group('سلسلة التدقيق بعد 50 عملية + التلاعب + فشل المعاملة', () {
    test('50 إيداعاً متتابعاً تُنتج سلسلة سليمة مرقمة بلا فجوات', () {
      final manager = demoManagerSession();
      for (var i = 1; i <= 50; i++) {
        h.state.cash.deposit(
          session: manager,
          registerId: 'R-SYP',
          amountMinor: 100 + i,
          memo: 'إيداع سلسلة الهاش رقم $i',
          at: demoAt,
        );
      }
      final rows = h.state.db.audit.rows;
      expect(rows.length, greaterThanOrEqualTo(50));
      expect(h.state.db.audit.verify(), isTrue,
          reason: 'السلسلة سليمة بعد 50 عملية كتابة متتابعة');
      for (var i = 0; i < rows.length; i++) {
        expect(rows[i].seq, i + 1,
            reason: 'الترقيم متصل بلا فجوات حتى الصف ${rows[i].seq}');
      }
      trialBalanceOf(h.state).assertBalanced();
    });

    test('تعديل أي صف مرحَّل يكشفه التحقق فوراً (verify=false)', () {
      final manager = demoManagerSession();
      h.state.cash.deposit(
        session: manager,
        registerId: 'R-SYP',
        amountMinor: 1000,
        memo: 'قبل التلاعب',
        at: demoAt,
      );
      final original = h.state.db.audit.rows;
      expect(h.state.db.audit.verify(), isTrue);

      // نسخة متلاعب بها: فعل الصف الأول يُستبدل بلا إعادة حساب الهاش.
      final tampered = <AuditRow>[
        AuditRow(
          seq: original.first.seq,
          at: original.first.at,
          actor: original.first.actor,
          action: 'فعل مفبرك',
          docType: original.first.docType,
          docRef: original.first.docRef,
          payload: original.first.payload,
          prevHash: original.first.prevHash,
          rowHash: original.first.rowHash,
        ),
        ...original.skip(1),
      ];
      expect(AuditHashChain.verifyRows(tampered), isFalse,
          reason: 'أي تعديل على صف مرحَّل يكسر الهاش ويكشفه التحقق');
    });

    test('فشل المعاملة بعد خطوة ناجحة: لا مال ولا قيد ولا صف معلق', () {
      final manager = demoManagerSession();
      final cashBefore = h.registerBalance('R-SYP');
      final auditBefore = h.state.db.audit.length;
      final entriesBefore = h.state.db.journalEntries.length;

      final result = h.state.runOp('failing-composite-op', () {
        // خطوة ناجحة داخل المعاملة ثم فشل متعمد — الذرّية تتراجع بكل شيء.
        h.state.cash.deposit(
          session: manager,
          registerId: 'R-SYP',
          amountMinor: 12345,
          memo: 'داخل معاملة فاشلة',
          at: demoAt,
        );
        throw StateError('فشل متعمد بعد الخطوة الأولى');
      });
      expect(result.ok, isFalse);
      expect(h.registerBalance('R-SYP'), cashBefore,
          reason: 'الإيداع داخل المعاملة الفاشلة لم يثبت');
      expect(h.state.db.journalEntries.length, entriesBefore,
          reason: 'لا قيد معلق بعد التراجع الذري');
      expect(h.state.db.audit.length, auditBefore,
          reason: 'لا صف تدقيق معلق لعملية فشلت — السلوك الموثق');
      h.expectAuditVerified();
    });
  });

  group('مصفوفة RBAC — لكل صلاحية سماح ومرفوض مع خطاف مركزي', () {
    test('لكل صلاحية في المصفوفة: الأدوار المسموحة تمر والبقية ترفض', () {
      final denials = <PermissionDeniedException>[];
      // خطاف محلي يجمع الرفوض — لا clear لخطافات الآخرين إطلاقاً.
      Rbac.addDenyHook(denials.add);

      final allRoles = Role.values;
      for (final entry in Rbac.matrix.entries) {
        final permission = entry.key;
        final allowed = entry.value;
        expect(allowed, isNotEmpty,
            reason: 'الصلاحية ${permission.name} لها دور مسموح واحد على الأقل');
        for (final role in allRoles) {
          final session = sessionOf(role);
          final permitted = Rbac.has(session, permission);
          expect(permitted, allowed.contains(role),
              reason: 'الصلاحية ${permission.name} والدور ${role.ar}: '
                  'الحكم من المصفوفة حصراً');
          if (permitted) {
            Rbac.check(session, permission); // لا يرمي.
          } else {
            expect(
              () => Rbac.check(session, permission),
              throwsA(isA<PermissionDeniedException>()
                  .having((e) => e.permission, 'permission', permission)
                  .having((e) => e.role, 'role', role)),
              reason: 'الرفض المركزي يعمل لكل دور محجوب',
            );
          }
        }
      }
      expect(denials, isNotEmpty,
          reason: 'خطاف الرفض المركزي التقط كل الرفوض أعلاه');
      expect(denials.length,
          allRoles.length * Rbac.matrix.length - _sumOfAllowed(),
          reason: 'عدد الرفوض المسجلة = كل الثنائيات − المسموحة');
    });

    test('سطح الكاشير يبقى مقفولاً على صلاحياته الأربع الموثقة', () {
      expect(Rbac.permissionsOf(Role.cashier),
          <Permission>{
            Permission.sell,
            Permission.openOwnPosShift,
            Permission.closeOwnPosShift,
            Permission.refundSale,
          },
          reason: 'السطح الموثق للكاشير ثابت — أي توسعة قرار مالك صريح');
    });
  });

  group('مُقفِل الفترات على مسار البيع — القرار الجديد 7.3.0+77', () {
    test('بيع يناير المقفل يرفض PeriodClosedException وبعد الفتح يقبل', () {
      final manager = demoManagerSession();
      final invoicesBefore = salesInvoicesCount(h.state);

      // فاتورة آجلة قبل الإقفال ثم إقفال يناير — التحصيل بعده يرفض.
      final invoice = h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.periods.closePeriod('2026-01');

      expect(
        () => h.state.sales.sellCash(
            session: manager,
            items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoUtc(2026, 1, 25)),
        throwsA(isA<PeriodClosedException>()
            .having((e) => e.period, 'period', '2026-01')),
        reason: 'بيع نقدي على فترة مقفلة مرفوض',
      );
      expect(
        () => h.state.sales.sellCredit(
            session: manager,
            items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 1000)],
            customerId: h.state.customers.first.id,
            branchId: 1,
            warehouseId: 1,
            at: demoUtc(2026, 1, 26)),
        throwsA(isA<PeriodClosedException>()),
        reason: 'بيع آجل على فترة مقفلة مرفوض',
      );
      expect(
        () => h.state.sales.paySalesInvoice(
            session: manager,
            invoiceId: invoice.id,
            registerId: 'R-SYP',
            at: demoUtc(2026, 1, 27)),
        throwsA(isA<PeriodClosedException>()),
        reason: 'تحصيل بتاريخ فترة مقفلة مرفوض',
      );
      expect(salesInvoicesCount(h.state), invoicesBefore + 1,
          reason: 'لا فاتورة جديدة على الفترة المقفلة');

      // إعادة الفتح: الكتابة نفسها تقبل فوراً.
      h.state.periods.openPeriod('2026-01');
      final after = h.state.sales.sellCash(
        session: manager,
        items: const [(itemId: 'IT-D2', qty: 2, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoUtc(2026, 1, 28),
      );
      expect(after.totalMinor, 2000);
      trialBalanceOf(h.state).assertBalanced();
      h.expectAuditVerified();
    });
  });
}

/// مجموع الأدوار المسموحة عبر المصفوفة كلها — لحساب عدد الرفوض المتوقع.
int _sumOfAllowed() =>
    Rbac.matrix.values.fold(0, (acc, roles) => acc + roles.length);
