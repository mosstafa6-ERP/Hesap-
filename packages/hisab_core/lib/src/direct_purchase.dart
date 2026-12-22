/// فاتورة الشراء المباشر — تجاوز دورة P2P كاملة (واجهة 2026 — 6.6.0).
///
/// قرار المالك للتاجر الصغير الذي يشتري بنفسه ويستلم ويسدّد فوراً بلا
/// أمر شراء ولا اعتماد ولا مطابقة ثلاثية:
/// - صلاحية createDirectPurchase: المدير والمحاسب وأمين المخزن — والكاشير
///   محجوب كلياً (حارس المصفوفة يثبت سطح الكاشير حرفاً بحرف).
/// - عملة واحدة لكل فاتورة (تفادي اختلاط عملات الأسطر في القيد — نفس
///   قاعدة أمر الشراء الموثقة).
/// - النقد: سداد فوري من صندوق — نفس العملة قيد واحد متوازن، واختلاف
///   العملة قيدان متوازنان عبر fx-transfer (نمط سداد فاتورة المورد الموثق).
/// - الآجل: دائن مورد — والسداد اللاحق عبر [DirectPurchaseService.payDirectPurchase]
///   بصلاحية settlePayment.
/// - الاستلام يحدّث المتوسط المرجح فوراً بنسخة واحدة (القرار د3) ويختم
///   معلومات آخر شراء أجنبي استرشادياً للعرض (آخر تكلفة بعملة الفاتورة
///   وسعر الصرف المعتمد نحو العملة الأساسية — لا تمس حساب WAC نفسه).
/// - الفترة المقفلة محاسبياً ترفض الإنشاء والسداد معاً برسالة عربية.
/// - المال int حصراً (القاعدة 1)، وكل قيد متوازن بالبناء، وكل كتابة
///   تُسجَّل في سجل التدقيق الإلحاقي (القاعدة 8).
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';
import 'inventory_service.dart';
import 'purchases.dart';

/// نمط السداد لفاتورة الشراء المباشر — نقد فوري أو آجل على المورد.
enum DirectPurchasePaymentMode { cash, credit }

/// فاتورة شراء مباشر — إنشاؤها فعّال فوراً (استلام + قيد) ولا مسودة.
class DirectPurchaseInvoiceState {
  final String id;
  final String supplierId;
  final List<PurchaseLine> lines;

  /// عملة الفاتورة — أسطر الفاتورة كلها بها حصراً.
  final String currencyCode;
  final DirectPurchasePaymentMode paymentMode;

  /// صندوق السداد الفوري (نقد حصراً) — null للآجل.
  final String? cashRegisterId;

  /// المدفوع فوراً بعملة الصندوق (نقد) — صفر للآجل.
  final int paidInRegisterMinor;

  /// سعر التحويل بالميكرو (عملة الفاتورة ← عملة الصندوق) في السداد
  /// الفوري — صفر إذا كانت العملتان نفسا (تحويل 1:1 ضمني).
  final int cashRateToRegisterMicro;

  /// صندوق سداد الآجل اللاحق — null قبل السداد.
  final String? settledRegisterId;

  /// المبلغ المسدَّد بعملة صندوق السداد اللاحق — صفر قبل السداد.
  final int settledInRegisterMinor;

  /// سعر التحويل بالميكرو في سداد الآجل — صفر إذا كانت العملتان نفسا.
  final int settleRateToRegisterMicro;
  final int branchId;
  final int warehouseId;
  final String createdBy;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  DirectPurchaseInvoiceState({
    required this.id,
    required this.supplierId,
    required List<PurchaseLine> lines,
    required this.currencyCode,
    required this.paymentMode,
    this.cashRegisterId,
    this.paidInRegisterMinor = 0,
    this.cashRateToRegisterMicro = 0,
    this.settledRegisterId,
    this.settledInRegisterMinor = 0,
    this.settleRateToRegisterMicro = 0,
    required this.branchId,
    required this.warehouseId,
    required this.createdBy,
    required this.createdAt,
    this.deletion = const SoftDeleteState(),
  }) : lines = List.unmodifiable(lines);

  bool get isDeleted => deletion.isDeleted;

  /// إجمالي الفاتورة بعملة الفاتورة — أسطرها كلها بنفس العملة.
  int get totalMinor => lines.fold(0, (acc, l) => acc + l.lineTotalMinor);

  /// هل سُددت بالكامل؟ النقدية مسددة عند الإنشاء، والآجل بعد سدادها.
  bool get isSettled =>
      paymentMode == DirectPurchasePaymentMode.cash ||
      settledRegisterId != null;

  /// وصف عربي مختصر لنمط السداد — للبطاقات والتقارير.
  String get paymentModeLabel =>
      paymentMode == DirectPurchasePaymentMode.cash ? 'نقد فوري' : 'آجل';

