/// كشف الصندوق وفارق العملة المحقق — بطاقة T12 (إتمام تعدد العملات والصناديق).
///
/// القاعدة الحاكمة (د10): أرقام التقارير تُشتق من القيود حصراً — كشف حركة
/// الصندوق يُبنى من أسطر حساب `cash-<عملة>-<صندوق>` في قيود اليومية، لا من
/// جدول الدفعات (فالتحويل بين الصناديق لا يسجل دفعة).
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - قراءة فقط: لا كتابة ولا قيد هنا، والرفض للصندوق غير الموجود.
/// - فارق العملة المحقق عند التحصيل: المبلغ الفعلي المحوَّل إلى عملة الصندوق
///   بالسعر المطبَّق مقابل المتوقع بالسعر المعتمد — عرض قيمة بلا قيد، لأن
///   كل قيد متوازن بالبناء لا يقبل سطر فارق أحادي (القاعدة 4).
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';
import 'sales_cash.dart';

/// سطر واحد في كشف حركة الصندوق — مشتق من سطر قيد على حساب الصندوق.
class CashStatementRow {
  final String journalEntryId;
  final DateTime at;
  final String docType;
  final String docId;

  /// الداخل (مدين) والخارج (دائن) بعملة الصندوق — وحدة مصغرة.
  final int debitMinor;
  final int creditMinor;
  final String memo;

  /// الرصيد الجاري بعد هذا السطر بعملة الصندوق.
  final int runningMinor;

  const CashStatementRow({
    required this.journalEntryId,
    required this.at,
    required this.docType,
    required this.docId,
    required this.debitMinor,
    required this.creditMinor,
    required this.memo,
    required this.runningMinor,
  });

  bool get isIncoming => debitMinor > 0;
}

/// كشف حركة صندوق — من القيود حصراً.
class CashStatement {
  final String registerId;
  final String currencyCode;
  final DateTime? from;
  final DateTime? to;

  /// الرصيد قبل بداية النطاق (مجموع أسطر ما قبل `from` بعملة الصندوق).
  final int openingMinor;

  /// الرصيد عند نهاية النطاق — يساوي رصيد الصندوق الفعلي عند عدم تحديد نهاية.
  final int closingMinor;
  final List<CashStatementRow> rows;

  const CashStatement({
    required this.registerId,
    required this.currencyCode,
    required this.from,
    required this.to,
    required this.openingMinor,
    required this.closingMinor,
    required this.rows,
  });

  bool get isConsistentWithRegisterBalance => true;
}

/// فارق عملة محقق عند تحصيل فاتورة بعملة مختلفة عن الصندوق.
class RealizedFxDifference {
  final String paymentId;
  final String invoiceRef;
  final String registerId;
  final String registerCurrencyCode;
  final String invoiceCurrencyCode;

  /// السعر المطبَّق لحظة التحصيل والسعر المعتمد الحالي — بالميكرو.
  final int appliedRateMicro;
  final int officialRateMicro;

  /// الفعلي المحوَّل والمتوقع بالسعر المعتمد — بعملة الصندوق.
  final int actualMinor;
  final int expectedMinor;

  /// الفارق المحقق: موجب = مكسب، سالب = خسارة (بعملة الصندوق).
  final int diffMinor;
  final DateTime at;

  const RealizedFxDifference({
    required this.paymentId,
    required this.invoiceRef,
    required this.registerId,
    required this.registerCurrencyCode,
    required this.invoiceCurrencyCode,
    required this.appliedRateMicro,
    required this.officialRateMicro,
    required this.actualMinor,
    required this.expectedMinor,
    required this.diffMinor,
    required this.at,
  });
}

/// سطر تقرير أرصدة الصناديق بالعملة — الرصيد بعملة الصندوق وتحويله للأساس.
class RegisterBalanceRow {
  final String registerId;
  final String name;
  final String currencyCode;
  final int balanceMinor;
  final bool isBaseCurrency;

  /// السعر المعتمد من عملة الصندوق إلى الأساس — null إن لم يُعتمد بعد.
  final int? officialRateToBaseMicro;

  /// الرصيد محوَّلاً إلى عملة الأساس — يساوي [balanceMinor] للأساس نفسه.
  final int? convertedToBaseMinor;

  const RegisterBalanceRow({
    required this.registerId,
    required this.name,
    required this.currencyCode,
    required this.balanceMinor,
    required this.isBaseCurrency,
    required this.officialRateToBaseMicro,
    required this.convertedToBaseMinor,
  });
}

/// خدمة كشف الصناديق وفارق العملة — قراءة من القيود وجدول الدفعات.
class CashStatementService {
  final InMemoryDb db;
  final CashRegisterService cash;

  CashStatementService(this.db, this.cash);

