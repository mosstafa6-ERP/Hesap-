import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

import 'helpers/test_env.dart';

/// اختبارات قبول بطاقة T5 — المخزون والمستودعات + سلامة التكلفة
/// والأرباح (الإصلاح الحرج 4 + W3).
///
/// المعايير الأربعة:
///  1. شراء مرحّل يحدث التكلفة فوراً.
///  2. ربح باللقطة التاريخية عند تغيّر التكلفة بين اللحظتين.
///  3. فاتورة محذوفة منطقياً لا تُسقط الأرباح.
///  4. جرد بالفرق بقيد متوازن إلحاقي (قيدان: الزيادات والنقص).
void main() {
  group('T5 — معيار القبول 1: شراء مرحّل يحدث التكلفة فوراً', () {
    test('ترحيل 10@400 على رصيد 10@200 → تكلفة 300 فوراً + حركة موثقة',
        () async {
      final db = seededDb();
      db.seedProduct(const Product(
        id: 4,
        name: 'أرز',
        priceMinor: 800,
        costMinor: 200,
        stockQty: 10,
      ));
      // خفض الحد حتى يدخل الطلب (4000 ≥ 1000) مسار pendingApproval
      // ويُعتمد ويُرحَّل وفق Maker-Checker كامل.
      db.seedThreshold('SAR', 1000);

      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'SAR',
        lines: const [PurchaseLine(productId: 4, qty: 10, unitCostMinor: 400)],
        db: db,
      );
      await purchases.approvePurchase(managerSession, docId: doc.id, db: db);
      final updated = await purchases.postApprovedPurchase(
        managerSession,
        docId: doc.id,
        db: db,
      );

      // الرصيد والتكلفة حُدّثا معاً فور الترحيل (متوسط مرجح:
      // (10×200 + 10×400) ÷ 20 = 300).
      expect(updated.single.stockQty, 20);
      expect(updated.single.costMinor, 300);

      // التكلفة محفوظة فعلاً في قاعدة البيانات.
      final stored =
          await db.transaction((txn) => txn.getProduct(4)).then((p) => p!);
      expect(stored.stockQty, 20);
      expect(stored.costMinor, 300);

      // حركة مخزون إلحاقية موثقة بمستند الشراء.
      expect(db.movements.length, 1);
      final m = db.movements.single;
      expect(m.movementType, InventoryMovementType.purchaseIn);
      expect(m.productId, 4);
      expect(m.qtyDelta, 10);
      expect(m.unitCostMinor, 300, reason: 'تكلفة الوحدة بعد التحديث');
      expect(m.stockAfter, 20);
      expect(m.docType, 'purchase');
      expect(m.docId, doc.id);

      // التدقيق يحمل ملاحظة تحديث التكلفة.
      expect(db.lastAuditRow!['operation'], 'postPurchase');
      expect('${db.lastAuditRow!['after_state']}', contains('cost 200→300'));
    });
  });

  group('T5 — معيار القبول 2: ربح باللقطة التاريخية', () {
    test('بيع عند تكلفة 200 ثم شراء يرفعها لـ 300 → الأرباح باللقطة 200',
        () async {
      final db = seededDb();
      db.seedProduct(const Product(
        id: 4,
        name: 'أرز',
        priceMinor: 800,
        costMinor: 200,
        stockQty: 10,
      ));
      // الحد المخفَّض لدخول مسار Maker-Checker الاعتمادي كاملاً.
      db.seedThreshold('SAR', 1000);

      // لحظة البيع: تكلفة الوحدة 200.
      final invoice = await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 4, qty: 5)], // 5×800 = 4000
        db: db,
      );
      expect(invoice.lines.single.unitCostSnapshotMinor, 200,
          reason: 'اللقطة مسجلة في سطر الفاتورة لحظة البيع');

      // بين اللحظتين: شراء يرفع التكلفة إلى 300.
      final doc = await purchases.createPurchase(
        storekeeperSession,
        currencyCode: 'SAR',
        lines: const [PurchaseLine(productId: 4, qty: 10, unitCostMinor: 400)],
        db: db,
      );
      await purchases.approvePurchase(managerSession, docId: doc.id, db: db);
      await purchases.postApprovedPurchase(managerSession, docId: doc.id, db: db);
      final now = await db.transaction((txn) => txn.getProduct(4)).then((p) => p!);
      expect(now.costMinor, 333,
          reason: 'الرصيد قبل الشراء 5 (بعد بيع 5): (5×200 + 10×400) ÷ 15 ≈ 333');

      // الأرباح تُقرأ من اللقطة التاريخية (200) لا من التكلفة الحالية
      // (333) — عيب الوضع الحالي كان يعطي تكلفة 1665 وربحاً 2335.
      final report = await finance.profits(
        accountantSession,
        currencyCode: 'SAR',
        db: db,
      );
      expect(report.revenueMinor, 4000);
      expect(report.costMinor, 1000, reason: '5 × لقطة 200 — لا 5 × 300');
      expect(report.profitMinor, 3000);

      // دالة التكاليف بنفس القرار.
      final costs = await finance.costs(
        accountantSession,
        currencyCode: 'SAR',
        db: db,
      );
      expect(costs, 1000);
    });
  });

  group('T5 — معيار القبول 3: فاتورة محذوفة منطقياً لا تُسقط الأرباح', () {
    test('حذف فاتورة منطقياً → الأرباح تُتخطاها ولا تنهار', () async {
      final db = seededDb();
      final invoiceA = await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 1, qty: 1)], // 1500 / لقطة 900
        db: db,
      );
      await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 2, qty: 2)], // 1600 / لقطة 400
        db: db,
      );

      // حذف منطقي للفاتورة الأولى (المسار الموثق في الميثاق).
      await db.transaction((txn) async {
        final inv = (await txn.getInvoice(invoiceA.id))!;
        await txn.saveInvoice(inv.markDeleted('إلغاء العميل'));
        await AuditLog.record(
          txn: txn,
          actorId: managerSession.userId,
          deviceId: managerSession.deviceId,
          operation: 'deleteInvoice',
          entityType: 'invoice',
          entityId: invoiceA.id,
          afterState: 'deleted=true',
          reason: 'إلغاء العميل',
        );
      });

      // قبل الإصلاح: requireActive كان يرمي StateError فتسقط الأرباح كلها.
      final report = await finance.profits(
        accountantSession,
        currencyCode: 'SAR',
        db: db,
      );
      expect(report.revenueMinor, 1600, reason: 'المحذوفة مستثناة من الإيراد');
      expect(report.costMinor, 800, reason: '2 × لقطة 400 للمحذوفة فقط');
      expect(report.profitMinor, 800);
      expect(report.invoiceCount, 1, reason: 'المحذوفة لا تُعد في العد');
    });

    test('حذف الصنف بعد البيع لا يمس أرباح اللقطة التاريخية', () async {
      final db = seededDb();
      await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [InvoiceLineDraft(productId: 1, qty: 2)], // 3000 / لقطة 900
        db: db,
      );
      // المهاجم يحذف الصنف ليُخفي أثر التكلفة التاريخية.
      await inventory.deleteProduct(
        managerSession,
        productId: 1,
        reason: 'توقف التوريد',
        db: db,
      );
      final report = await finance.profits(
        accountantSession,
        currencyCode: 'SAR',
        db: db,
      );
      expect(report.costMinor, 1800, reason: 'اللقطة تحمي التكلفة التاريخية');
      expect(report.profitMinor, 1200);
    });
  });

  group('T5 — معيار القبول 4: الجرد بالفرق بقيدين متوازنين إلحاقيين', () {
    test('زيادة + نقص في جرد واحد → قيدان متوازنان + حركتان موثقتان',
        () async {
      final db = seededDb();
      // p1: 100@900 → معدود 105 (زيادة 5×900 = 4500).
      // p2: 50@400 → معدود 48 (نقص 2×400 = 800).
      final result = await inventory.submitStocktake(
        storekeeperSession,
        reason: 'جرد فصلي',
        counted: const [
          StocktakeLine(productId: 1, countedQty: 105),
          StocktakeLine(productId: 2, countedQty: 48),
        ],
        db: db,
      );

      // قيد الزيادات: مدين المخزون = دائن إيراد التسوية = 4500.
      final surplus = result.surplusEntry!;
      expect(surplus.isBalanced, isTrue);
      expect(surplus.debit.account, 'inventory');
      expect(surplus.debit.totalMinor, 4500);
      expect(surplus.credit.account, 'stocktake_surplus_income');
      expect(surplus.credit.totalMinor, 4500);
      expect(surplus.debit.lines.single.productId, 1);
      expect(surplus.debit.lines.single.qtyDelta, 5);
      expect(surplus.debit.lines.single.valueMinor, 4500);

      // قيد النقص: مدين مصروف النقص = دائن المخزون = 800.
      final shortage = result.shortageEntry!;
      expect(shortage.isBalanced, isTrue);
      expect(shortage.debit.account, 'stocktake_shortage_expense');
      expect(shortage.debit.totalMinor, 800);
      expect(shortage.credit.account, 'inventory');
      expect(shortage.credit.totalMinor, 800);
      expect(shortage.credit.lines.single.productId, 2);
      expect(shortage.credit.lines.single.qtyDelta, -2);
      expect(shortage.credit.lines.single.valueMinor, 800);

      // القيدان أُلحقا فعلاً — إلحاقية.
      expect(db.stocktakeEntries.length, 2);

      // حركتا مخزون موثقتان بمستند الجرد نفسه.
      expect(db.movements.length, 2);
      expect(result.movements[0].movementType,
          InventoryMovementType.stocktakeSurplus);
      expect(result.movements[0].qtyDelta, 5);
      expect(result.movements[0].stockAfter, 105);
      expect(result.movements[1].movementType,
          InventoryMovementType.stocktakeShortage);
      expect(result.movements[1].qtyDelta, -2);
      expect(result.movements[1].stockAfter, 48);
      expect(result.movements.every((m) => m.docType == 'stocktake'), isTrue);
      expect(result.movements.every((m) => m.docId == result.docId), isTrue);

      // الكميات صُححت والتكلفة لم تتغير (الجرد لا يغيّر تكلفة الوحدة).
      final p1 = await db.transaction((txn) => txn.getProduct(1)).then((p) => p!);
      final p2 = await db.transaction((txn) => txn.getProduct(2)).then((p) => p!);
      expect(p1.stockQty, 105);
      expect(p1.costMinor, 900, reason: 'الجرد لا يغيّر تكلفة الوحدة');
      expect(p2.stockQty, 48);
      expect(p2.costMinor, 400);

      // التدقيق سُجّل.
      expect(db.lastAuditRow!['operation'], 'submitStocktake');
      expect('${db.lastAuditRow!['after_state']}',
          contains('surplusValue=4500 shortageValue=800'));
    });

    test('سطر بلا فارق → لا حركة ولا قيد له', () async {
      final db = seededDb();
      // p3: 200@300 — معدود مطابق تماماً.
      final result = await inventory.submitStocktake(
        storekeeperSession,
        reason: 'جرد تأكيدي',
        counted: const [StocktakeLine(productId: 3, countedQty: 200)],
        db: db,
      );
      expect(result.surplusEntry, isNull, reason: 'لا قيد بلا أطراف');
      expect(result.shortageEntry, isNull);
      expect(result.movements, isEmpty);
      expect(result.updatedProducts, isEmpty);
      expect(db.stocktakeEntries, isEmpty);
      expect(db.movements, isEmpty);
    });

    test('ذرّية الجرد: صنف غير موجود → فشل كامل بلا كتابة جزئية', () async {
      final db = seededDb();
      // جرد ناجح أولاً ليُثبت أن الإلحاقي محفوظ بعد الفشل اللاحق.
      await inventory.submitStocktake(
        storekeeperSession,
        reason: 'جرد أول',
        counted: const [StocktakeLine(productId: 1, countedQty: 102)],
        db: db,
      );
      final movementsBefore = db.movements.length;
      final entriesBefore = db.stocktakeEntries.length;
      final auditBefore = db.auditCount;

      await expectLater(
        inventory.submitStocktake(
          storekeeperSession,
          reason: 'جرد به سطر تالف',
          counted: const [
            StocktakeLine(productId: 2, countedQty: 49),
            StocktakeLine(productId: 999, countedQty: 10), // غير موجود
          ],
          db: db,
        ),
        throwsA(isA<ProductNotFoundException>()),
      );

      expect(db.movements.length, movementsBefore,
          reason: 'لا كتابة جزئية — الحركة الأولى أُلغيت مع المعاملة');
      expect(db.stocktakeEntries.length, entriesBefore);
      expect(db.auditCount, auditBefore, reason: 'لا تدقيق لعملية فاشلة');
      final p2 = await db.transaction((txn) => txn.getProduct(2)).then((p) => p!);
      expect(p2.stockQty, 50, reason: 'الكمية لم تُعدّل جزئياً');
    });
  });

  group('T5 — حركات البيع الموثقة', () {
    test('فاتورة بسطرين → حركتا صادر موثقتان بمستند الفاتورة', () async {
      final db = seededDb();
      final invoice = await sales.createInvoice(
        cashierSession,
        dateUtc: openDate,
        currencyCode: 'SAR',
        lines: const [
          InvoiceLineDraft(productId: 1, qty: 2),
          InvoiceLineDraft(productId: 2, qty: 1),
        ],
        db: db,
      );
      expect(db.movements.length, 2);
      final m1 = db.movements[0];
      final m2 = db.movements[1];
      expect(m1.movementType, InventoryMovementType.saleOut);
      expect(m1.productId, 1);
      expect(m1.qtyDelta, -2);
      expect(m1.stockAfter, 98);
      expect(m1.unitCostMinor, 900, reason: 'تكلفة لحظة البيع');
      expect(m2.productId, 2);
      expect(m2.qtyDelta, -1);
      expect(m2.stockAfter, 49);
      expect(m1.docType, 'invoice');
      expect(m1.docId, '${invoice.id}');
    });

    test('سطران لنفس الصنف يُفحصان على التراكمي — لا تجاوز للرصيد', () async {
      final db = seededDb();
      // p2 مخزونه 50 — سطران 30 و30 = 60 تراكمياً يجب أن يُرفضا معاً،
      // (الثغرة القديمة كانت تفحص كل سطر منفرداً فتُمرّر).
      await expectLater(
        sales.createInvoice(
          cashierSession,
          dateUtc: openDate,
          currencyCode: 'SAR',
          lines: const [
            InvoiceLineDraft(productId: 2, qty: 30),
            InvoiceLineDraft(productId: 2, qty: 30),
          ],
          db: db,
        ),
        throwsA(isA<InsufficientStockException>()),
      );
    });
  });
}
