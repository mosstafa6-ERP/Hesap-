/// خدمة ربحية الأصناف — بطاقة ERP 2026: ما الذي يربح فعلاً؟
///
/// قراءة حصراً — تُبنى من فواتير البيع الحية (بلا المُلغاة) ومرتجعاتها
/// المرتبطة بالفاتورة والسطر حصراً، بلا أي كتابة ولا قيد ولا معاملة.
/// - الإيراد: أسطر الفاتورة بلقطة السعر لحظة البيع (qty × unitPrice).
/// - التكلفة: لقطة التكلفة لحظة البيع (qty × costSnapshotMinor) — نفس
///   أساس قيد COGS (بطاقة T11) فتطابق القيود دائماً.
/// - المرتجعات: تُخصم من الصنف الذي أُرجع حصراً (الإيراد المعكوس والكلفة
///   المعكوسة من أسطر المرتجع المرتبطة بالفاتورة الأصلية).
/// - المال int بالوحدة الصغرى حصراً — بلا double (القاعدة 1)، والهامش
///   بنقاط الأساس (10000 = 100%) بتقريب نصف وحدة لأعلى (د2).
/// - كل عملة تُرسم في تقرير مستقل حصراً — لا جمع بين عملتين أبداً.
/// - الترتيب حتمي: الربح تنازلياً ثم معرّف الصنف تصاعدياً — لا عشوائية.
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';
import 'sales_cash.dart';

/// سطر ربحية صنف واحد — كل الأرقام بالوحدة الصغرى لعملة التقرير.
class ItemProfitabilityRow {
  final String itemId;
  final String itemName;

  /// الكمية المبيعة الإجمالية قبل المرتجعات.
  final int soldQty;

  /// الإيراد الإجمالي قبل المرتجعات (qty × سعر البيع).
  final int grossRevenueMinor;

  /// الكمية المُرجَعة والإيراد المعكوس بها.
  final int returnedQty;
  final int returnsRevenueMinor;

  /// صافي الإيراد بعد المرتجعات.
  final int netRevenueMinor;

  /// تكلفة المبيعة بلقطة البيع، وتكلفتها المعكوسة بالمرتجعات.
  final int cogsMinor;
  final int returnsCogsMinor;

  /// صافي التكلفة = cogs − returnsCogs، ومجمل الربح = صافي الإيراد − صافي التكلفة.
  final int netCogsMinor;
  final int grossProfitMinor;

  /// الهامش بنقاط الأساس على صافي الإيراد (10000 = 100%) — صفر إذا كان
  /// صافي الإيراد صفراً أو سالباً (لا وحدة نسبية بلا قاعدة مقارنة).
  final int marginBps;

  const ItemProfitabilityRow({
    required this.itemId,
    required this.itemName,
    required this.soldQty,
    required this.grossRevenueMinor,
    required this.returnedQty,
    required this.returnsRevenueMinor,
    required this.netRevenueMinor,
    required this.cogsMinor,
    required this.returnsCogsMinor,
    required this.netCogsMinor,
    required this.grossProfitMinor,
    required this.marginBps,
  });
}

/// تقرير الربحية الكامل — أسطر مرتبة حتماً + إجماليات + CSV عربي.
class ItemProfitabilityReport {
  final String currencyCode;
  final DateTime asOf;
  final List<ItemProfitabilityRow> rows;
  final int totalGrossRevenueMinor;
  final int totalReturnsRevenueMinor;
  final int totalNetRevenueMinor;
  final int totalNetCogsMinor;
  final int totalGrossProfitMinor;
  final int overallMarginBps;

  ItemProfitabilityReport({
    required this.currencyCode,
    required this.asOf,
    required List<ItemProfitabilityRow> rows,
    required this.totalGrossRevenueMinor,
    required this.totalReturnsRevenueMinor,
    required this.totalNetRevenueMinor,
    required this.totalNetCogsMinor,
    required this.totalGrossProfitMinor,
    required this.overallMarginBps,
  }) : rows = List.unmodifiable(rows);

