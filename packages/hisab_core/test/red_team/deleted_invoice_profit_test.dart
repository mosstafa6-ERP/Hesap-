// ===================================================================
// اختبار هجومي (Red Team) — T5/W3: الأرباح والفواتير المحذوفة منطقياً
// الهجوم: وجود فاتورة محذوفة منطقياً في القائمة يُسقط حساب الأرباح
//         كله باستثناء (كان SoftDeleteGuard.requireActive يرمي
//         StateError عند أول فاتورة محذوفة).
// التوقع: الأرباح تعمل، والمحذوف يُتخطى كلياً (لا إيراد ولا تكلفة
//         ولا عدّ) — الحذف المنطقي إلغاء أثر لا انهيار تقرير.
// ===================================================================
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

import '../helpers/test_env.dart';

void main() {
  test('هجوم: فاتورة محذوفة منطقياً في القائمة → الأرباح لا تنهار',
      () async {
    final db = seededDb();
    final invoice = await sales.createInvoice(
      cashierSession,
      dateUtc: openDate,
      currencyCode: 'SAR',
      lines: const [InvoiceLineDraft(productId: 1, qty: 1)], // 1500 / لقطة 900
      db: db,
    );
    await db.transaction((txn) async {
      final inv = (await txn.getInvoice(invoice.id))!;
      await txn.saveInvoice(inv.markDeleted('إلغاء بعد الخصم'));
      await AuditLog.record(
        txn: txn,
        actorId: managerSession.userId,
        deviceId: managerSession.deviceId,
        operation: 'deleteInvoice',
        entityType: 'invoice',
        entityId: invoice.id,
        afterState: 'deleted=true',
        reason: 'إلغاء بعد الخصم',
      );
    });

    // الهجوم: قراءة الأرباح رغم وجود محذوف — يجب أن تنجح بلا استثناء.
    final report = await finance.profits(
      accountantSession,
      currencyCode: 'SAR',
      db: db,
    );
    expect(report.revenueMinor, 0, reason: 'المحذوفة مستثناة من الإيراد');
    expect(report.costMinor, 0, reason: 'ومن التكلفة');
    expect(report.profitMinor, 0);
    expect(report.invoiceCount, 0, reason: 'ومن العد — تخطٍ كامل');
  });

  test('هجوم: كل الفواتير محذوفة → تقرير أرباح فارغ سليم لا استثناء',
      () async {
    final db = seededDb();
    final a = await sales.createInvoice(
      cashierSession,
      dateUtc: openDate,
      currencyCode: 'SAR',
      lines: const [InvoiceLineDraft(productId: 1, qty: 1)],
      db: db,
    );
    final b = await sales.createInvoice(
      cashierSession,
      dateUtc: openDate,
      currencyCode: 'SAR',
      lines: const [InvoiceLineDraft(productId: 2, qty: 1)],
      db: db,
    );
    await db.transaction((txn) async {
      for (final id in [a.id, b.id]) {
        final inv = (await txn.getInvoice(id))!;
        await txn.saveInvoice(inv.markDeleted('تصفية دورة'));
      }
    });

    final report = await finance.profits(
      accountantSession,
      currencyCode: 'SAR',
      db: db,
    );
    expect(report.invoiceCount, 0);
    expect(report.profitMinor, 0);
  });

  test('هجوم: حذف الصنف لا يمسح تكلفتها التاريخية من أرباح اللقطة',
      () async {
    final db = seededDb();
    await sales.createInvoice(
      cashierSession,
      dateUtc: openDate,
      currencyCode: 'SAR',
      lines: const [InvoiceLineDraft(productId: 1, qty: 2)], // لقطة 900
      db: db,
    );
    // المهاجم يحذف الصنف — أرباح الفاتورة القديمة يجب أن تبقى كما هي
    // (اللقطة لا تُقرأ من الصنف إطلاقاً).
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
    expect(report.costMinor, 1800, reason: '2 × لقطة 900 محفوظة');
    expect(report.profitMinor, 1200);
  });

  test('الصنف المحذوف لا يُرحّل عليه شراء (حارس الترحيل الجديد)', () async {
    final db = seededDb();
    await inventory.deleteProduct(
      managerSession,
      productId: 3,
      reason: 'إيقاف الصنف',
      db: db,
    );
    // خفض الحد ليعبر الطلب (1500 ≥ 1000) مسار pendingApproval الشرعي.
    db.seedThreshold('SAR', 1000);
    final pendingDoc = await purchases.createPurchase(
      storekeeperSession,
      currencyCode: 'SAR',
      lines: const [PurchaseLine(productId: 3, qty: 5, unitCostMinor: 300)],
      db: db,
    );
    await purchases.approvePurchase(
      managerSession,
      docId: pendingDoc.id,
      db: db,
    );
    await expectLater(
      purchases.postApprovedPurchase(managerSession, docId: pendingDoc.id, db: db),
      throwsA(isA<StateError>()),
      reason: 'لا ترحيل على صنف محذوف منطقياً — قرار T5.',
    );
    // لا حركة ولا تحديث تكلفة رغم اعتماد المستند.
    expect(db.movements, isEmpty);
    final p3 = await db.transaction((txn) => txn.getProduct(3)).then((p) => p!);
    expect(p3.stockQty, 200);
    expect(p3.costMinor, 300);
  });
}
