/// اختبارات خدمة ربحية الأصناف — بطاقة ERP 2026 (الربحية لكل صنف).
///
/// تُثبت من دورات بيع ومرتجع حقيقية:
/// 1) الإيراد والتكلفة لكل صنف من لقطة الفاتورة نفسها (نفس أساس COGS).
/// 2) المرتجعات تُخصم من الصنف الذي أُرجع حصراً — كمياً وإيراداً وتكلفة.
/// 3) الفاتورة الملغاة مستبعدة حصراً، وكل عملة تقرير مستقل بلا خلط.
/// 4) الهامش بنقاط الأساس بتقريب نصف وحدة، والترتيب حتمي (الربح تنازلياً
///    ثم المعرّف) — مرتان متتاليتان بنفس النتيجة حرفياً.
/// 5) السالب الربح يظهر في lossMakers، وCSV بترويسات عربية وإجمالي.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

void main() {
  late InMemoryDb db;
  late CashRegisterService cash;
  late InventoryService inventory;
  late SalesService sales;
  late SaleReturnService returns;
  final manager = UserSession(userId: 'مدير-1', role: Role.manager, branchId: 1);
  final cashier = UserSession(userId: 'كاشير-1', role: Role.cashier, branchId: 1);
  final at = DateTime.utc(2026, 12, 10);
  late ItemProfitabilityService profitability;

  setUp(() {
    db = InMemoryDb();
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    sales = SalesService(db, inventory, cash);
    returns = SaleReturnService(db, PeriodLockingService(), inventory);
    profitability = ItemProfitabilityService(db);
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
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
      inventory.receive(
        itemId: 'IT-1', qty: 10, unitCostMinor: 900, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 'seed-1',
      );
      inventory.receive(
        itemId: 'IT-2', qty: 5, unitCostMinor: 2000, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 'seed-2',
      );
      inventory.receive(
        itemId: 'IT-3', qty: 8, unitCostMinor: 1000, currency: 'SYP',
        branchId: 1, warehouseId: 1, actor: manager.userId, at: at,
        docRef: 'seed-3',
      );
    });
  });

  test('الربحية لكل صنف من لقطة الفاتورة: الإيراد والتكلفة والهامش أرقام دقيقة', () {
    db.run('sale', (db) {
      sales.sellCash(
        session: cashier,
        items: [
          (itemId: 'IT-1', qty: 3, unitPriceMinor: 150000),
          (itemId: 'IT-2', qty: 2, unitPriceMinor: 2500),
        ],
        registerId: 'R-SYP',
        branchId: 1, warehouseId: 1, at: at,
      );
    });
    final report = profitability.of(currencyCode: 'SYP', asOf: at);
    expect(report.rows.length, 2);
    // IT-1: إيراد 450000 وتكلفة 3×900=2700 وربح 447300.
    final r1 = report.rows.firstWhere((r) => r.itemId == 'IT-1');
    expect(r1.soldQty, 3);
    expect(r1.grossRevenueMinor, 450000);
    expect(r1.netRevenueMinor, 450000);
    expect(r1.netCogsMinor, 2700);
    expect(r1.grossProfitMinor, 447300);
    expect(r1.marginBps, IntAudit.roundHalfUpDiv(447300 * 10000, 450000));
    // IT-2: إيراد 5000 وتكلفة 2×2000=4000 وربح 1000 بهامش 20٪.
    final r2 = report.rows.firstWhere((r) => r.itemId == 'IT-2');
    expect(r2.grossProfitMinor, 1000);
    expect(r2.marginBps, 2000);
    // الإجماليات تساوي مجموع الأسطر حصراً.
    expect(report.totalNetRevenueMinor,
        report.rows.fold(0, (a, r) => a + r.netRevenueMinor));
    expect(report.totalGrossProfitMinor,
        report.rows.fold(0, (a, r) => a + r.grossProfitMinor));
  });

  test('المرتجع يُخصم من الصنف المُرجع حصراً — كمياً وإيراداً وتكلفة ويدخل الهامش', () {
    late String invoiceId;
    db.run('sale', (db) {
      final inv = sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 3, unitPriceMinor: 150000)],
        registerId: 'R-SYP',
        branchId: 1, warehouseId: 1, at: at,
      );
      invoiceId = inv.id;
    });
    db.run('return', (db) {
      returns.createSaleReturn(
        session: manager,
        actor: manager.userId,
        invoiceId: invoiceId,
        lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
        reason: 'تالف',
        at: at.add(const Duration(hours: 2)),
        branchId: 1, warehouseId: 1,
      );
    });
    final report = profitability.of(currencyCode: 'SYP', asOf: at);
    final r1 = report.rows.single;
    expect(r1.soldQty, 3, reason: 'المبيعة الإجمالية قبل المرتجع');
    expect(r1.returnedQty, 1);
    expect(r1.returnsRevenueMinor, 150000);
    expect(r1.returnsCogsMinor, 900, reason: 'عكس التكلفة بلقطة البيع نفسها');
    expect(r1.netRevenueMinor, 300000);
    expect(r1.netCogsMinor, 2700 - 900);
    expect(r1.grossProfitMinor, 298200);
    expect(r1.marginBps, IntAudit.roundHalfUpDiv(298200 * 10000, 300000));
  });

  test('الملغاة مستبعدة والعملة معزولة: تقرير الدولار لا يلمس الليرة أبداً', () {
    db.run('sale-syp', (db) {
      sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-2', qty: 1, unitPriceMinor: 2500)],
        registerId: 'R-SYP',
        branchId: 1, warehouseId: 1, at: at,
      );
    });
    db.run('sale-usd', (db) {
      sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 2, unitPriceMinor: 300)],
        registerId: 'R-USD',
        currencyCode: 'USD',
        branchId: 1, warehouseId: 1, at: at,
      );
    });
    // محاكاة فاتورة ملغاة بجدولها مباشرة (القراءة فقط في التقرير).
    db.run('void-inject', (db) {
      final inv = db.salesInvoices.values
          .where((i) => i.currencyCode == 'SYP').first;
      db.salesInvoices[inv.id] = SalesInvoiceState(
        id: inv.id, customerId: inv.customerId, lines: inv.lines,
        currencyCode: inv.currencyCode, exchangeRateMicro: inv.exchangeRateMicro,
        branchId: inv.branchId, warehouseId: inv.warehouseId,
        registerId: inv.registerId, paidMinor: inv.paidMinor,
        status: SalesInvoiceStatus.voided, createdBy: inv.createdBy,
        createdAt: inv.createdAt,
      );
    });
    final syp = profitability.of(currencyCode: 'SYP', asOf: at);
    expect(syp.rows, isEmpty,
        reason: 'الفاتورة الملغاة لا تدخل الربحية أبداً');
    final usd = profitability.of(currencyCode: 'USD', asOf: at);
    expect(usd.rows.single.itemId, 'IT-1');
    expect(usd.rows.single.grossRevenueMinor, 600);
    expect(syp.totalGrossProfitMinor, 0);
    expect(profitability.byCurrency(asOf: at).keys.toList(), ['SYP', 'USD']);
  });

  test('الترتيب حتمي (الربح تنازلياً ثم المعرّف) والسالب الربح في lossMakers', () {
    db.run('sales', (db) {
      // IT-3 يُباع دون كلفته — سالب الربح.
      sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-3', qty: 1, unitPriceMinor: 800)],
        registerId: 'R-SYP',
        branchId: 1, warehouseId: 1, at: at,
      );
      sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-2', qty: 1, unitPriceMinor: 2500)],
        registerId: 'R-SYP',
        branchId: 1, warehouseId: 1, at: at,
      );
    });
    final report = profitability.of(currencyCode: 'SYP', asOf: at);
    expect(report.rows.map((r) => r.itemId).toList(), ['IT-2', 'IT-3'],
        reason: 'الربح الأعلى أولاً حتماً');
    final loss = report.lossMakers;
    expect(loss.length, 1);
    expect(loss.single.itemId, 'IT-3');
    expect(loss.single.grossProfitMinor, 800 - 1000);
    expect(loss.single.marginBps,
        -(200 * 10000 ~/ 800),
        reason: 'الهامش السالب بنقاط أساس سالبة بدقة');
    // الحتمية: مرتان متتاليتان بنفس الأسطر والقيم حرفياً.
    final again = profitability.of(currencyCode: 'SYP', asOf: at);
    expect(again.rows.length, report.rows.length);
    for (var i = 0; i < report.rows.length; i++) {
      expect(again.rows[i].itemId, report.rows[i].itemId);
      expect(again.rows[i].grossProfitMinor, report.rows[i].grossProfitMinor);
      expect(again.rows[i].marginBps, report.rows[i].marginBps);
    }
  });

  test('CSV عربي بالترويسات والإجمالي وtopProfitable مقصوصة بالحد', () {
    db.run('sale', (db) {
      sales.sellCash(
        session: cashier,
        items: [(itemId: 'IT-1', qty: 1, unitPriceMinor: 150000)],
        registerId: 'R-SYP',
        branchId: 1, warehouseId: 1, at: at,
      );
    });
    final report = profitability.of(currencyCode: 'SYP', asOf: at);
    final csv = report.csv();
    expect(csv, startsWith('الصنف,الاسم'));
    expect(csv, contains('الإجمالي'));
    expect(csv, contains('IT-1'));
    expect(report.topProfitable(limit: 1).length, 1);
    expect(report.topProfitable(limit: 99).length, report.rows.length);
  });
}
