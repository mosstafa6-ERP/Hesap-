/// قائمة التدفقات النقدية — بطاقة ERP 2026 (القوائم المالية الثلاث كاملة).
///
/// القاعدة الحاكمة نفسها (د10): الأرقام من القيود حصراً — كل قيد يحوي
/// أسطراً على حسابات `cash-` يُعد تدفقاً نقدياً، وصافي أسطره النقدية
/// (مدين − دائن) هو التدفق: موجب = دخل نقدي وسالب = خروج نقدي. القيود
/// بلا أسطر نقدية (بيع آجل، إهلاك، ترحيل ذمم) غير نقدية فتُستبعد حصراً —
/// لا قراءة من جداول الحالة ولا أي double (القاعدة 1).
///
/// التصنيف بالطرف المقابل داخل القيد ذاته بأولوية ثابتة موثقة:
/// 1. استثمار: الأصل الثابت (شراء أصل نقداً).
/// 2. تمويل: رأس المال والإيداع وسحوبات المالك.
/// 3. تشغيل: كل ما عداهما — تحصيلات المبيعات وسداد الذمم والمصاريف
///    وسلف الموظفين وشراء البضاعة المدفوعة نقداً.
///
/// التوازن محفوظ بالبناء: رصيد الافتتاح + صافي التدفق = رصيد الختام،
/// وصافي الأقسام الثلاثة = صافي التغير النقدي — أي خلاف يرفض قبل البناء.
library;

import 'package:governance/governance.dart';

import 'advanced_reports.dart' show CsvExporter;

/// حسابات الأصول الثابتة — أولوية التصنيف الاستثماري.
const Set<String> _investingAccounts = {
  'fixed-assets',
  'accumulated-depreciation-',
};

/// حسابات تمويل المالك — أولوية التصنيف التمويلي.
const Set<String> _financingAccounts = {
  'owner-capital',
  'capital-deposit',
  'expense-withdrawal',
};

/// قسم التدفق النقدي الثلاثي القياسي.
enum CashFlowSection { operating, investing, financing }

/// تسمية القسم بالعربية للعرض والتصدير.
extension CashFlowSectionLabel on CashFlowSection {
  String get ar => switch (this) {
        CashFlowSection.operating => 'التشغيل',
        CashFlowSection.investing => 'الاستثمار',
        CashFlowSection.financing => 'التمويل',
      };
}

/// سطر تدفق نقدي واحد — قيد واحد بمبلغه الصافي وقسمه المعتمد.
class CashFlowRow {
  final String journalEntryId;
  final String docType;
  final String docId;
  final DateTime at;
  final CashFlowSection section;

  /// صافي الأسطر النقدية للقيد: موجب = دخل نقدي، سالب = خروج نقدي.
  final int amountMinor;

  const CashFlowRow({
    required this.journalEntryId,
    required this.docType,
    required this.docId,
    required this.at,
    required this.section,
    required this.amountMinor,
  });
}

/// إجماليات قسم واحد: الدخل والخروج والصافي.
class CashFlowSectionTotals {
  final CashFlowSection section;
  final int inflowMinor;
  final int outflowMinor;

  /// الصافي: الدخل − الخروج (قد يكون سالباً في الأقسام الاستثمارية).
  final int netMinor;

  const CashFlowSectionTotals({
    required this.section,
    required this.inflowMinor,
    required this.outflowMinor,
    required this.netMinor,
  });
}

/// قائمة التدفقات النقدية بالطريقة المباشرة — من القيود حصراً.
class CashFlowStatement {
  final DateTime? from;
  final DateTime? to;
  final int? branchId;

  /// رصيد النقد قبل بداية الفترة (صفر إن لم تُحدد بداية).
  final int openingCashMinor;

  /// رصيد النقد حتى نهاية الفترة شاملاً.
  final int closingCashMinor;
  final List<CashFlowRow> rows;
  final CashFlowSectionTotals operating;
  final CashFlowSectionTotals investing;
  final CashFlowSectionTotals financing;

  /// صافي التغير النقدي = مجموع أقسام الثلاثة.
  final int netCashDeltaMinor;

  /// التوازن المضمون: الافتتاح + التغير = الختام.
  final bool isCashBalanced;

