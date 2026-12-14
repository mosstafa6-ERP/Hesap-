/// القيد المزدوج المتوازن بالبناء — القاعدة 4 من الميثاق.
///
/// أي قيد لا يتساوى فيه المدين والدائن يرفض قبل أي كتابة، وكل سطر مالي يحمل
/// بُعدي الفرع والمستودع إلزامياً (القاعدة 3). القيود إلحاقية حصراً؛ المرحَّل
/// يُعكس بقيد عكسي ولا يُعدل أبداً (القاعدة 8).
library;

import 'int_audit.dart';

/// سطر مالي واحد في قيد اليومية.
class JournalLine {
  final String account;
  final int debitMinor;
  final int creditMinor;
  final int branchId;
  final int warehouseId;
  final String memo;

  JournalLine({
    required this.account,
    int? debitMinor,
    int? creditMinor,
    required this.branchId,
    required this.warehouseId,
    this.memo = '',
  })  : debitMinor = IntAudit.requireSignedInt(debitMinor ?? 0, name: 'debitMinor'),
        creditMinor = IntAudit.requireSignedInt(creditMinor ?? 0, name: 'creditMinor') {
    if (this.debitMinor < 0 || this.creditMinor < 0) {
      throw StateError('سطر القيد لا يقبل قيماً سالبة');
    }
    if (this.debitMinor > 0 && this.creditMinor > 0) {
      throw StateError('سطر القيد مدين أو دائن حصراً — لا الاثنان معاً');
    }
    if (this.debitMinor == 0 && this.creditMinor == 0) {
      throw StateError('سطر القيد بلا قيمة مرفوض');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('كل سطر مالي يحمل بُعدي فرع ومستودع موجبين (القاعدة 3)');
    }
  }

  bool get isDebit => debitMinor > 0;

  int get amountMinor => isDebit ? debitMinor : creditMinor;

  @override
  String toString() =>
      '$account ${isDebit ? 'مدين' : 'دائن'} $amountMinor (فرع $branchId، مستودع $warehouseId)';
}

/// قيد يومية متوازن بالبناء — البناء نفسه هو بوابة الرفض.
class JournalEntry {
  final String id;
  final DateTime at;
  final String docType;
  final String docId;
  final String? posShiftId;
  final List<JournalLine> lines;

  JournalEntry._({
    required this.id,
    required this.at,
    required this.docType,
    required this.docId,
    required this.posShiftId,
    required List<JournalLine> lines,
  }) : lines = List.unmodifiable(lines);

  /// البوابة الوحيدة لإنشاء قيد: مدين ≠ دائن → StateError قبل الكتابة.
  factory JournalEntry.balanced({
    required String id,
    required DateTime at,
    required String docType,
    required String docId,
    String? posShiftId,
    required List<JournalLine> lines,
  }) {
    if (lines.isEmpty) {
      throw StateError('قيد بلا أسطر مرفوض');
    }
    var debit = 0;
    var credit = 0;
    for (final l in lines) {
      debit += l.debitMinor;
      credit += l.creditMinor;
    }
    if (debit != credit) {
      throw StateError('قيد غير متوازن: مدين=$debit دائن=$credit — '
          'الحفظ مرفوض بالبناء (القاعدة 4)');
    }
    return JournalEntry._(
      id: id,
      at: at,
      docType: docType,
      docId: docId,
      posShiftId: posShiftId,
      lines: lines,
    );
  }

  int get totalDebitMinor =>
      lines.fold(0, (acc, l) => acc + l.debitMinor);

  int get totalCreditMinor =>
      lines.fold(0, (acc, l) => acc + l.creditMinor);
}

/// رصيد حساب واحد مشتق من القيود (المصدر الواحد للحقيقة — القرار د10).
class AccountBalance {
  final String account;
  int debitMinor = 0;
  int creditMinor = 0;

  AccountBalance(this.account);

  /// المدين موجب والدائن سالب (طبيعة الحساب تُقرأ من الإشارة).
  int get signedMinor => debitMinor - creditMinor;
}

/// ميزان مراجعة مشتق من قائمة القيود.
class TrialBalance {
  final Map<String, AccountBalance> byAccount;
  final int totalDebitMinor;
  final int totalCreditMinor;

  TrialBalance._(this.byAccount, this.totalDebitMinor, this.totalCreditMinor);

  factory TrialBalance.of(Iterable<JournalEntry> entries) {
    final map = <String, AccountBalance>{};
    var debit = 0;
    var credit = 0;
    for (final e in entries) {
      for (final l in e.lines) {
        final b = map.putIfAbsent(l.account, () => AccountBalance(l.account));
        b.debitMinor += l.debitMinor;
        b.creditMinor += l.creditMinor;
        debit += l.debitMinor;
        credit += l.creditMinor;
      }
    }
    return TrialBalance._(map, debit, credit);
  }

  bool get isBalanced => totalDebitMinor == totalCreditMinor;

  /// رصيد حساب محدد، أو صفر إن لم يظهر.
  int balanceOf(String account) =>
      byAccount[account]?.signedMinor ?? 0;

  /// تتحقق أن الميزان متوازن وإلا ترمي — تستعمل في اختبار التوازن الشامل.
  void assertBalanced() {
    if (!isBalanced) {
      throw StateError('ميزان غير متوازن: مدين=$totalDebitMinor دائن=$totalCreditMinor');
    }
  }
}
