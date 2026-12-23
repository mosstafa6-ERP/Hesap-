/// بوابة التتبع الكامل — 7.1.0+75 (اختبارات إلزامية للمهمة).
///
/// التتبع من الإنشاء حتى العكس/الإغلاق:
/// 1) فاتورة بيع نقدي → التايملاين يعرض (إنشاء، قيد، خصم صندوق، خصم
///    مخزون) في الترتيب الصحيح.
/// 2) عكس فاتورة → مستند عكسي موجود + قيد عكسي متوازن + المخزون رجع +
///    الصندوق رجع + سطر AuditLog.
/// 3) محاولة عكس مستند معكوس → رفض برسالة عربية.
/// 4) أمر شراء → معتمد → مستلم → فاتورة مورد → مسدد → التايملاين يعرض
///    خمس مراحل P2P بالترتيب.
/// 5) من فاتورة → زر «عرض القيد» يعرض قيداً متوازناً بـ docRef الصحيح.
/// 6) من قيد → زر «المستند الأصلي» يفتح الفاتورة الصحيحة.
/// 7) محاولة تعديل فاتورة مُرحَّلة → PermissionDeniedException برسالة
///    «استخدم عكس المستند بدلاً من التعديل».
/// 8) سهولة قراءة التايملاين على 360×800 بلا أي Overflow.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';

import 'package:hesab_app/widgets/document_details_sheet.dart';
import 'package:hesab_app/widgets/document_timeline.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/test_harness.dart';

/// ضخ محدد بدل pumpAndSettle — حتمي مع حركات النوافذ القصيرة.
Future<void> _frame(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 220));
  await tester.pump(const Duration(milliseconds: 220));
}

