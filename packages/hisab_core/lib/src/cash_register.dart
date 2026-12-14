/// الصناديق النقدية متعددة العملات — واجهة 2026 (تنفيذ مباشر بقرار المالك).
///
/// صناديق ل.س وصناديق دولار بجداول مستقلة، وكل دفعة مرتبطة بصندوق.
/// القواعد الملزمة مطبقة حرفياً:
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double إطلاقاً (القاعدة 1).
/// - سعر الصرف رقم صحيح بالميكرو: `rateMicro = (وحدات مصغرة من العملة الهدف
///   لكل وحدة مصغرة من المصدر) × 1e6`، والتحويل بتقريب نصف وحدة أو أكثر لأعلى.
/// - كل عملية داخل معاملة ذرّية: فشل ⇒ لا رصيد ولا سطر تدقيق (ROLLBACK-RESTORE).
/// - الرفض في طبقة الخدمة عبر [Rbac.check] مع خطاف تسجيل الرفض (البند 9).
/// - القيود اليومية متوازنة بالبناء: التحويل بين عملتين يمر عبر حسابَي
///   «fx-transfer» منفصلين بقيدَين متوازنين لكل عملة (نمط قيود التحويل عبر عملة وسيطة).
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';

/// تُرمى عند سحب أو دفع يفوق رصيد الصندوق.
class InsufficientCashException implements Exception {
  final String registerId;
  final int requestedMinor;
  final int availableMinor;

  InsufficientCashException(this.registerId, this.requestedMinor, this.availableMinor);

  @override
  String toString() =>
      'InsufficientCashException: الصندوق «$registerId» رصيده $availableMinor '
      'والطلب $requestedMinor — لا رصيد نقدي كافٍ';
}

/// تُرمى عند طلب صندوق غير موجود أو معطل.
class UnknownCashRegisterException implements Exception {
  final String registerId;

  UnknownCashRegisterException(this.registerId);

  @override
  String toString() => 'UnknownCashRegisterException: الصندوق «$registerId» غير موجود';
}

/// تُرمى عند سحب من صندوق بعملة مختلفة عن العملة المطلوبة بلا سعر صرف.
class RegisterCurrencyMismatchException implements Exception {
  final String registerId;
  final String registerCurrency;
  final String requestedCurrency;

  RegisterCurrencyMismatchException(this.registerId, this.registerCurrency, this.requestedCurrency);

  @override
  String toString() =>
      'RegisterCurrencyMismatchException: الصندوق «$registerId» عملته '
      '$registerCurrency والمطلوب $requestedCurrency';
}

/// محرك تحويل العملات — أرقام صحيحة حصراً، لا double في أي مسار.
///
/// التمثيل: 1 دولار = 14500.00 ل.س ⇒ 1450000 وحدة مصغرة ل.س لكل 100 وحدة
/// مصغرة دولار ⇒ rateMicro = 1450000 ÷ 100 × 1e6 = 14,500,000,000.
class CurrencyExchange {
  CurrencyExchange._();

  /// يحوّل مبلغاً من عملة المصدر إلى الهدف بتقريب نصف وحدة أو أكثر لأعلى.
  static int convertMinor(int amountMinor, int rateMicro) {
    IntAudit.requireIntMoney(amountMinor, name: 'amountMinor');
    if (rateMicro <= 0) {
      throw ArgumentError('سعر الصرف بالميكرو يجب أن يكون موجباً');
    }
    if (amountMinor < 0) {
      throw ArgumentError('المبلغ المحوّل لا يكون سالباً');
    }
    return IntAudit.roundHalfUpDiv(amountMinor * rateMicro, 1000000);
  }

  /// السعر العكسي: ينتج ميكرو العملة المعاكسة بنفس دقة التقريب.
  static int inverseRateMicro(int rateMicro) {
    if (rateMicro <= 0) {
      throw ArgumentError('سعر الصرف بالميكرو موجب حصراً');
    }
    return IntAudit.roundHalfUpDiv(1000000000000, rateMicro);
  }
}

/// اتجاه الدفعة — دخول للصندوق أو خروج منه.
enum PaymentDirection { incoming, outgoing }