  /// أفضل الأصناف ربحاً — أعلى [limit] من الأسطر المرتبة أصلاً.
  List<ItemProfitabilityRow> topProfitable({int limit = 5}) =>
      rows.length <= limit ? rows : rows.sublist(0, limit);

  /// الأصناف السالبة الهامش — مرشح قرار المالك للمراجعة أو رفع السعر.
  List<ItemProfitabilityRow> get lossMakers =>
      rows.where((r) => r.grossProfitMinor < 0).toList();

  /// CSV بترويسات عربية — للنسخ من الواجهة مباشرة.
  String csv() {
    final buf = StringBuffer(
        'الصنف,الاسم,الكمية المبيعة,الإيراد الإجمالي,الكمية المرتجعة,'
        'مردودات,صافي الإيراد,صافي التكلفة,مجمل الربح,الهامش٪\n');
    for (final r in rows) {
      buf.write('${r.itemId},${_csvEscape(r.itemName)},${r.soldQty},'
          '${r.grossRevenueMinor},${r.returnedQty},${r.returnsRevenueMinor},'
          '${r.netRevenueMinor},${r.netCogsMinor},${r.grossProfitMinor},'
          '${(r.marginBps / 100).toStringAsFixed(1)}\n');
    }
    buf.write('الإجمالي,,'
        '${rows.fold(0, (a, r) => a + r.soldQty)},'
        '$totalGrossRevenueMinor,'
        '${rows.fold(0, (a, r) => a + r.returnedQty)},'
        '$totalReturnsRevenueMinor,'
        '$totalNetRevenueMinor,'
        '$totalNetCogsMinor,'
        '$totalGrossProfitMinor,'
        '${(overallMarginBps / 100).toStringAsFixed(1)}\n');
    return buf.toString();
  }

  static String _csvEscape(String value) =>
      value.contains(',') ? '"$value"' : value;
}

/// الهامش بنقاط الأساس بإشارة الربح: موجب للربح وسالب للخسارة، وصفر
/// لقاعدة مقارنة غير موجبة — المقسوم غير سالب حصراً (قرار د2).
int _signedMarginBps(int profitMinor, int netRevenueMinor) {
  if (netRevenueMinor <= 0) return 0;
  if (profitMinor >= 0) {
    return IntAudit.roundHalfUpDiv(profitMinor * 10000, netRevenueMinor);
  }
  return -IntAudit.roundHalfUpDiv(-profitMinor * 10000, netRevenueMinor);
}

/// خدمة الربحية — تُنشأ على القاعدة وتقرأها مباشرة.
class ItemProfitabilityService {
  final InMemoryDb db;

  ItemProfitabilityService(this.db);

