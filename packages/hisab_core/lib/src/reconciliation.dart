/// خدمة المصالحة — بطاقة ERP 2026: التطابق المزدوج بين الدفاتر المصدرية
/// والقيود المحاسبية، والمصالحة النقدية الفعلية بالالجرد.
///
/// قراءة حصراً — لا كتابة ولا قيد ولا معاملة: تُقارن ثلاث طبقات حقيقة
/// (حالة الجداول المصدرية ← القيود ← العدّ الفعلي) فأي انفصام بين طبقتين
/// يظهر باسمه ومبلغه الفعلي فوراً بدل اكتشافه عند الإقفال.
/// - الصناديق: رصيد الجدول (balanceMinor) مقابل صافي حسابه `cash-<cur>-<id>`
///   في القيود (مدين − دائن) — يكشف أي انحراف بين الحالة والدفتر.
/// - المخزون: صافي حساب `inventory` مقابل مجموع حركات المخزون الموقعة
///   (داخل موجب/خارج سالب × تكلفة الوحدة) — حركات دقيقة لا تقريب WAC.
/// - الذمم المدينة: صافي حسابات العملاء مقابل فواتير الآجل غير الملغاة
///   المتبقية؛ والذمم الدائنة: صافي حسابات الموردين مقابل فواتير الموردين.
/// - ميزان المراجعة: مجموع المدين يساوي الدائن في القيود كلها.
/// - المصالحة النقدية الفعلية: العدّ المُدخل من المستخدم مقابل رصيد
///   الصندوق — موجب يعني عجزاً فعلياً (النظام يظن أكثر مما في الدرج).
/// - المال int بالوحدة الصغرى حصراً بلا double (القاعدة 1)، والترتيب حتمي.
library;

import 'in_memory_db.dart';
import 'sales_cash.dart';

/// حالة نتيجة مصالحة واحدة.
enum ReconciliationStatus { matched, mismatch }

/// تسمية الحالة بالعربية.
extension ReconciliationStatusLabel on ReconciliationStatus {
  String get ar => switch (this) {
        ReconciliationStatus.matched => 'متوافقة',
        ReconciliationStatus.mismatch => 'انفصام',
      };
}

/// فحص مصالحة واحد — طبقتا مقارنة والفرق بينهما ونص عربي فعلي.
class ReconciliationCheck {
  final String id;
  final String titleAr;
  final ReconciliationStatus status;

  /// الطبقة الدفترية (من القيود) والطبقة المصدرية (الجدول/الوثيقة/العدّ).
  final int ledgerMinor;
  final int sourceMinor;

  /// الفرق = الدفتر − المصدر: صفر توافق، وغير صفر انفصام باتجاه معلن.
  final int differenceMinor;
  final String detailAr;

  const ReconciliationCheck({
    required this.id,
    required this.titleAr,
    required this.status,
    required this.ledgerMinor,
    required this.sourceMinor,
    required this.differenceMinor,
    required this.detailAr,
  });

  bool get isMatched => status == ReconciliationStatus.matched;
}

/// تقرير المصالحة الكامل — الفحوص مرتبة حتماً + CSV عربي.
class ReconciliationReport {
  final DateTime asOf;
  final List<ReconciliationCheck> checks;

  ReconciliationReport({
    required this.asOf,
    required List<ReconciliationCheck> checks,
  }) : checks = List.unmodifiable(checks);

  bool get isAllMatched => checks.every((c) => c.isMatched);

  int get mismatchCount => checks.where((c) => !c.isMatched).length;

  /// الفحوص المنفصمة فقط — قائمة العمل الأول للمستخدم.
  List<ReconciliationCheck> get mismatches =>
      checks.where((c) => !c.isMatched).toList();

  /// CSV بترويسات عربية.
  String csv() {
    final buf = StringBuffer('الفحص,العنوان,الدفتر,المصدر,الفرق,الحالة\n');
    for (final c in checks) {
      buf.write('${c.id},${_csvEscape(c.titleAr)},${c.ledgerMinor},'
          '${c.sourceMinor},${c.differenceMinor},${c.status.ar}\n');
    }
    buf.write('الإجمالي,,'
        '${checks.fold(0, (a, c) => a + c.ledgerMinor)},'
        '${checks.fold(0, (a, c) => a + c.sourceMinor)},'
        '${checks.fold(0, (a, c) => a + c.differenceMinor)},'
        '${isAllMatched ? "متوافقة" : "انفصام: $mismatchCount"}\n');
    return buf.toString();
  }