/// دفعة واحدة مرتبطة بصندوق — غير قابلة للتعديل بعد الإنشاء.
class PaymentState {
  final String id;
  final PaymentDirection direction;
  final String registerId;
  final int amountMinor;
  final String currencyCode;

  /// مرجع المستند المرتبط (فاتورة بيع/مورد، تحويل…) أو null للعمليات الحرة.
  final String? invoiceRef;

  /// سعر الصرف المستخدم عند الدفع بعملة مخالفة لعملة الفاتورة.
  final int? exchangeRateMicro;
  final String memo;
  final String actor;
  final DateTime at;

  PaymentState({
    required this.id,
    required this.direction,
    required this.registerId,
    required int amountMinor,
    required this.currencyCode,
    this.invoiceRef,
    this.exchangeRateMicro,
    required this.memo,
    required this.actor,
    required this.at,
  }) : amountMinor = IntAudit.requireIntMoney(amountMinor, name: 'amountMinor');
}

/// حالة صندوق نقدي — غير قابلة للتعديل، تُستبدل بنسخة عند كل حركة.
class CashRegisterState {
  final String id;
  final String name;
  final String currencyCode;
  final int balanceMinor;
  final int branchId;
  final int warehouseId;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  const CashRegisterState({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.balanceMinor,
    required this.branchId,
    required this.warehouseId,
    required this.createdAt,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  CashRegisterState withBalance(int newBalanceMinor) => CashRegisterState(
        id: id,
        name: name,
        currencyCode: currencyCode,
        balanceMinor: newBalanceMinor,
        branchId: branchId,
        warehouseId: warehouseId,
        createdAt: createdAt,
        deletion: deletion,
      );

  CashRegisterState withDeletion(SoftDeleteState deletion) => CashRegisterState(
        id: id,
        name: name,
        currencyCode: currencyCode,
        balanceMinor: balanceMinor,
        branchId: branchId,
        warehouseId: warehouseId,
        createdAt: createdAt,
        deletion: deletion,
      );
}

/// خدمة الصناديق النقدية — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class CashRegisterService {
  final InMemoryDb db;

  CashRegisterService(this.db);

  /// إنشاء صندوق (صندوق ل.س أو صندوق دولار) — المدير حصراً.
  CashRegisterState createRegister({
    required UserSession session,
    required String id,
    required String name,
    required String currencyCode,
    int openingBalanceMinor = 0,
    required int branchId,
    required int warehouseId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCashRegisters);
    IntAudit.requireIntMoney(openingBalanceMinor, name: 'openingBalanceMinor');
    if (id.trim().isEmpty || name.trim().isEmpty) {
      throw ArgumentError('معرّف واسم الصندوق إلزاميان');
    }
    if (currencyCode.trim().isEmpty) {
      throw ArgumentError('رمز العملة إلزامي');
    }
    if (db.cashRegisters.containsKey(id)) {
      throw StateError('الصندوق موجود مسبقاً ($id)');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    final register = CashRegisterState(
      id: id,
      name: name,
      currencyCode: currencyCode,
      balanceMinor: openingBalanceMinor,
      branchId: branchId,
      warehouseId: warehouseId,
      createdAt: at,
    );
    db.cashRegisters[id] = register;
    db.audit.append(
      actor: session.userId,
      action: 'cash-register-created',
      docType: 'cash-register',
      docRef: id,
      payload: {
        'name': name,
        'currencyCode': currencyCode,
        'openingBalanceMinor': openingBalanceMinor,
        'branchId': branchId,
        'warehouseId': warehouseId,
      },
      at: at,
    );
    // T11: الرصيد الافتتاحي يُسجل قيداً متوازناً — مدين الصندوق / دائن رأس
    // المال — لتبقى القوائم المالية مشتقة من القيود حصراً.
    if (openingBalanceMinor > 0) {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'cash-register',
        docId: id,
        lines: [
          JournalLine(
            account: 'cash-$currencyCode-$id',
            debitMinor: openingBalanceMinor,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'رصيد افتتاحي للصندوق $id ($currencyCode)',
          ),
          JournalLine(
            account: 'owner-capital',
            creditMinor: openingBalanceMinor,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'مقابل رأس المال الافتتاحي',
          ),
        ],
      ));
    }
    return register;
  }