  /// تقرير ربحية عملة واحدة حتى [asOf] — من الفواتير الحية ومرتجعاتها حصراً.
  ///
  /// [currencyCode] إلزامي: كل عملة تقرير مستقل ولا يُجمع بين عملتين أبداً.
  ItemProfitabilityReport of({
    required String currencyCode,
    required DateTime asOf,
  }) {
    // الأرقام لكل صنف — الحاوية الوحيدة للتراكم.
    final soldQty = <String, int>{};
    final gross = <String, int>{};
    final cogs = <String, int>{};
    final retQty = <String, int>{};
    final retRevenue = <String, int>{};
    final retCogs = <String, int>{};

    for (final inv in db.salesInvoices.values) {
      if (inv.currencyCode != currencyCode) continue;
      if (inv.status == SalesInvoiceStatus.voided) continue;
      for (final line in inv.lines) {
        soldQty[line.itemId] = (soldQty[line.itemId] ?? 0) + line.qty;
        gross[line.itemId] =
            (gross[line.itemId] ?? 0) + line.lineTotalMinor;
        cogs[line.itemId] = (cogs[line.itemId] ?? 0) +
            line.qty * line.costSnapshotMinor;
      }
    }

    // المرتجعات: الهوية بالفاتورة والسطر — الصنف من الفاتورة الأصلية حصراً.
    for (final ret in db.saleReturns) {
      final inv = db.salesInvoices[ret.invoiceId];
      if (inv == null) continue;
      if (inv.currencyCode != currencyCode) continue;
      if (inv.status == SalesInvoiceStatus.voided) continue;
      for (final line in ret.lines) {
        if (line.lineIndex < 0 || line.lineIndex >= inv.lines.length) continue;
        final itemId = inv.lines[line.lineIndex].itemId;
        retQty[itemId] = (retQty[itemId] ?? 0) + line.qty;
        retRevenue[itemId] = (retRevenue[itemId] ?? 0) + line.revenueMinor;
        retCogs[itemId] = (retCogs[itemId] ?? 0) + line.costMinor;
      }
    }

    // الأسطر المركبة — حتمية الترتيب: الربح تنازلياً ثم المعرّف تصاعدياً.
    final ids = <String>{...soldQty.keys, ...retQty.keys}.toList()..sort();
    final rows = <ItemProfitabilityRow>[];
    for (final id in ids) {
      final item = db.items[id];
      final itemName = item?.name ?? id;
      final netRevenue = (gross[id] ?? 0) - (retRevenue[id] ?? 0);
      final netCogs = (cogs[id] ?? 0) - (retCogs[id] ?? 0);
      final profit = netRevenue - netCogs;
      // الهامش موقّع: الربح موجب والخسارة سالب — والقاعدة المقارنة
      // صافي الإيراد الموجب حصراً، والمقسوم غير سالب حصراً (د2).
      final marginBps = _signedMarginBps(profit, netRevenue);
      rows.add(ItemProfitabilityRow(
        itemId: id,
        itemName: itemName,
        soldQty: soldQty[id] ?? 0,
        grossRevenueMinor: gross[id] ?? 0,
        returnedQty: retQty[id] ?? 0,
        returnsRevenueMinor: retRevenue[id] ?? 0,
        netRevenueMinor: netRevenue,
        cogsMinor: cogs[id] ?? 0,
        returnsCogsMinor: retCogs[id] ?? 0,
        netCogsMinor: netCogs,
        grossProfitMinor: profit,
        marginBps: marginBps,
      ));
    }
    rows.sort((a, b) {
      final byProfit = b.grossProfitMinor.compareTo(a.grossProfitMinor);
      if (byProfit != 0) return byProfit;
      return a.itemId.compareTo(b.itemId);
    });

    final totalGross = rows.fold(0, (a, r) => a + r.grossRevenueMinor);
    final totalRet = rows.fold(0, (a, r) => a + r.returnsRevenueMinor);
    final totalNet = totalGross - totalRet;
    final totalCogs = rows.fold(0, (a, r) => a + r.netCogsMinor);
    final totalProfit = totalNet - totalCogs;
    return ItemProfitabilityReport(
      currencyCode: currencyCode,
      asOf: asOf,
      rows: rows,
      totalGrossRevenueMinor: totalGross,
      totalReturnsRevenueMinor: totalRet,
      totalNetRevenueMinor: totalNet,
      totalNetCogsMinor: totalCogs,
      totalGrossProfitMinor: totalProfit,
      overallMarginBps: _signedMarginBps(totalProfit, totalNet),
    );
  }

  /// الإجماليات المجمّعة لكل عملة — عين سريعة على هوامش العملتين معاً.
  Map<String, ItemProfitabilityReport> byCurrency({required DateTime asOf}) {
    final out = <String, ItemProfitabilityReport>{};
    final codes = db.salesInvoices.values
        .map((i) => i.currencyCode)
        .toSet()
        .toList()
      ..sort();
    for (final code in codes) {
      out[code] = of(currencyCode: code, asOf: asOf);
    }
    return Map.unmodifiable(out);
  }
}