  static String _csvEscape(String value) =>
      value.contains(',') ? '"$value"' : value;
}

/// خدمة المصالحة — تُنشأ على القاعدة وتقرأها مباشرة.
class ReconciliationService {
  final InMemoryDb db;

  ReconciliationService(this.db);

  /// صافي حساب في القيود (مدين − دائن) — الطبقة الدفترية الوحيدة.
  int _accountNet(String account) {
    var net = 0;
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (l.account != account) continue;
        net += l.debitMinor - l.creditMinor;
      }
    }
    return net;
  }

  /// تشغيل كل الفحوص — [countedRegisterId]/[countedMinor] مصالحة عدّ
  /// اختيارية: تُمرران معاً لفحص جرد فعلي على صندوق واحد.
  ReconciliationReport run({
    required DateTime asOf,
    String? countedRegisterId,
    int? countedMinor,
  }) {
    final checks = <ReconciliationCheck>[];

    // 1) الصناديق النشطة — حالة الجدول مقابل القيد (مرتبة بالمعرّف حتماً).
    final registerIds = db.cashRegisters.keys.toList()..sort();
    for (final id in registerIds) {
      final r = db.cashRegisters[id]!;
      if (r.isDeleted) continue;
      final account = 'cash-${r.currencyCode}-$id';
      final ledger = _accountNet(account);
      final source = r.balanceMinor;
      final diff = ledger - source;
      checks.add(ReconciliationCheck(
        id: 'cash-$id',
        titleAr: 'تطابق الصندوق «${r.name}» مع الدفتر',
        status: diff == 0
            ? ReconciliationStatus.matched
            : ReconciliationStatus.mismatch,
        ledgerMinor: ledger,
        sourceMinor: source,
        differenceMinor: diff,
        detailAr: diff == 0
            ? 'رصيد الصندوق ${source} يطابق قيوده تماماً'
            : 'قيود الصندوق ${ledger} وريال حالته ${source} — '
                'انفصام ${diff > 0 ? 'قيود زائدة' : 'رصيد زائد'} بمقدار '
                '${diff.abs()} — راجع عمليات الصندوق الأخيرة',
      ));
    }

    // 2) المخزون — قيد المخزون مقابل الحركات المرتبطة بالقيود حصراً:
    // استلام المشتريات (goods-receipt) وقيد البيع (invoice) ومرتجع البيع
    // (sale-return) — نفس أساس التكلفة الموثقة على الحركة والقيد معاً.
    // الجرد الافتتاحي (receive) والتعديلات والتحويلات خارج الدفتر بالتصميم
    // فلا تُقارن به — لا انفصام مصطنع ولا إشعاع كاذب أبداً.
    var movementQtyValue = 0;
    for (final m in db.movements) {
      final journaled = m.docType == 'goods-receipt' ||
          m.docType == 'invoice' ||
          m.docType == 'sale-return';
      if (!journaled) continue;
      movementQtyValue += (m.isInbound ? 1 : -1) * m.qty * m.unitCostMinor;
    }
    final invLedger = _accountNet('inventory');
    final invDiff = invLedger - movementQtyValue;
    checks.add(ReconciliationCheck(
      id: 'inventory-ledger',
      titleAr: 'تطابق حساب المخزون مع حركاته الموثقة',
      status: invDiff == 0
          ? ReconciliationStatus.matched
          : ReconciliationStatus.mismatch,
      ledgerMinor: invLedger,
      sourceMinor: movementQtyValue,
      differenceMinor: invDiff,
      detailAr: invDiff == 0
          ? 'قيد المخزون ${invLedger} يطابق مجموع الحركات الموقعة'
          : 'قيد المخزون ${invLedger} والحركات ${movementQtyValue} — '
              'انفصام ${invDiff.abs()} يلزم ربطه بحركة ناقصة أو زائدة',
    ));

    // 3) الذمم المدينة — حسابات العملاء في القيود مقابل فواتير الآجل الحية.
    var receivableLedger = 0;
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (l.account.startsWith('accounts-receivable-')) {
          receivableLedger += l.debitMinor - l.creditMinor;
        }
      }
    }
    var creditOutstanding = 0;
    for (final inv in db.salesInvoices.values) {
      if (inv.status == SalesInvoiceStatus.credit) {
        creditOutstanding += inv.remainingMinor;
      }
    }
    final recvDiff = receivableLedger - creditOutstanding;
    checks.add(ReconciliationCheck(
      id: 'receivables',
      titleAr: 'تطابق ذمم العملاء مع فواتير الآجل',
      status: recvDiff == 0
          ? ReconciliationStatus.matched
          : ReconciliationStatus.mismatch,
      ledgerMinor: receivableLedger,
      sourceMinor: creditOutstanding,
      differenceMinor: recvDiff,
      detailAr: recvDiff == 0
          ? 'قيود الذمم ${receivableLedger} تطابق فواتير الآجل غير المحصّلة'
          : 'قيود الذمم ${receivableLedger} وفواتير الآجل ${creditOutstanding}'
              ' — انفصام ${recvDiff.abs()} يلزم مراجعة التحصيلات والمرتجعات',
    ));

    // 4) الذمم الدائنة — حسابات الموردين مقابل فواتيرهم غير المسددة.
    var payableLedger = 0;
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (l.account.startsWith('accounts-payable-')) {
          payableLedger += l.creditMinor - l.debitMinor;
        }
      }
    }
    var supplierOutstanding = 0;
    for (final inv in db.supplierInvoices.values) {
      supplierOutstanding += inv.remainingMinor;
    }
    final payDiff = payableLedger - supplierOutstanding;
    checks.add(ReconciliationCheck(
      id: 'payables',
      titleAr: 'تطابق ذمم الموردين مع فواتيرهم',
      status: payDiff == 0
          ? ReconciliationStatus.matched
          : ReconciliationStatus.mismatch,
      ledgerMinor: payableLedger,
      sourceMinor: supplierOutstanding,
      differenceMinor: payDiff,
      detailAr: payDiff == 0
          ? 'قيود الموردين ${payableLedger} تطابق فواتيرهم غير المسددة'
          : 'قيود الموردين ${payableLedger} وفواتيرهم ${supplierOutstanding}'
              ' — انفصام ${payDiff.abs()} يلزم مراجعة المدفوعات والمرتجعات',
    ));

    // 5) ميزان المراجعة — توازن المدين والدائن في القيود كلها.
    var totalDebit = 0;
    var totalCredit = 0;
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        totalDebit += l.debitMinor;
        totalCredit += l.creditMinor;
      }
    }
    final tbDiff = totalDebit - totalCredit;
    checks.add(ReconciliationCheck(
      id: 'trial-balance',
      titleAr: 'توازن ميزان المراجعة (مدين = دائن)',
      status: tbDiff == 0
          ? ReconciliationStatus.matched
          : ReconciliationStatus.mismatch,
      ledgerMinor: totalDebit,
      sourceMinor: totalCredit,
      differenceMinor: tbDiff,
      detailAr: tbDiff == 0
          ? 'مدين ${totalDebit} = دائن ${totalCredit} — الدفتر متوازن'
          : 'مدين ${totalDebit} ≠ دائن ${totalCredit} — قيد غير متوازن '
              'بمقدار ${tbDiff.abs()} يلزم عزله فوراً',
    ));

    // 6) المصالحة النقدية الفعلية — العدّ المُدخل مقابل رصيد النظام.
    if (countedRegisterId != null && countedMinor != null) {
      final r = db.cashRegisters[countedRegisterId];
      if (r != null && !r.isDeleted) {
        final diff = r.balanceMinor - countedMinor;
        checks.add(ReconciliationCheck(
          id: 'cash-count-$countedRegisterId',
          titleAr: 'جرد فعلي للصندوق «${r.name}»',
          status: diff == 0
              ? ReconciliationStatus.matched
              : ReconciliationStatus.mismatch,
          ledgerMinor: r.balanceMinor,
          sourceMinor: countedMinor,
          differenceMinor: diff,
          detailAr: diff == 0
              ? 'العدّ الفعلي ${countedMinor} يطابق رصيد النظام — صندوق سليم'
              : diff > 0
                  ? 'عجز فعلي ${diff}: النظام ${r.balanceMinor} والدرج '
                      '${countedMinor} — راجع الصرف غير الموثق'
                  : 'زيادة في الدرج ${-diff}: النظام ${r.balanceMinor} '
                      'والدرج ${countedMinor} — مرجّح إيراد غير مسجّل',
        ));
      }
    }

    return ReconciliationReport(asOf: asOf, checks: checks);
  }
}