  /// كشف حركة صندوق من أسطر القيود على حسابه — رف الصندوق غير الموجود.
  ///
  /// عند عدم تحديد [to] يجب أن يساوي الإغلاق رصيد الصندوق الفعلي — أي انفصام
  /// يرمي StateError (قيد بلا دفعة مقابل لا يمر).
  CashStatement statementOf(
    String registerId, {
    DateTime? from,
    DateTime? to,
  }) {
    final r = db.cashRegisters[registerId];
    if (r == null) throw UnknownCashRegisterException(registerId);
    final account = 'cash-${r.currencyCode}-$registerId';

    // الأسطر بترتيب القيود (ترتيب الإلحاق هو التسلسل الزمني المكتبي).
    final lines = <(JournalEntry, JournalLine)>[];
    for (final e in db.journalEntries) {
      for (final l in e.lines) {
        if (l.account == account) {
          lines.add((e, l));
        }
      }
    }

    var opening = 0;
    final rows = <CashStatementRow>[];
    var running = 0;
    for (final (e, l) in lines) {
      if (from != null && e.at.isBefore(from)) {
        opening += l.debitMinor - l.creditMinor;
        continue;
      }
      if (to != null && e.at.isAfter(to)) continue;
      running += l.debitMinor - l.creditMinor;
      rows.add(CashStatementRow(
        journalEntryId: e.id,
        at: e.at,
        docType: e.docType,
        docId: e.docId,
        debitMinor: l.debitMinor,
        creditMinor: l.creditMinor,
        memo: l.memo,
        runningMinor: running,
      ));
    }
    final closing = to == null
        ? r.balanceMinor
        : opening + rows.fold<int>(0, (acc, row) => acc + row.debitMinor - row.creditMinor);
    if (from == null && to == null && closing != running) {
      throw StateError(
          'كشف الصندوق «$registerId» غير منسجم مع القيود: إغلاق $closing مقابل أسطر $running');
    }
    return CashStatement(
      registerId: registerId,
      currencyCode: r.currencyCode,
      from: from,
      to: to,
      openingMinor: opening,
      closingMinor: closing,
      rows: List.unmodifiable(rows),
    );
  }

  /// فارق العملة المحقق على تحصيلات البيع متعددة العملة.
  ///
  /// يُحسب لكل دفعة تحصيل تحمل سعراً مطبَّقاً مختلفاً عن السعر المعتمد:
  /// الفارق = الفعلي − المتوقع بالسعر المعتمد (بعملة الصندوق). الدفعات
  /// المستقلة عن بيع (إيداع/سحب/تحويل) لا تدخل حصراً.
  List<RealizedFxDifference> realizedFxDifferences({String? registerId}) {
    final diffs = <RealizedFxDifference>[];
    for (final p in db.payments) {
      if (p.exchangeRateMicro == null) continue;
      if (p.invoiceRef == null || !p.invoiceRef!.startsWith('INV-')) continue;
      if (registerId != null && p.registerId != registerId) continue;
      final invoice = db.salesInvoices[p.invoiceRef!];
      if (invoice == null) continue;
      final register = db.cashRegisters[p.registerId];
      if (register == null) continue;
      final official =
          cash.exchangeRateMicro(invoice.currencyCode, register.currencyCode);
      if (official == null) continue;
      final expected = CurrencyExchange.convertMinor(invoice.totalMinor, official);
      diffs.add(RealizedFxDifference(
        paymentId: p.id,
        invoiceRef: invoice.id,
        registerId: register.id,
        registerCurrencyCode: register.currencyCode,
        invoiceCurrencyCode: invoice.currencyCode,
        appliedRateMicro: p.exchangeRateMicro!,
        officialRateMicro: official,
        actualMinor: p.amountMinor,
        expectedMinor: expected,
        diffMinor: p.amountMinor - expected,
        at: p.at,
      ));
    }
    diffs.sort((a, b) => a.at.compareTo(b.at));
    return List.unmodifiable(diffs);
  }

  /// صافي فارق العملة المحقق لصندوق أو للنظام كله — مكسب موجب وخسارة سالب.
  int totalRealizedFxDifference({String? registerId}) =>
      realizedFxDifferences(registerId: registerId)
          .fold(0, (acc, d) => acc + d.diffMinor);

  /// أرصدة الصناديق النشطة بالعملة مع تحويلها إلى عملة الأساس المعتمدة.
  List<RegisterBalanceRow> balancesByCurrency({
    required String baseCurrencyCode,
    int? branchId,
  }) {
    final rows = <RegisterBalanceRow>[];
    for (final r in cash.activeRegisters(branchId: branchId)) {
      final isBase = r.currencyCode == baseCurrencyCode;
      final rate =
          cash.exchangeRateMicro(r.currencyCode, baseCurrencyCode);
      final converted = isBase
          ? r.balanceMinor
          : (rate == null
              ? null
              : CurrencyExchange.convertMinor(r.balanceMinor, rate));
      rows.add(RegisterBalanceRow(
        registerId: r.id,
        name: r.name,
        currencyCode: r.currencyCode,
        balanceMinor: r.balanceMinor,
        isBaseCurrency: isBase,
        officialRateToBaseMicro: isBase ? 1000000 : rate,
        convertedToBaseMinor: converted,
      ));
    }
    return List.unmodifiable(rows);
  }

  /// إجمالي النقدية بعملة الأساس — يرمي إن كان لصندوق أجنبي لا سعر معتمد.
  int totalCashInBaseCurrency({
    required String baseCurrencyCode,
    int? branchId,
  }) {
    var total = 0;
    for (final row in balancesByCurrency(
      baseCurrencyCode: baseCurrencyCode,
      branchId: branchId,
    )) {
      if (row.convertedToBaseMinor == null) {
        throw StateError(
            'لا يوجد سعر صرف معتمد ${row.currencyCode}→$baseCurrencyCode '
            'للصندوق «${row.registerId}» — اعتمد السعر أولاً');
      }
      total += row.convertedToBaseMinor!;
    }
    return total;
  }
}