  /// جلب صندوق نشط — يرفض غير الموجود أو المعطل.
  CashRegisterState requireActive(String registerId) {
    final r = db.cashRegisters[registerId];
    if (r == null) throw UnknownCashRegisterException(registerId);
    if (r.isDeleted) {
      throw DeletedEntityException('cash-register', registerId, 'صندوق معطل');
    }
    return r;
  }

  /// الصناديق النشطة للفرع (للواجهة والقوائم).
  List<CashRegisterState> activeRegisters({int? branchId}) {
    final list = db.cashRegisters.values
        .where((r) => !r.isDeleted && (branchId == null || r.branchId == branchId))
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// إيداع في صندوق — محاسب/مدير. قيد متوازن: مدين الصندوق / دائن الإيداع.
  CashRegisterState deposit({
    required UserSession session,
    required String registerId,
    required int amountMinor,
    required String memo,
    required DateTime at,
    String account = 'capital-deposit',
  }) {
    Rbac.check(session, Permission.settlePayment);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    final r = requireActive(registerId);
    final updated = r.withBalance(r.balanceMinor + amountMinor);
    db.cashRegisters[registerId] = updated;

    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'cash-deposit',
      docId: registerId,
      lines: [
        JournalLine(
          account: 'cash-${r.currencyCode}-$registerId',
          debitMinor: amountMinor,
          branchId: r.branchId,
          warehouseId: r.warehouseId,
          memo: 'إيداع: $memo',
        ),
        JournalLine(
          account: account,
          creditMinor: amountMinor,
          branchId: r.branchId,
          warehouseId: r.warehouseId,
          memo: 'مقابل إيداع: $memo',
        ),
      ],
    ));