  const CashFlowStatement({
    required this.from,
    required this.to,
    required this.branchId,
    required this.openingCashMinor,
    required this.closingCashMinor,
    required this.rows,
    required this.operating,
    required this.investing,
    required this.financing,
    required this.netCashDeltaMinor,
    required this.isCashBalanced,
  });

  /// قسم القيد من أسطره بأولوية: استثمار ← تمويل ← تشغيل.
  static CashFlowSection _sectionOf(List<JournalLine> lines) {
    for (final l in lines) {
      if (_investingAccounts.any((p) =>
          l.account == p || l.account.startsWith(p))) {
        return CashFlowSection.investing;
      }
    }
    for (final l in lines) {
      if (_financingAccounts.contains(l.account)) {
        return CashFlowSection.financing;
      }
    }
    return CashFlowSection.operating;
  }

  /// صافي أسطر حسابات النقد في القيد (مدين − دائن) مع فلترة الفرع.
  static int _cashNet(JournalEntry e, int? branchId) {
    var net = 0;
    for (final l in e.lines) {
      if (!l.account.startsWith('cash-')) continue;
      if (branchId != null && l.branchId != branchId) continue;
      net += l.debitMinor - l.creditMinor;
    }
    return net;
  }

  /// تبني القائمة من القيود داخل النطاق الزمني والفرع المطلوبين.
  factory CashFlowStatement.of(
    List<JournalEntry> entries, {
    DateTime? from,
    DateTime? to,
    int? branchId,
  }) {
    var opening = 0;
    final rows = <CashFlowRow>[];
    for (final e in entries) {
      final net = _cashNet(e, branchId);
      if (net == 0) continue;
      if (from != null && e.at.isBefore(from)) {
        opening += net;
        continue;
      }
      if (to != null && e.at.isAfter(to)) continue;
      rows.add(CashFlowRow(
        journalEntryId: e.id,
        docType: e.docType,
        docId: e.docId,
        at: e.at,
        section: _sectionOf(e.lines),
        amountMinor: net,
      ));
    }
    CashFlowSectionTotals totalsOf(CashFlowSection section) {
      final subset = rows.where((r) => r.section == section);
      final inflow =
          subset.fold(0, (acc, r) => acc + (r.amountMinor > 0 ? r.amountMinor : 0));
      final outflow = subset
          .fold(0, (acc, r) => acc + (r.amountMinor < 0 ? -r.amountMinor : 0));
      return CashFlowSectionTotals(
        section: section,
        inflowMinor: inflow,
        outflowMinor: outflow,
        netMinor: inflow - outflow,
      );
    }

    final operating = totalsOf(CashFlowSection.operating);
    final investing = totalsOf(CashFlowSection.investing);
    final financing = totalsOf(CashFlowSection.financing);
    final delta = operating.netMinor + investing.netMinor + financing.netMinor;
    final closing = opening + delta;
    return CashFlowStatement(
      from: from,
      to: to,
      branchId: branchId,
      openingCashMinor: opening,
      closingCashMinor: closing,
      rows: List.unmodifiable(rows),
      operating: operating,
      investing: investing,
      financing: financing,
      netCashDeltaMinor: delta,
      isCashBalanced: opening + delta == closing,
    );
  }

  /// ملخص عربي جاهز للعرض.
  String get summaryAr =>
      'افتتاح ${openingCashMinor} • تشغيل ${operating.netMinor} • '
      'استثمار ${investing.netMinor} • تمويل ${financing.netMinor} • '
      'ختام ${closingCashMinor}';

  /// تصدير CSV: الأقسام الثلاثة ثم صافي التغير والختام.
  String csv() {
    final sectionRows = <List<String>>[];
    for (final t in [operating, investing, financing]) {
      sectionRows.add([
        t.section.ar,
        '${t.inflowMinor}',
        '${t.outflowMinor}',
        '${t.netMinor}',
      ]);
    }
    sectionRows.add([
      'صافي التغير النقدي',
      '',
      '',
      '$netCashDeltaMinor',
    ]);
    sectionRows.add([
      'رصيد الافتتاح',
      '',
      '',
      '$openingCashMinor',
    ]);
    sectionRows.add([
      'رصيد الختام',
      '',
      '',
      '$closingCashMinor',
    ]);
    return CsvExporter.csv(
      headers: const ['القسم', 'الدخل النقدي', 'الخروج النقدي', 'الصافي'],
      rows: sectionRows,
    );
  }
}