  DirectPurchaseInvoiceState withSettlement({
    required String registerId,
    required int amountInRegisterMinor,
    required int rateToRegisterMicro,
  }) =>
      DirectPurchaseInvoiceState(
        id: id,
        supplierId: supplierId,
        lines: lines,
        currencyCode: currencyCode,
        paymentMode: paymentMode,
        cashRegisterId: cashRegisterId,
        paidInRegisterMinor: paidInRegisterMinor,
        cashRateToRegisterMicro: cashRateToRegisterMicro,
        settledRegisterId: registerId,
        settledInRegisterMinor: amountInRegisterMinor,
        settleRateToRegisterMicro: rateToRegisterMicro,
        branchId: branchId,
        warehouseId: warehouseId,
        createdBy: createdBy,
        createdAt: createdAt,
        deletion: deletion,
      );
}

/// خدمة الشراء المباشر — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class DirectPurchaseService {
  final InMemoryDb db;
  final InventoryService inventory;
  final CashRegisterService cash;

  /// قفل الفترات — الفترة المقفلة محاسبياً ترفض الإنشاء والسداد معاً.
  final PeriodLockingService periods;

  DirectPurchaseService(
    this.db,
    this.inventory,
    this.cash, {
    PeriodLockingService? periods,
  }) : periods = periods ?? PeriodLockingService();

  /// إنشاء فاتورة شراء مباشر: استلام فوري بتحديث المتوسط المرجح (د3)
  /// وقيد متوازن وسداد نقدي اختياري — الكاشير محجوب عبر المصفوفة.
  DirectPurchaseInvoiceState createDirectPurchase({
    required UserSession session,
    required String supplierId,
    required List<({String itemId, int qty, int unitCostMinor})> items,
    required String currencyCode,
    required DirectPurchasePaymentMode paymentMode,
    String? registerId,
    int? rateToRegisterCurrencyMicro,
    required int branchId,
    required int warehouseId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.createDirectPurchase);
    periods.assertEditable(at);
    if (supplierId.trim().isEmpty) {
      throw ArgumentError('معرّف المورد إلزامي');
    }
    if (items.isEmpty) {
      throw ArgumentError('فاتورة شراء مباشر بلا أسطر مرفوض');
    }
    if (currencyCode.trim().isEmpty) {
      throw ArgumentError('عملة الفاتورة إلزامية');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    final lines = items
        .map((i) => PurchaseLine(
              itemId: i.itemId,
              qty: i.qty,
              unitCostMinor: i.unitCostMinor,
            ))
        .toList();
    final total = lines.fold(0, (acc, l) => acc + l.lineTotalMinor);

    // تحضير السداد النقدي قبل أي كتابة — الرصيد الناقص يُرفض قبل البدء.
    String? register;
    var amountInRegister = 0;
    var rateToRegister = 0;
    if (paymentMode == DirectPurchasePaymentMode.cash) {
      if (registerId == null || registerId.trim().isEmpty) {
        throw ArgumentError('السداد النقدي يتطلب صندوقاً — اختر الصندوق أولاً');
      }
      final r = cash.requireActive(registerId);
      if (r.currencyCode == currencyCode) {
        amountInRegister = total;
      } else {
        final rate = rateToRegisterCurrencyMicro ??
            cash.exchangeRateMicro(currencyCode, r.currencyCode);
        if (rate == null) {
          throw ArgumentError(
              'لا يوجد سعر صرف معتمد $currencyCode→${r.currencyCode} — اعتمد السعر أولاً');
        }
        rateToRegister = rate;
        amountInRegister = CurrencyExchange.convertMinor(total, rate);
      }
      if (amountInRegister <= 0) {
        throw StateError('قيمة السداد بعد التحويل صفر — مرفوض');
      }
      if (r.balanceMinor < amountInRegister) {
        throw InsufficientCashException(
            registerId, amountInRegister, r.balanceMinor);
      }
      register = registerId;
    }

    final id = 'DP-${db.nextSequence('direct-purchase')}';

    // الاستلام الفوري: المتوسط المرجح يتحدث فوراً (د3)، وختم آخر شراء
    // أجنبي استرشادي عندما تكون عملة الفاتورة مخالفة للعملة الأساسية.
    final base = db.baseCurrencyCode;
    final foreign = currencyCode != base;
    final rateToBase = foreign ? cash.exchangeRateMicro(currencyCode, base) : null;
    for (final l in lines) {
      inventory.receive(
        itemId: l.itemId,
        qty: l.qty,
        unitCostMinor: l.unitCostMinor,
        currency: currencyCode,
        branchId: branchId,
        warehouseId: warehouseId,
        actor: session.userId,
        at: at,
        docType: 'direct-purchase',
        docRef: id,
        foreignCostMinor: foreign ? l.unitCostMinor : 0,
        foreignRateMicro: foreign ? (rateToBase ?? 0) : 0,
      );
    }

    if (paymentMode == DirectPurchasePaymentMode.cash) {
      final reg = register!;
      final r = db.cashRegisters[reg]!;
      db.cashRegisters[reg] =
          r.withBalance(r.balanceMinor - amountInRegister);
      if (r.currencyCode == currencyCode) {
        db.journalEntries.add(JournalEntry.balanced(
          id: 'JE-${db.nextSequence('journal')}',
          at: at,
          docType: 'direct-purchase',
          docId: id,
          lines: [
            JournalLine(
              account: 'inventory',
              debitMinor: total,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'شراء مباشر $id من ${supplierId.trim()} ($currencyCode)',
            ),
            JournalLine(
              account: 'cash-${r.currencyCode}-$reg',
              creditMinor: total,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'سداد فوري من صندوق $reg (${r.currencyCode})',
            ),
          ],
        ));
      } else {
        db.journalEntries.add(JournalEntry.balanced(
          id: 'JE-${db.nextSequence('journal')}',
          at: at,
          docType: 'direct-purchase',
          docId: id,
          lines: [
            JournalLine(
              account: 'inventory',
              debitMinor: total,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'شراء مباشر $id من ${supplierId.trim()} ($currencyCode)',
            ),
            JournalLine(
              account: 'fx-transfer-out',
              creditMinor: total,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'مقابل تحويل عملة الفاتورة $currencyCode',
            ),
          ],
        ));
        db.journalEntries.add(JournalEntry.balanced(
          id: 'JE-${db.nextSequence('journal')}',
          at: at,
          docType: 'direct-purchase',
          docId: id,
          lines: [
            JournalLine(
              account: 'fx-transfer-in',
              debitMinor: amountInRegister,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'مقابل تحويل عملة الصندوق ${r.currencyCode}',
            ),
            JournalLine(
              account: 'cash-${r.currencyCode}-$reg',
              creditMinor: amountInRegister,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'سداد فوري من صندوق $reg (${r.currencyCode})',
            ),
          ],
        ));
      }
      cash.recordPayment(
        session: session,
        direction: PaymentDirection.outgoing,
        registerId: reg,
        amountMinor: amountInRegister,
        currencyCode: r.currencyCode,
        memo: 'سداد فوري لفاتورة شراء مباشر $id',
        at: at,
        invoiceRef: id,
        exchangeRateMicro: rateToRegister > 0 ? rateToRegister : null,
      );
    } else {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'direct-purchase',
        docId: id,
        lines: [
          JournalLine(
            account: 'inventory',
            debitMinor: total,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'شراء مباشر $id من ${supplierId.trim()} ($currencyCode)',
          ),
          JournalLine(
            account: 'accounts-payable-${supplierId.trim()}',
            creditMinor: total,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'دائن مورد ${supplierId.trim()} — شراء آجل ($currencyCode)',
          ),
        ],
      ));
    }

    final invoice = DirectPurchaseInvoiceState(
      id: id,
      supplierId: supplierId.trim(),
      lines: lines,
      currencyCode: currencyCode,
      paymentMode: paymentMode,
      cashRegisterId: register,
      paidInRegisterMinor: amountInRegister,
      cashRateToRegisterMicro: rateToRegister,
      branchId: branchId,
      warehouseId: warehouseId,
      createdBy: session.userId,
      createdAt: at,
    );
    db.directPurchaseInvoices[id] = invoice;
    db.audit.append(
      actor: session.userId,
      action: 'direct-purchase-created',
      docType: 'direct-purchase',
      docRef: id,
      payload: {
        'supplierId': supplierId.trim(),
        'totalMinor': total,
        'currencyCode': currencyCode,
        'paymentMode': paymentMode.name,
        'registerId': register,
        'amountInRegisterMinor': amountInRegister,
        'rateToRegisterMicro': rateToRegister,
        'lines': lines
            .map((l) => {'itemId': l.itemId, 'qty': l.qty, 'unitCostMinor': l.unitCostMinor})
            .toList(),
      },
      at: at,
    );
    return invoice;
  }

  /// سداد فاتورة آجل عبر صندوق — محاسب/مدير؛ يرفض الرصيد الناقص قبل
  /// الكتابة ويدعم الدفع بعملة مخالفة عبر سعر صرف معتمد (نمط سداد
  /// فاتورة المورد الموثق: قيدان متوازنان عبر fx-transfer).
  DirectPurchaseInvoiceState payDirectPurchase({
    required UserSession session,
    required String invoiceId,
    required String registerId,
    required DateTime at,
    int? rateToRegisterCurrencyMicro,
  }) {
    Rbac.check(session, Permission.settlePayment);
    periods.assertEditable(at);
    final invoice = _requireActiveInvoice(invoiceId);
    if (invoice.paymentMode == DirectPurchasePaymentMode.cash) {
      throw StateError('فاتورة نقدية سُددت عند الشراء — لا سداد ثانٍ ($invoiceId)');
    }
    if (invoice.isSettled) {
      throw StateError('فاتورة مسددة سابقاً ($invoiceId) — المرحَّل يُعكس لا يُعدل');
    }
    final register = cash.requireActive(registerId);
    final remaining = invoice.totalMinor;
    final sameCurrency = register.currencyCode == invoice.currencyCode;
    if (!sameCurrency) {
      final rate = rateToRegisterCurrencyMicro ??
          cash.exchangeRateMicro(invoice.currencyCode, register.currencyCode);
      if (rate == null) {
        throw ArgumentError(
            'لا يوجد سعر صرف معتمد ${invoice.currencyCode}→${register.currencyCode} — اعتمد السعر أولاً');
      }
      rateToRegisterCurrencyMicro = rate;
    }
    final amountInRegisterCurrency = sameCurrency
        ? remaining
        : CurrencyExchange.convertMinor(remaining, rateToRegisterCurrencyMicro!);
    if (amountInRegisterCurrency <= 0) {
      throw StateError('قيمة السداد بعد التحويل صفر — مرفوض');
    }
    if (register.balanceMinor < amountInRegisterCurrency) {
      throw InsufficientCashException(
          registerId, amountInRegisterCurrency, register.balanceMinor);
    }
    db.cashRegisters[registerId] =
        register.withBalance(register.balanceMinor - amountInRegisterCurrency);

    if (sameCurrency) {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'direct-purchase-settlement',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'accounts-payable-${invoice.supplierId}',
            debitMinor: remaining,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'سداد شراء مباشر $invoiceId (${invoice.currencyCode})',
          ),
          JournalLine(
            account: 'cash-${register.currencyCode}-$registerId',
            creditMinor: remaining,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'دفع من صندوق $registerId (${register.currencyCode})',
          ),
        ],
      ));
    } else {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'direct-purchase-settlement',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'accounts-payable-${invoice.supplierId}',
            debitMinor: remaining,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'سداد شراء مباشر $invoiceId (${invoice.currencyCode})',
          ),
          JournalLine(
            account: 'fx-transfer-out',
            creditMinor: remaining,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'مقابل تحويل عملة الفاتورة ${invoice.currencyCode}',
          ),
        ],
      ));
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'direct-purchase-settlement',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'fx-transfer-in',
            debitMinor: amountInRegisterCurrency,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'مقابل تحويل عملة الصندوق ${register.currencyCode}',
          ),
          JournalLine(
            account: 'cash-${register.currencyCode}-$registerId',
            creditMinor: amountInRegisterCurrency,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'دفع من صندوق $registerId (${register.currencyCode})',
          ),
        ],
      ));
    }

    cash.recordPayment(
      session: session,
      direction: PaymentDirection.outgoing,
      registerId: registerId,
      amountMinor: amountInRegisterCurrency,
      currencyCode: register.currencyCode,
      memo: 'سداد فاتورة شراء مباشر آجلة $invoiceId',
      at: at,
      invoiceRef: invoiceId,
      exchangeRateMicro: rateToRegisterCurrencyMicro,
    );

    final settled = invoice.withSettlement(
      registerId: registerId,
      amountInRegisterMinor: amountInRegisterCurrency,
      rateToRegisterMicro: sameCurrency ? 0 : rateToRegisterCurrencyMicro!,
    );
    db.directPurchaseInvoices[invoiceId] = settled;
    db.audit.append(
      actor: session.userId,
      action: 'direct-purchase-settled',
      docType: 'direct-purchase',
      docRef: invoiceId,
      payload: {
        'registerId': registerId,
        'amountInRegisterMinor': amountInRegisterCurrency,
        'rateMicro': sameCurrency ? 0 : rateToRegisterCurrencyMicro,
      },
      at: at,
    );
    return settled;
  }

  DirectPurchaseInvoiceState _requireActiveInvoice(String invoiceId) {
    final invoice = db.directPurchaseInvoices[invoiceId];
    if (invoice == null) {
      throw StateError('فاتورة شراء مباشر غير موجودة ($invoiceId)');
    }
    if (invoice.isDeleted) {
      throw DeletedEntityException(
          'direct-purchase', invoiceId, invoice.deletion.deletedReason ?? '');
    }
    return invoice;
  }
}