void main() {
  final harness = TestHarness();

  setUp(() => harness.setUp());
  tearDown(() => harness.tearDown());

  group('بوابة التتبع الكامل — 7.1.0+75', () {
    test('1) فاتورة بيع نقدي: التايملاين يعرض (إنشاء، قيد، خصم صندوق، '
        'خصم مخزون) في الترتيب الصحيح', () async {
      final state = harness.state;
      final before = harness.itemQty('IT-D1');
      final inv = state.sales.sellCash(
        session: sessionOf(Role.manager),
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final events = state.tracking.eventsForDocument(inv.id);
      final titles = [for (final e in events) e.titleAr];
      expect(
        titles.contains('إنشاء فاتورة بيع نقدية'),
        isTrue,
        reason: 'حدث الإنشاء ظاهر في التايملاين',
      );
      final createIdx = titles.indexOf('إنشاء فاتورة بيع نقدية');
      final entryIdx = titles.indexWhere((t) => t.startsWith('قيد يومية'));
      final cashIdx = titles.indexOf('دفعة دخلة إلى الصندوق');
      final stockIdx = titles.indexOf('خصم من المخزون');
      expect(entryIdx, greaterThan(createIdx),
          reason: 'القيد بعد الإنشاء');
      expect(cashIdx, greaterThan(entryIdx),
          reason: 'خصم الصندوق بعد القيد');
      expect(stockIdx, greaterThan(cashIdx),
          reason: 'خصم المخزون بعد خصم الصندوق');
      expect(harness.itemQty('IT-D1'), before - 2);
    });

    test('2) عكس فاتورة بيع: مستند عكسي + قيد عكسي متوازن + المخزون رجع '
        '+ الصندوق رجع + سطر AuditLog', () async {
      final state = harness.state;
      final qtyBefore = harness.itemQty('IT-D2');
      final cashBefore = harness.registerBalance('R-SYP');
      final inv = state.sales.sellCash(
        session: sessionOf(Role.manager),
        items: const [(itemId: 'IT-D2', qty: 3, unitPriceMinor: 1500)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(harness.itemQty('IT-D2'), qtyBefore - 3);
      expect(harness.registerBalance('R-SYP'), cashBefore + 4500);

      final rv = state.reversals.reverseSalesInvoice(
        session: sessionOf(Role.manager),
        invoiceId: inv.id,
        reason: 'خطأ في التسجيل — أمر المالك',
        at: demoAt.add(const Duration(minutes: 5)),
      );

      // المستند العكسي موجود ومرتبط بالأصل.
      expect(state.db.reversalDocs[rv.id], isNotNull);
      expect(rv.reversalOfId, inv.id);
      expect(rv.reason, 'خطأ في التسجيل — أمر المالك');

      // القيد العكسي متوازن.
      final rvEntries = state.db.journalEntries
          .where((e) => e.docId == rv.id)
          .toList();
      expect(rvEntries, isNotEmpty,
          reason: 'قيد عكسي مكتوب على المستند العكسي');
      for (final e in rvEntries) {
        expect(e.totalDebitMinor, e.totalCreditMinor,
            reason: 'القيد العكسي ${e.id} متوازن بالبناء');
      }

      // المخزون رجع والصندوق رجع — كما كانا قبل البيع.
      expect(harness.itemQty('IT-D2'), qtyBefore,
          reason: 'المخزون رجع كاملاً بعد العكس');
      expect(harness.registerBalance('R-SYP'), cashBefore,
          reason: 'الصندوق رجع كاملاً بعد العكس');

      // الأصل معلَّم معكوساً ولا يُحذف.
      expect(state.db.salesInvoices[inv.id], isNotNull,
          reason: 'المستند الأصلي يبقى في جدوله');
      expect(state.reversals.isReversed(inv.id), isTrue);

      // سطر AuditLog — document-reversed بالسبب.
      final reversedRows = state.db.audit.rows
          .where((r) =>
              r.action == 'document-reversed' &&
              r.payload['reversalOf'] == inv.id)
          .toList();
      expect(reversedRows, hasLength(1));
      expect(reversedRows.first.payload['reason'],
          'خطأ في التسجيل — أمر المالك');
      harness.expectAuditVerified();
    });

    test('3) محاولة عكس مستند سبق أن عُكس → رفض برسالة عربية', () async {
      final state = harness.state;
      final inv = state.sales.sellCash(
        session: sessionOf(Role.manager),
        items: const [(itemId: 'IT-D3', qty: 1, unitPriceMinor: 700)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      state.reversals.reverseSalesInvoice(
        session: sessionOf(Role.manager),
        invoiceId: inv.id,
        reason: 'عكس أول',
        at: demoAt.add(const Duration(minutes: 2)),
      );
      expect(
        () => state.reversals.reverseSalesInvoice(
              session: sessionOf(Role.manager),
              invoiceId: inv.id,
              reason: 'عكس ثانٍ مرفوض',
              at: demoAt.add(const Duration(minutes: 4)),
            ),
        throwsA(predicate((e) =>
            e is StateError &&
            e.message.contains('سبق أن عُكس') &&
            e.message.contains('العكس مرة واحدة حصراً'))),
      );
    });

    test('4) أمر شراء → معتمد → مستلم → فاتورة مورد → مسدد: التايملاين '
        'يعرض خمس مراحل P2P بالترتيب', () async {
      final state = harness.state;
      final storekeeper = sessionOf(Role.warehouseKeeper);
      final manager = sessionOf(Role.manager);
      final accountant = sessionOf(Role.accountant);
      var t = demoAt;
      DateTime step() => t = t.add(const Duration(minutes: 10));

      final po = state.purchases.createPurchaseOrder(
        session: storekeeper,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 10, unitCostMinor: 500)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: step(),
      );
      state.purchases.approvePurchaseOrder(session: manager, poId: po.id, at: step());
      state.purchases.receiveGoods(session: storekeeper, poId: po.id, at: step());
      final si = state.purchases.createSupplierInvoice(
        session: accountant,
        poId: po.id,
        at: step(),
      );
      state.purchases.paySupplierInvoice(
        session: accountant,
        invoiceId: si.id,
        registerId: 'R-SYP',
        at: step(),
      );

      // مراحل P2P الخمس بالترتيب الصحيح.
      final stages = state.tracking.p2pStages(po.id);
      expect(stages, hasLength(5),
          reason: 'مسودة، معتمد، مستلم، مفوتر، مسدد');
      expect([for (final s in stages) s.titleAr],
          ['مسودة', 'معتمد', 'مستلم', 'مفوتر', 'مسدد']);
      for (final s in stages) {
        expect(s.done, isTrue, reason: 'المرحلة ${s.titleAr} مفعّلة');
        expect(s.actor, isNot('-'),
            reason: 'المرحلة ${s.titleAr} تحمل الفاعل الحقيقي');
        expect(s.at, isNotNull,
            reason: 'المرحلة ${s.titleAr} تحمل الوقت');
      }
      // الترتيب الزمني للمراحل صاعد.
      for (var i = 1; i < stages.length; i++) {
        expect(
          stages[i].at!.isAfter(stages[i - 1].at!),
          isTrue,
          reason: 'المرحلة ${stages[i].titleAr} بعد ${stages[i - 1].titleAr}',
        );
      }
      // تايملاين أمر الشراء يعكس المراحل الخمس بأحداثها.
      final events = state.tracking.eventsForDocument(po.id);
      final titles = [for (final e in events) e.actionKey];
      expect(titles, containsAll([
        'purchase-order-created',
        'purchase-order-approved',
        'goods-received',
        'supplier-invoice-created',
      ]));
      final createdIdx = titles.indexOf('purchase-order-created');
      final approvedIdx = titles.indexOf('purchase-order-approved');
      final receivedIdx = titles.indexOf('goods-received');
      final invoicedIdx = titles.indexOf('supplier-invoice-created');
      expect(approvedIdx, greaterThan(createdIdx));
      expect(receivedIdx, greaterThan(approvedIdx));
      expect(invoicedIdx, greaterThan(receivedIdx));
    });

    testWidgets('5) من فاتورة: زر «عرض القيد» يعرض قيداً متوازناً بـ '
        'docRef صحيح', (tester) async {
      await harness.setUpForWidgets(tester);
      final state = harness.state;
      final inv = state.sales.sellCash(
        session: sessionOf(Role.manager),
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 1200)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: OutlinedButton(
                onPressed: () => openDocDetails(ctx, state, inv.id),
                child: const Text('فتح التفاصيل'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('فتح التفاصيل'));
      await _frame(tester);
      // زر «عرض القيد» ظاهر — تمرير محتوى النافذة إليه أولاً ثم النقر.
      final viewEntryBtn = find.byKey(const ValueKey('view-entry-btn'));
      await tester.dragUntilVisible(
        viewEntryBtn,
        find.byType(SingleChildScrollView).first,
        const Offset(0, -160),
      );
      await _frame(tester);
      expect(viewEntryBtn, findsOneWidget);
      await tester.tap(viewEntryBtn);
      await _frame(tester);
      // القيد متوازن وصاحبه الفاتورة الصحيحة (docRef).
      expect(find.text('متوازن'), findsWidgets);
      expect(find.textContaining('صاحب القيد: ${inv.id}'), findsOneWidget);
    });

    testWidgets('6) من قيد اليومية: زر «المستند الأصلي» يفتح الفاتورة '
        'الصحيحة', (tester) async {
      await harness.setUpForWidgets(tester);
      final state = harness.state;
      final inv = state.sales.sellCash(
        session: sessionOf(Role.manager),
        items: const [(itemId: 'IT-D2', qty: 1, unitPriceMinor: 900)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final entryId = state.db.journalEntries
          .where((e) => e.docId == inv.id)
          .first
          .id;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: OutlinedButton(
                onPressed: () => openJournalEntrySheet(ctx, state, entryId),
                child: const Text('فتح القيد'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('فتح القيد'));
      await _frame(tester);
      final originalBtn = find.byKey(const ValueKey('original-doc-btn'));
      expect(originalBtn, findsOneWidget);
      await tester.tap(originalBtn);
      await _frame(tester);
      // تفاصيل الفاتورة الصحيحة فُتحت من القيد.
      expect(find.textContaining(inv.id), findsWidgets);
      expect(find.textContaining('فاتورة بيع'), findsWidgets);
    });

    test('7) محاولة تعديل فاتورة مُرحَّلة → PermissionDeniedException '
        'برسالة «استخدم عكس المستند بدلاً من التعديل»', () async {
      final state = harness.state;
      final inv = state.sales.sellCash(
        session: sessionOf(Role.manager),
        items: const [(itemId: 'IT-D3', qty: 2, unitPriceMinor: 400)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      expect(
        () => state.reversals.assertEditable(
              session: sessionOf(Role.manager),
              docId: inv.id,
            ),
        throwsA(predicate((e) =>
            e is PermissionDeniedException &&
            e.toString().contains('استخدم عكس المستند بدلاً من التعديل'))),
      );
    });

    testWidgets('8) التايملاين مقروء على 360×800 بلا أي Overflow',
        (tester) async {
      await harness.setUpForWidgets(tester);
      final state = harness.state;
      // فاتورة حقيقية بأحداثها الكاملة (إنشاء + قيدان + صندوق + مخزون).
      final inv = state.sales.sellCash(
        session: sessionOf(Role.manager),
        items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 1000)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      final events = state.tracking.eventsForDocument(inv.id);
      expect(events.length, greaterThanOrEqualTo(5));
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: DocumentTimeline(events: events, title: 'سجل الأحداث'),
            ),
          ),
        ),
      ));
      await tester.pump();
      await _frame(tester);
      // لا استثناءات تخطيط — الصفر Overflow على مقاس 360×800 حصراً.
      expect(tester.takeException(), isNull);
      // عناصر القراءة الأساسية ظاهرة: العنوان، الفاعل، والوقت النسبي.
      expect(find.text('سجل الأحداث'), findsOneWidget);
      expect(find.textContaining('إنشاء فاتورة بيع نقدية'), findsOneWidget);
      expect(find.textContaining(sessionOf(Role.manager).userId),
          findsWidgets);
    });
  });
}