    _appendPayment(
      session: session,
      direction: PaymentDirection.incoming,
      registerId: registerId,
      amountMinor: amountMinor,
      currencyCode: r.currencyCode,
      memo: memo,
      at: at,
    );
    return updated;
  }

  /// تحصيل بيع نقدي داخل عملية POS — بصلاحية البيع نفسها (نمط الكاشير على
  /// نقطة البيع): يرفع رصيد الصندوق ويسجل الدفعة المرتبطة بالفاتورة فقط.
  /// لا قيد يومية هنا — قيد البيع المتوازن يكتبه caller في نفس المعاملة
  /// (تفادي مضاعفة حساب النقد في الدفتر).
  CashRegisterState collectSale({
    required UserSession session,
    required String registerId,
    required int amountMinor,
    required String memo,
    required DateTime at,
    required String invoiceRef,
    int? exchangeRateMicro,
  }) {
    Rbac.check(session, Permission.sell);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    final r = requireActive(registerId);
    final updated = r.withBalance(r.balanceMinor + amountMinor);
    db.cashRegisters[registerId] = updated;
    recordPayment(
      session: session,
      direction: PaymentDirection.incoming,
      registerId: registerId,
      amountMinor: amountMinor,
      currencyCode: r.currencyCode,
      memo: memo,
      at: at,
      invoiceRef: invoiceRef,
      exchangeRateMicro: exchangeRateMicro,
    );
    return updated;
  }

  /// سحب من صندوق — محاسب/مدير، يرفض الرصيد الناقص قبل أي كتابة.
  CashRegisterState withdraw({
    required UserSession session,
    required String registerId,
    required int amountMinor,
    required String memo,
    required DateTime at,
    String account = 'expense-withdrawal',
  }) {
    Rbac.check(session, Permission.settlePayment);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    final r = requireActive(registerId);
    if (r.balanceMinor < amountMinor) {
      throw InsufficientCashException(registerId, amountMinor, r.balanceMinor);
    }
    final updated = r.withBalance(r.balanceMinor - amountMinor);
    db.cashRegisters[registerId] = updated;

    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'cash-withdrawal',
      docId: registerId,
      lines: [
        JournalLine(
          account: account,
          debitMinor: amountMinor,
          branchId: r.branchId,
          warehouseId: r.warehouseId,
          memo: 'سحب: $memo',
        ),
        JournalLine(
          account: 'cash-${r.currencyCode}-$registerId',
          creditMinor: amountMinor,
          branchId: r.branchId,
          warehouseId: r.warehouseId,
          memo: 'مقابل سحب: $memo',
        ),
      ],
    ));

    _appendPayment(
      session: session,
      direction: PaymentDirection.outgoing,
      registerId: registerId,
      amountMinor: amountMinor,
      currencyCode: r.currencyCode,
      memo: memo,
      at: at,
    );
    return updated;
  }

  /// تحويل بين صندوقين (مثال: صندوق ل.س ⇄ صندوق دولار) — المدير حصراً.
  ///
  /// المبلغ يُحدد بعملة الصندوق المصدر، والوصول بعملة الصندوق الهدف عبر
  /// [rateMicro] (وحدة مصغرة هدف لكل وحدة مصغرة مصدر × 1e6). القيود:
  /// قيد خروج متوازن بعملة المصدر + قيد دخول متوازن بعملة الهدف —
  /// كل قيد متوازن بالبناء ولا يُساوى رقمياً بين عملتين مختلفتين.
  ({
    CashRegisterState from,
    CashRegisterState to,
    int amountInMinor,
    int amountOutMinor,
  }) transferBetweenRegisters({
    required UserSession session,
    required String fromRegisterId,
    required String toRegisterId,
    required int amountMinorInFromCurrency,
    required int rateMicro,
    required String memo,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCashRegisters);
    IntAudit.requirePositive(amountMinorInFromCurrency, name: 'amountMinorInFromCurrency');
    if (rateMicro <= 0) {
      throw ArgumentError('سعر الصرف إلزامي وموجب');
    }
    final from = requireActive(fromRegisterId);
    final to = requireActive(toRegisterId);
    if (from.id == to.id) {
      throw ArgumentError('التحويل إلى نفس الصندوق مرفوض');
    }
    if (from.balanceMinor < amountMinorInFromCurrency) {
      throw InsufficientCashException(
          fromRegisterId, amountMinorInFromCurrency, from.balanceMinor);
    }
    final amountInTarget = CurrencyExchange.convertMinor(amountMinorInFromCurrency, rateMicro);
    if (amountInTarget <= 0) {
      throw StateError('المبلغ بعد التحويل صفر — قيمة التحويل مرفوضة');
    }

    // الخروج بعملة المصدر: مدين حساب fx-transfer-out / دائن صندوق المصدر.
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'cash-transfer',
      docId: '$fromRegisterId>$toRegisterId',
      lines: [
        JournalLine(
          account: 'fx-transfer-out',
          debitMinor: amountMinorInFromCurrency,
          branchId: from.branchId,
          warehouseId: from.warehouseId,
          memo: 'تحويل خروج بعملة ${from.currencyCode}: $memo',
        ),
        JournalLine(
          account: 'cash-${from.currencyCode}-$fromRegisterId',
          creditMinor: amountMinorInFromCurrency,
          branchId: from.branchId,
          warehouseId: from.warehouseId,
          memo: 'خصم من صندوق ${from.currencyCode}',
        ),
      ],
    ));
    // الدخول بعملة الهدف: مدين صندوق الهدف / دائن fx-transfer-in.
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'cash-transfer',
      docId: '$fromRegisterId>$toRegisterId',
      lines: [
        JournalLine(
          account: 'cash-${to.currencyCode}-$toRegisterId',
          debitMinor: amountInTarget,
          branchId: to.branchId,
          warehouseId: to.warehouseId,
          memo: 'إضافة إلى صندوق ${to.currencyCode}: $memo',
        ),
        JournalLine(
          account: 'fx-transfer-in',
          creditMinor: amountInTarget,
          branchId: to.branchId,
          warehouseId: to.warehouseId,
          memo: 'تحويل دخول بعملة ${to.currencyCode}',
        ),
      ],
    ));

    final newFrom = from.withBalance(from.balanceMinor - amountMinorInFromCurrency);
    final newTo = to.withBalance(to.balanceMinor + amountInTarget);
    db.cashRegisters[fromRegisterId] = newFrom;
    db.cashRegisters[toRegisterId] = newTo;

    db.audit.append(
      actor: session.userId,
      action: 'cash-transfer',
      docType: 'cash-transfer',
      docRef: '$fromRegisterId>$toRegisterId',
      payload: {
        'amountOutMinor': amountMinorInFromCurrency,
        'fromCurrency': from.currencyCode,
        'amountInMinor': amountInTarget,
        'toCurrency': to.currencyCode,
        'rateMicro': rateMicro,
        'memo': memo,
      },
      at: at,
    );
    return (
      from: newFrom,
      to: newTo,
      amountInMinor: amountInTarget,
      amountOutMinor: amountMinorInFromCurrency,
    );
  }

  /// تسجيل/تحديث سعر صرف معتمد — المدير حصراً.
  void setExchangeRate({
    required UserSession session,
    required String fromCurrency,
    required String toCurrency,
    required int rateMicro,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCashRegisters);
    if (rateMicro <= 0) {
      throw ArgumentError('سعر الصرف بالميكرو موجب حصراً');
    }
    if (fromCurrency.trim().isEmpty || toCurrency.trim().isEmpty) {
      throw ArgumentError('رمزا العملتين إلزاميان');
    }
    db.fxRates['$fromCurrency:$toCurrency'] = rateMicro;
    db.audit.append(
      actor: session.userId,
      action: 'fx-rate-set',
      docType: 'fx-rate',
      docRef: '$fromCurrency:$toCurrency',
      payload: {'rateMicro': rateMicro},
      at: at,
    );
  }

  /// سعر الصرف المعتمد بين عملتين، أو null إن لم يُعتمد بعد.
  int? exchangeRateMicro(String fromCurrency, String toCurrency) {
    if (fromCurrency == toCurrency) return 1000000;
    return db.fxRates['$fromCurrency:$toCurrency'];
  }

  /// تعطيل صندوق (حذف منطقي — القاعدة 2) — المدير حصراً، ويُرفض إن كان رصيده
  /// غير صفري (لا تُهمل أموال حية).
  CashRegisterState deactivateRegister({
    required UserSession session,
    required String registerId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCashRegisters);
    final r = requireActive(registerId);
    if (r.balanceMinor != 0) {
      throw StateError('لا يُعطل صندوق رصيده غير صفري (${r.balanceMinor})');
    }
    final updated = r.withDeletion(SoftDeleteState.deleted(
      deletedAt: at,
      deletedBy: session.userId,
      deletedReason: reason,
    ));
    db.cashRegisters[registerId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'cash-register-deactivated',
      docType: 'cash-register',
      docRef: registerId,
      payload: {'reason': reason},
      at: at,
    );
    return updated;
  }

  /// تسجيل دفعة في جدول الدفعات + سطر تدقيق — تُستدعى من خدمات المبيعات
  /// والمشتريات بعد حركتها الذرّية داخل نفس المعاملة.
  PaymentState recordPayment({
    required UserSession session,
    required PaymentDirection direction,
    required String registerId,
    required int amountMinor,
    required String currencyCode,
    required String memo,
    required DateTime at,
    String? invoiceRef,
    int? exchangeRateMicro,
  }) {
    final p = PaymentState(
      id: 'PAY-${db.nextSequence('payment')}',
      direction: direction,
      registerId: registerId,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      invoiceRef: invoiceRef,
      exchangeRateMicro: exchangeRateMicro,
      memo: memo,
      actor: session.userId,
      at: at,
    );
    db.payments.add(p);
    db.audit.append(
      actor: session.userId,
      action: 'payment-${direction.name}',
      docType: 'payment',
      docRef: p.id,
      payload: {
        'registerId': registerId,
        'amountMinor': amountMinor,
        'currencyCode': currencyCode,
        'invoiceRef': invoiceRef,
        'exchangeRateMicro': exchangeRateMicro,
        'memo': memo,
      },
      at: at,
    );
    return p;
  }

  void _appendPayment({
    required UserSession session,
    required PaymentDirection direction,
    required String registerId,
    required int amountMinor,
    required String currencyCode,
    required String memo,
    required DateTime at,
    String? invoiceRef,
    int? exchangeRateMicro,
  }) {
    recordPayment(
      session: session,
      direction: direction,
      registerId: registerId,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      memo: memo,
      at: at,
      invoiceRef: invoiceRef,
      exchangeRateMicro: exchangeRateMicro,
    );
  }
}
