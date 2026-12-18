/// الميزة 2 — نقطة البيع POS والباركود: بيع نقدي، لقطة تكلفة، مسح وتحويل.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  group('الميزة 2 — نقطة البيع POS والباركود', () {
    test('بيع نقدي: فاتورة مدفوعة + تحصيل الصندوق + لقطة تكلفة + خفض مخزون', () {
      final h = Harness()..seedRegisters();
      final invoice = h.db.run('pos', (_) => h.sales.sellCash(
            session: h.cashier,
            items: const [
              (itemId: 'IT-1', qty: 2, unitPriceMinor: 150000),
            ],
            registerId: 'R-SYP',
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));

      expect(invoice.status, SalesInvoiceStatus.paid);
      expect(invoice.totalMinor, 300000);
      expect(invoice.currencyCode, 'SYP');
      expect(invoice.registerId, 'R-SYP');
      expect(invoice.paidMinor, invoice.totalMinor);
      // لقطة تكلفة اللحظة (د4): تكلفة الوحدة 900 عندها البيع.
      expect(invoice.lines.single.costSnapshotMinor, 900);
      // تحصيل الصندوق: 5,000,000 ل.س + 3,000 ل.س.
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor, 500000000 + 300000);
      // المخزون نقص بمقدار البيع.
      expect(h.db.items['IT-1']!.qty, 98);
      // قيدا البيع المتوازنان (التحصيل/الإيراد + تكلفة المبيعة T11) + سطر تدقيق وسلسلة الهاش سليمة.
      expect(
        h.db.journalEntries.where((j) => j.docId == invoice.id).length,
        2,
      );
      expect(h.db.audit.verify(), isTrue);
    });

    test('بيع يفوق المخزون يرفض ذرّياً: لا فاتورة ولا تحصيل ولا سطر تدقيق', () {
      final h = Harness()..seedRegisters();
      final auditLen = h.db.audit.length;
      final journalsBefore = h.db.journalEntries.length;

      expect(
        () => h.db.run('pos-fail', (_) => h.sales.sellCash(
              session: h.cashier,
              items: const [
                (itemId: 'IT-1', qty: 1000, unitPriceMinor: 150000),
              ],
              registerId: 'R-SYP',
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
            )),
        throwsA(isA<InsufficientStockException>()),
      );

      expect(h.db.salesInvoices, isEmpty);
      expect(h.db.cashRegisters['R-SYP']!.balanceMinor, 500000000);
      expect(h.db.items['IT-1']!.qty, 100);
      expect(h.db.journalEntries.length, journalsBefore);
      expect(h.db.audit.length, auditLen);
    });

    test('الباركود: تسجيل فريد + بحث + تحويل بالمسح بين مستودعين', () {
      final h = Harness()..seedRegisters();
      expect(h.transfers.findByBarcode('BC-100'), 'IT-1');

      // الباركود فريد: إعادة تسجيله ترفض.
      expect(
        () => h.db.run('bc-dup', (_) => h.transfers.registerBarcode(
              session: h.warehouseKeeper,
              barcode: 'BC-100',
              itemId: 'IT-1',
              at: Harness.t,
            )),
        throwsA(isA<StateError>()),
      );

      // التحويل بالمسح يمر بنفس مسار التحويل.
      final trf = h.db.run('bc-move', (_) => h.transfers.transferByBarcode(
            session: h.warehouseKeeper,
            barcode: 'BC-100',
            qty: 10,
            branchId: 1,
            fromWarehouseId: 1,
            toWarehouseId: 2,
            at: Harness.t,
          ));
      expect(trf.itemId, 'IT-1');
      expect(trf.barcode, 'BC-100');
      // الأرصدة المشتقة من الحركات لا من الحالة الإجمالية.
      expect(h.transfers.stockInWarehouse(itemId: 'IT-1', warehouseId: 1), 90);
      expect(h.transfers.stockInWarehouse(itemId: 'IT-1', warehouseId: 2), 10);
      expect(h.db.audit.verify(), isTrue);
    });

    test('تحويل بالباركود يفوق رصيد المستودع المصدر يرفض', () {
      final h = Harness()..seedRegisters();
      expect(
        () => h.db.run('bc-fail', (_) => h.transfers.transferByBarcode(
              session: h.warehouseKeeper,
              barcode: 'BC-100',
              qty: 101,
              branchId: 1,
              fromWarehouseId: 1,
              toWarehouseId: 2,
              at: Harness.t,
            )),
        throwsA(isA<InsufficientStockException>()),
      );
    });

    testWidgets('شاشة نقطة البيع تنفذ البيع وتعرض رسالة النجاح وتحصّل الصندوق',
        (tester) async {
      // منفذ اختبار واسع — تبرّر تجاوز القيود الضيقة للقوائم في البيئة الافتراضية.
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = AppState();
      // دورة الإقلاع صريحة منذ إصلاح الشاشة الفارغة: التهيئة (بذرة الصناديق)
      // تُكمل عبر مشغلات الإطارات — جسم الاختبار FakeAsync فلا يُنتظر مباشرة.
      state.initialize();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: PosScreen(state: state))),
      );
      await tester.pump(); // يُطلق مؤقّت التهيئة الصفري ويكمل البذرة.
      await tester.pump(); // إطارة إعادة الرسم بعد اكتمال البذرة.

      // حقول الشاشة 6.1.0: الباركود أولاً ثم البيع اليدوي (صنف/كمية/سعر) —
      // نبحث بالعناوين الحرفية لا بالفهارس فلا تنكسر مع أي توسعة مستقبلية.
      await tester.enterText(
          find.widgetWithText(TextField, 'معرّف الصنف (مثال IT-1)'), 'IT-1');
      await tester.enterText(
          find.widgetWithText(TextField, 'الكمية'), '2');
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر الوحدة (مثال 150.25)'), '150');
      await tester.tap(find.text('تنفيذ البيع وتحصيل الصندوق'));
      await tester.pump();

      expect(find.textContaining('تم البيع'), findsOneWidget);
      // 150 ل.س = 15000 وحدة مصغرة × 2 دخل الصندوق.
      expect(state.db.cashRegisters['R-SYP']!.balanceMinor,
          500000000 + 30000);
      expect(state.db.salesInvoices, isNotEmpty);
      // سلسلة تدقيق البيع سليمة.
      expect(state.db.audit.verify(), isTrue);
    });
  });
}
