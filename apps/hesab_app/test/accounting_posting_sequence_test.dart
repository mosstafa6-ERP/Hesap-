/// الطبقة 2 — حالة الترحيل والتسلسل (Posting State & Sequence).
///
/// الفواتير بحالة واحدة صادرة فوراً (paid/credit — لا حالة posted بينية
/// لأن الترحيل فوري بالبناء)، وإعادة المحاولة على المرحَّل ترفض، وعدّادات
/// الترقيم (INV/SI/PO/GRN/PAY) متسلسلة بلا فجوات ومحمية من التكرار
/// بالتراجع الذري، وسلوك ZATCA الموثق: عرض حالة حصراً بلا ICV/PIH —
/// الفوترة الإلكترونية غير مفعّلة بقرار نشر مؤجل موثق، فلا اختراع لسلسلة
/// ICV غير الموجودة، ويُثبَت العدّادان الموجودان فعلاً كما هما.
library;

import 'package:flutter_test/flutter_test.dart';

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

  group('ترقيم فواتير البيع — INV متسلسل بلا فجوات', () {
    test('ثلاث فواتير متتابعة بأرقام متصلة 1-2-3', () {
      final session = demoCashierSession();
      final ids = <String>[];
      for (var i = 0; i < 3; i++) {
        final invoice = h.state.sales.sellCash(
          session: session,
          items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt,
        );
        ids.add(invoice.id);
      }
      expect(ids, ['INV-1', 'INV-2', 'INV-3']);
      expect(h.state.db.peekSequence('sales-invoice'), 3);
      // بلا فجوات: مجموعة المعرفات مطابقة للنطاق الكامل.
      final numeric = ids
          .map((id) => int.parse(id.substring('INV-'.length)))
          .toSet();
      expect(numeric, {1, 2, 3});
    });

    test('قيود اليومية متسلسلة JE بلا فجوات بعد سلسلة عمليات مختلطة', () {
      final session = demoManagerSession();
      h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.cash.deposit(
        session: session,
        registerId: 'R-SYP',
        amountMinor: 50000,
        memo: 'إيداع تسلسل',
        at: demoAt,
      );
      final journalIds = h.state.db.journalEntries
          .map((e) => int.parse(e.id.substring('JE-'.length)))
          .toSet();
      final maxSeq = h.state.db.peekSequence('journal');
      expect(journalIds, {for (var i = 1; i <= maxSeq; i++) i},
          reason: 'كل رقم في النطاق 1..N موجود — لا فجوة ولا تكرار');
    });

    test('الترقيم لا يُستهلك عند الرفض قبل الكتابة داخل معاملة ذرّية', () {
      final session = demoCashierSession();
      final before = sequencePeeks(
          h.state, ['sales-invoice', 'journal', 'inventory-movement']);
      expect(
        () => h.state.db.run('sequence-guard-for-test', (db) {
          return h.state.sales.sellCash(
            session: session,
            items: const [(itemId: 'IT-D1', qty: 99999, unitPriceMinor: 100)],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: demoAt,
          );
        }),
        throwsA(isA<InsufficientStockException>()),
      );
      expect(sequencePeeks(h.state,
          ['sales-invoice', 'journal', 'inventory-movement']), before,
          reason: 'لا استهلاك دون حاجة — التراجع الذري يستعيد العدادات');
    });
  });

  group('حالة الترحيل — صادرة فورية بلا حالة posted بينية', () {
    test('بيع نقدي: paid حصراً وبيع آجل: credit حصراً', () {
      final session = demoManagerSession();
      final cashInvoice = h.state.sales.sellCash(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(cashInvoice.status, SalesInvoiceStatus.paid);
      final creditInvoice = h.state.sales.sellCredit(
        session: session,
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 1000)],
        customerId: h.state.customers.first.id,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(creditInvoice.status, SalesInvoiceStatus.credit);
      // ملاحظة موثقة: الترحيل فوري بالبناء — لا حالة posted في النموذج
      // ولا قبل الترحيل ولا بعده (SalesInvoiceStatus: paid/credit/voided).
      expect(SalesInvoiceStatus.values.length, 3);
      expect(
          SalesInvoiceStatus.values.map((s) => s.name).toSet(),
          {'paid', 'credit', 'voided'});
    });

    test('تحصيل فاتورة آجلة يحولها إلى paid ثم إعادة المحاولة ترفض', () {
      final session = demoManagerSession();
      final invoice = h.state.sales.sellCredit(
        session: session,
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1000)],
        customerId: h.state.customers.first.id,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final paid = h.state.sales.paySalesInvoice(
        session: session,
        invoiceId: invoice.id,
        registerId: 'R-SYP',
        at: demoAt,
      );
      expect(paid.status, SalesInvoiceStatus.paid);
      expect(paid.remainingMinor, 0);
      expect(
        () => h.state.sales.paySalesInvoice(
            session: session,
            invoiceId: invoice.id,
            registerId: 'R-SYP',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('مسددة سابقاً'))),
      );
    });

    test('إعادة سداد فاتورة مورد ترفض — المرحَّل يُعكس لا يُعدل', () {
      final wh = demoStorekeeperSession();
      final manager = demoManagerSession();
      final accountant = demoAccountantSession();
      final po = h.state.purchases.createPurchaseOrder(
        session: wh,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D3', qty: 2, unitCostMinor: 900)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      h.state.purchases.approvePurchaseOrder(
          session: manager, poId: po.id, at: demoAt);
      h.state.purchases.receiveGoods(session: wh, poId: po.id, at: demoAt);
      final si = h.state.purchases
          .createSupplierInvoice(session: accountant, poId: po.id, at: demoAt);
      final paidSi = h.state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        at: demoAt,
      );
      expect(paidSi.status, SupplierInvoiceStatus.paid);
      expect(h.state.supplierInvoices.last.status, SupplierInvoiceStatus.paid);
      expect(
        () => h.state.purchases.paySupplierInvoice(
            session: accountant,
            invoiceId: si.id,
            registerId: 'R-SYP',
            at: demoAt),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('مسددة سابقاً'))),
      );
    });

    test('مسير الشهر مكرر يرفض قبل استهلاك أي عداد', () {
      final session = demoManagerSession();
      final employee = h.state.employees.first;
      h.state.hrService.runPayroll(
        session: session,
        employeeId: employee.id,
        periodMonth: DateTime.utc(2026, 1, 1),
        registerId: 'R-SYP',
        at: demoAt,
      );
      final before =
          sequencePeeks(h.state, ['payroll', 'journal', 'payment']);
      expect(
        () => h.state.hrService.runPayroll(
            session: session,
            employeeId: employee.id,
            periodMonth: DateTime.utc(2026, 1, 1),
            registerId: 'R-SYP',
            at: demoAt),
        throwsStateError,
      );
      expect(sequencePeeks(h.state, ['payroll', 'journal', 'payment']),
          before,
          reason: 'منع التكرار قبل الكتابة — بلا استهلاك للترقيم');
    });
  });

  group('حالة ZATCA الموثقة — عرض حصراً بلا ICV/PIH غير الموجودة', () {
    test('الخدمة تعرض عدّادات الجداول الحقيقية ورسالة عربية بلا اتصال', () {
      final zatca = ZatcaStatusService(h.state.db);
      final before = zatca.status();
      expect(before.phase, ZatcaPhase.notEnabled);
      expect(before.salesInvoicesCount, 0);
      expect(before.creditNotesCount, 0);
      expect(before.message, contains('غير مفعّلة'));

      h.state.sales.sellCash(
        session: demoCashierSession(),
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final after = zatca.status();
      expect(after.salesInvoicesCount, 1);
      expect(after.phase, ZatcaPhase.notEnabled);
      // ملاحظة توثيقية صريحة: لا حقل icv ولا pid ولا سلسلة PIH في
      // SalesInvoiceState — الفوترة الإلكترونية غير مفعّلة بقرار موثق،
      // فلا يُخترع اختبار سلسلة غير موجودة؛ ترقيم الفواتير القانوني
      // القائم (INV المتسلسل بلا فجوات) هو ما يُثبَت فعلاً أعلاه.
    });
  });

  group('الانهيار منتصف العملية — المعاملة تتراجع كاملة', () {
    test('فشل بعد كتابات جزئية يترك صفر أثر: جداول وترقيم وتدقيق', () {
      final auditBefore = h.state.db.audit.length;
      final itemsBefore = Map.of(h.state.db.items);
      final sequencesBefore = sequencePeeks(
          h.state, ['sales-invoice', 'journal', 'inventory-movement']);

      expect(
        () => h.state.db.run('crash-mid-op-for-test', (db) {
          // كتابات جزئية حقيقية ثم انفجار — التراجع الكامل يحوّلها صفراً.
          db.items['IT-GHOST'] = db.items['IT-D1']!;
          db.audit.append(
            actor: 'تجريبي',
            action: 'ghost-action',
            docType: 'ghost',
            docRef: 'GHOST-1',
            at: demoAt,
          );
          db.nextSequence('sales-invoice');
          throw StateError('انفجار مقصود منتصف المعاملة');
        }),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', contains('انفجار'))),
      );

      expect(h.state.db.items.containsKey('IT-GHOST'), isFalse);
      expect(h.state.db.items.keys.toSet(), itemsBefore.keys.toSet());
      expect(h.state.db.audit.length, auditBefore,
          reason: 'لا سطر تدقيق معلق لعملية فشلت');
      expect(h.state.db.audit.verify(), isTrue);
      expect(sequencePeeks(h.state,
          ['sales-invoice', 'journal', 'inventory-movement']),
          sequencesBefore);
    });
  });
}
