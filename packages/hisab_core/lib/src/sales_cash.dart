/// المبيعات ونقطة البيع — فواتير متعددة العملات ودفعات مرتبطة بالصناديق.
///
/// واجهة 2026 (تنفيذ مباشر بقرار المالك):
/// - كل فاتورة تحمل `currencyCode` و `exchangeRateMicro` (نسبة التحويل إلى
///   عملة الإبلاغ الأساسية؛ 1000000 = 1:1) — بلا double في أي مسار.
/// - الدفع نقداً يمر عبر صندوق [CashRegisterService]، والدفعات تُسجل في
///   جدول الدفعات المرتبط بالصناديق.
/// - القيد المتوازن بالبناء: بيع نقدي بنفس عملة الصندوق قيد واحد؛ وإن
///   اختلفت العملة يُسجل قيدان متوازنان عبر حساب fx (نمط قيود التحويل).
/// - البيع يأخذ لقطة تكلفة اللحظة في سطر الفاتورة (القرار د4).
/// - بطاقة T11: كل بيع يكتب قيد تكلفة البضاعة المبيعة (COGS) بقيد مستقل
///   متوازن — مدين cogs / دائن inventory بلقطة اللحظة.
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';
import 'inventory_service.dart';
import 'o2c_exceptions.dart';

/// حالة فاتورة البيع.
enum SalesInvoiceStatus { paid, credit, voided }

/// سطر فاتورة بيع — لقطة السعر والتكلفة لحظة البيع.
class SaleLine {
  final String itemId;
  final int qty;
  final int unitPriceMinor;
  final int costSnapshotMinor;

  SaleLine({
    required this.itemId,
    required int qty,
    required int unitPriceMinor,
    required this.costSnapshotMinor,
  })  : qty = IntAudit.requirePositive(qty, name: 'qty'),
        unitPriceMinor = IntAudit.requireIntMoney(unitPriceMinor, name: 'unitPriceMinor');

  int get lineTotalMinor => qty * unitPriceMinor;
}

/// فاتورة بيع — تحمل العملة وسعر الصرف والأبعاد الإلزامية (القاعدة 3).
class SalesInvoiceState {
  final String id;
  final String? customerId;
  final List<SaleLine> lines;
  final String currencyCode;

  /// نسبة التحويل إلى عملة الإبلاغ الأساسية بالميكرو (1000000 = 1:1).
  final int exchangeRateMicro;
  final int branchId;
  final int warehouseId;

  /// صندوق التحصيل للنقد (null للبيع الآجل).
  final String? registerId;
  final int paidMinor;
  final SalesInvoiceStatus status;
  final String createdBy;
  final DateTime createdAt;

  SalesInvoiceState({
    required this.id,
    required this.customerId,
    required List<SaleLine> lines,
    required this.currencyCode,
    required int exchangeRateMicro,
    required this.branchId,
    required this.warehouseId,
    required this.registerId,
    required int paidMinor,
    required this.status,
    required this.createdBy,
    required this.createdAt,
  })  : lines = List.unmodifiable(lines),
        exchangeRateMicro = exchangeRateMicro,
        paidMinor = IntAudit.requireIntMoney(paidMinor, name: 'paidMinor');

  int get totalMinor =>
      lines.fold(0, (acc, l) => acc + l.lineTotalMinor);

  int get remainingMinor => totalMinor - paidMinor;

  SalesInvoiceState withPayment({required int paidMinor, required SalesInvoiceStatus status}) =>
      SalesInvoiceState(
        id: id,
        customerId: customerId,
        lines: lines,
        currencyCode: currencyCode,
        exchangeRateMicro: exchangeRateMicro,
        branchId: branchId,
        warehouseId: warehouseId,
        registerId: registerId,
        paidMinor: paidMinor,
        status: status,
        createdBy: createdBy,
        createdAt: createdAt,
      );
}

/// خدمة المبيعات — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
///
/// 7.3.0+77 (قرار مالك موثق في معايير القبول): البيع أصبح مرتبطاً بمُقفِل
/// الفترات عبر [PeriodLockingService.assertEditable] — أي بيع أو تحصيل
/// على فترة مقفلة يرفض بـ[PeriodClosedException] بدل fail-open السابق،
/// والمُقفِل الافتراضي مستقل حين تُبنى الخدمة بلا مشاركة (اختبارات النواة).
class SalesService {
  final InMemoryDb db;
  final InventoryService inventory;
  final CashRegisterService cash;

  /// مُقفِل الفترات المشترك — يُمرر من AppState ليتقاسم إقفال الفترات
  /// مع بقية الخدمات (المرتجعات والشراء المباشر والمسيورات والإقفال).
  final PeriodLockingService periods;

  SalesService(this.db, this.inventory, this.cash,
      {PeriodLockingService? periods})
      : periods = periods ?? PeriodLockingService();

  /// بيع نقدي عبر صندوق: يصرف المخزون بلقطة التكلفة (د4)، يودع الصندوق،
  /// يسجل فاتورة بحقول العملة وسعر الصرف، ويقفل قيداً متوازناً.
  ///
  /// عملة الفاتورة قد تختلف عن عملة الصندوق متى مُرّر [rateMicro] لسعر
  /// التحويل من عملة الفاتورة إلى عملة الصندوق؛ فيُسجل قيدان متوازنان
  /// (قيد البيع بعملة الفاتورة + قيد التحصيل بعملة الصندوق عبر حساب fx).
  SalesInvoiceState sellCash({
    required UserSession session,
    required List<({String itemId, int qty, int unitPriceMinor})> items,
    required String registerId,
    String currencyCode = 'SYP',
    int exchangeRateMicro = 1000000,
    int rateToRegisterCurrencyMicro = 1000000,
    String? customerId,
    required int branchId,
    required int warehouseId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.sell);
    periods.assertEditable(at);
    if (items.isEmpty) {
      throw ArgumentError('فاتورة بلا أسطر مرفوضة');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    final register = cash.requireActive(registerId);
    IntAudit.requireIntMoney(exchangeRateMicro, name: 'exchangeRateMicro');
    if (exchangeRateMicro <= 0) {
      throw ArgumentError('سعر الصرف يجب أن يكون موجباً');
    }

    // عميل مسجّل: لا كتابة على محذوف منطقياً، وعملة التعاقد تُفرض على كل
    // مستنداته (T8 المدمج من فرع c08-sales-customers-loyalty).
    final customer = customerId == null ? null : db.customers[customerId];
    if (customer != null && customer.isDeleted) {
      throw DeletedEntityException(
          'customer', customerId!, customer.deletion.deletedReason ?? '');
    }
    if (customer != null && customer.currency != currencyCode) {
      throw ContractCurrencyMismatchException(
          customerId!, customer.currency, currencyCode);
    }

    // 1) صرف المخزون بلقطة تكلفة اللحظة (د4) — ورفض الناقص قبل أي كتابة.
    final id = 'INV-${db.nextSequence('sales-invoice')}';
    final lines = <SaleLine>[];
    for (final item in items) {
      final unitCost = inventory.issueForSale(
        itemId: item.itemId,
        qty: item.qty,
        branchId: branchId,
        warehouseId: warehouseId,
        actor: session.userId,
        at: at,
        docRef: id,
      );
      lines.add(SaleLine(
        itemId: item.itemId,
        qty: item.qty,
        unitPriceMinor: item.unitPriceMinor,
        costSnapshotMinor: unitCost,
      ));
    }
    final total = lines.fold(0, (acc, l) => acc + l.lineTotalMinor);
    if (total <= 0) {
      throw StateError('إجمالي الفاتورة صفر — البيع مرفوض');
    }

    // 2) التحصيل في الصندوق — مع تحويل إن اختلفت العملة.
    final sameCurrency = register.currencyCode == currencyCode;
    if (!sameCurrency) {
      if (rateToRegisterCurrencyMicro <= 0) {
        throw ArgumentError('سعر التحويل إلى عملة الصندوق إلزامي عند اختلاف العملة');
      }
    }
    final amountInRegisterCurrency = sameCurrency
        ? total
        : CurrencyExchange.convertMinor(total, rateToRegisterCurrencyMicro);
    if (amountInRegisterCurrency <= 0) {
      throw StateError('قيمة التحصيل بعد التحويل صفر — البيع مرفوض');
    }
    cash.collectSale(
      session: session,
      registerId: registerId,
      amountMinor: amountInRegisterCurrency,
      memo: 'تحصيل بيع نقدي $id',
      at: at,
      invoiceRef: id,
      exchangeRateMicro: sameCurrency ? null : rateToRegisterCurrencyMicro,
    );

    // 3) الفاتورة.
    final invoice = SalesInvoiceState(
      id: id,
      customerId: customerId,
      lines: lines,
      currencyCode: currencyCode,
      exchangeRateMicro: exchangeRateMicro,
      branchId: branchId,
      warehouseId: warehouseId,
      registerId: registerId,
      paidMinor: total,
      status: SalesInvoiceStatus.paid,
      createdBy: session.userId,
      createdAt: at,
    );
    db.salesInvoices[id] = invoice;

    // 4) القيود — متوازنة بالبناء.
    if (sameCurrency) {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'cash-sale',
        docId: id,
        lines: [
          JournalLine(
            account: 'cash-${register.currencyCode}-$registerId',
            debitMinor: total,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'تحصيل بيع نقدي $id (${register.currencyCode})',
          ),
          JournalLine(
            account: 'sales-revenue',
            creditMinor: total,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'إيراد بيع $id (${currencyCode})',
          ),
        ],
      ));
    } else {
      // قيد البيع بعملة الفاتورة.
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'cash-sale',
        docId: id,
        lines: [
          JournalLine(
            account: 'fx-cash-in',
            debitMinor: total,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'تحصيل عبر تحويل عملة لفاتورة $id (${currencyCode})',
          ),
          JournalLine(
            account: 'sales-revenue',
            creditMinor: total,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'إيراد بيع $id (${currencyCode})',
          ),
        ],
      ));
      // قيد التحصيل بعملة الصندوق.
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'cash-sale',
        docId: id,
        lines: [
          JournalLine(
            account: 'cash-${register.currencyCode}-$registerId',
            debitMinor: amountInRegisterCurrency,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'دخول الصندوق $registerId (${register.currencyCode})',
          ),
          JournalLine(
            account: 'fx-cash-in',
            creditMinor: amountInRegisterCurrency,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'مقابل تحويل عملة الفاتورة $currencyCode',
          ),
        ],
      ));
    }

    // T11: قيد تكلفة البضاعة المبيعة — مدين COGS / دائن المخزون بلقطة
    // اللحظة (د4) — قيد مستقل متوازن لا يمس قيد التحصيل.
    final cogsTotal = lines.fold(0, (acc, l) => acc + l.qty * l.costSnapshotMinor);
    if (cogsTotal > 0) {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'cash-sale',
        docId: id,
        lines: [
          JournalLine(
            account: 'cogs',
            debitMinor: cogsTotal,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'تكلفة بضاعة مبيعة $id',
          ),
          JournalLine(
            account: 'inventory',
            creditMinor: cogsTotal,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'مقابل خروج بضاعة من المخزون',
          ),
        ],
      ));
    }

    db.audit.append(
      actor: session.userId,
      action: 'sale-cash',
      docType: 'invoice',
      docRef: id,
      payload: {
        'totalMinor': total,
        'currencyCode': currencyCode,
        'exchangeRateMicro': exchangeRateMicro,
        'registerId': registerId,
        'amountInRegisterMinor': amountInRegisterCurrency,
        'lines': lines
            .map((l) => {'itemId': l.itemId, 'qty': l.qty, 'unitPriceMinor': l.unitPriceMinor})
            .toList(),
      },
      at: at,
    );
    return invoice;
  }

  /// بيع آجل: قيد مدين العملاء / دائن الإيراد بعملة الفاتورة، بلا صندوق.
  SalesInvoiceState sellCredit({
    required UserSession session,
    required List<({String itemId, int qty, int unitPriceMinor})> items,
    required String customerId,
    String currencyCode = 'SYP',
    int exchangeRateMicro = 1000000,
    required int branchId,
    required int warehouseId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.sell);
    periods.assertEditable(at);
    if (items.isEmpty) {
      throw ArgumentError('فاتورة بلا أسطر مرفوضة');
    }
    if (branchId <= 0 || warehouseId <= 0) {
      throw StateError('أبعاد الفرع والمستودع إلزامية (القاعدة 3)');
    }
    IntAudit.requireIntMoney(exchangeRateMicro, name: 'exchangeRateMicro');
    if (exchangeRateMicro <= 0) {
      throw ArgumentError('سعر الصرف يجب أن يكون موجباً');
    }
    // عميل مسجّل: لا بيع آجل على محذوف منطقياً، وعملة التعاقد وحد الائتمان
    // يُفرضان قبل أي كتابة — بالوحدة الصغرى حصراً (T8 المدمج).
    final registered = db.customers[customerId];
    if (registered != null && registered.isDeleted) {
      throw DeletedEntityException(
          'customer', customerId, registered.deletion.deletedReason ?? '');
    }
    if (registered != null && registered.currency != currencyCode) {
      throw ContractCurrencyMismatchException(
          customerId, registered.currency, currencyCode);
    }
    if (registered != null) {
      final requestedCredit =
          items.fold(0, (a, i) => a + i.qty * i.unitPriceMinor);
      final outstanding = TrialBalance.of(db.journalEntries)
          .balanceOf('accounts-receivable-$customerId');
      if (outstanding + requestedCredit > registered.creditLimitMinor) {
        throw CreditLimitExceededException(customerId, outstanding,
            registered.creditLimitMinor, requestedCredit);
      }
    }
    final id = 'INV-${db.nextSequence('sales-invoice')}';
    final lines = <SaleLine>[];
    for (final item in items) {
      final unitCost = inventory.issueForSale(
        itemId: item.itemId,
        qty: item.qty,
        branchId: branchId,
        warehouseId: warehouseId,
        actor: session.userId,
        at: at,
        docRef: id,
      );
      lines.add(SaleLine(
        itemId: item.itemId,
        qty: item.qty,
        unitPriceMinor: item.unitPriceMinor,
        costSnapshotMinor: unitCost,
      ));
    }
    final total = lines.fold(0, (acc, l) => acc + l.lineTotalMinor);
    if (total <= 0) {
      throw StateError('إجمالي الفاتورة صفر — البيع مرفوض');
    }
    final invoice = SalesInvoiceState(
      id: id,
      customerId: customerId,
      lines: lines,
      currencyCode: currencyCode,
      exchangeRateMicro: exchangeRateMicro,
      branchId: branchId,
      warehouseId: warehouseId,
      registerId: null,
      paidMinor: 0,
      status: SalesInvoiceStatus.credit,
      createdBy: session.userId,
      createdAt: at,
    );
    db.salesInvoices[id] = invoice;
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'credit-sale',
      docId: id,
      lines: [
        JournalLine(
          account: 'accounts-receivable-$customerId',
          debitMinor: total,
          branchId: branchId,
          warehouseId: warehouseId,
          memo: 'بيع آجل للعميل $customerId (${currencyCode})',
        ),
        JournalLine(
          account: 'sales-revenue',
          creditMinor: total,
          branchId: branchId,
          warehouseId: warehouseId,
          memo: 'إيراد بيع $id (${currencyCode})',
        ),
      ],
    ));
    // T11: قيد تكلفة البضاعة المبيعة للبيع الآجل أيضاً — مدين COGS / دائن
    // المخزون بلقطة اللحظة (د4).
    final cogsTotal = lines.fold(0, (acc, l) => acc + l.qty * l.costSnapshotMinor);
    if (cogsTotal > 0) {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'credit-sale',
        docId: id,
        lines: [
          JournalLine(
            account: 'cogs',
            debitMinor: cogsTotal,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'تكلفة بضاعة مبيعة آجلاً $id',
          ),
          JournalLine(
            account: 'inventory',
            creditMinor: cogsTotal,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'مقابل خروج بضاعة من المخزون',
          ),
        ],
      ));
    }

    db.audit.append(
      actor: session.userId,
      action: 'sale-credit',
      docType: 'invoice',
      docRef: id,
      payload: {
        'totalMinor': total,
        'currencyCode': currencyCode,
        'exchangeRateMicro': exchangeRateMicro,
        'customerId': customerId,
      },
      at: at,
    );
    return invoice;
  }

  /// تحصيل فاتورة آجلة عبر صندوق — محاسب/مدير، مع تحويل عملة عند الحاجة.
  SalesInvoiceState paySalesInvoice({
    required UserSession session,
    required String invoiceId,
    required String registerId,
    required DateTime at,
    int? rateToRegisterCurrencyMicro,
  }) {
    Rbac.check(session, Permission.settlePayment);
    periods.assertEditable(at);
    final invoice = db.salesInvoices[invoiceId];
    if (invoice == null) {
      throw StateError('فاتورة غير موجودة ($invoiceId)');
    }
    if (invoice.status == SalesInvoiceStatus.voided) {
      throw DeletedEntityException('invoice', invoiceId, 'فاتورة ملغاة');
    }
    if (invoice.status == SalesInvoiceStatus.paid) {
      throw StateError('فاتورة مسددة سابقاً ($invoiceId) — السداد المرحّل يُعكس لا يُعدل');
    }
    final register = cash.requireActive(registerId);
    final remaining = invoice.remainingMinor;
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
      throw StateError('قيمة التحصيل بعد التحويل صفر — السداد مرفوض');
    }

    cash.collectSale(
      session: session,
      registerId: registerId,
      amountMinor: amountInRegisterCurrency,
      memo: 'تحصيل فاتورة آجلة $invoiceId',
      at: at,
      invoiceRef: invoiceId,
      exchangeRateMicro: sameCurrency ? null : rateToRegisterCurrencyMicro,
    );

    if (sameCurrency) {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'invoice-settlement',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'cash-${register.currencyCode}-$registerId',
            debitMinor: remaining,
            branchId: invoice.branchId,
            warehouseId: invoice.warehouseId,
            memo: 'تحصيل $invoiceId (${register.currencyCode})',
          ),
          JournalLine(
            account: 'accounts-receivable-${invoice.customerId}',
            creditMinor: remaining,
            branchId: invoice.branchId,
            warehouseId: invoice.warehouseId,
            memo: 'إغلاق مديونية العميل ${invoice.customerId}',
          ),
        ],
      ));
    } else {
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'invoice-settlement',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'fx-cash-in',
            debitMinor: remaining,
            branchId: invoice.branchId,
            warehouseId: invoice.warehouseId,
            memo: 'تحصيل عبر تحويل عملة لفاتورة $invoiceId (${invoice.currencyCode})',
          ),
          JournalLine(
            account: 'accounts-receivable-${invoice.customerId}',
            creditMinor: remaining,
            branchId: invoice.branchId,
            warehouseId: invoice.warehouseId,
            memo: 'إغلاق مديونية العميل ${invoice.customerId}',
          ),
        ],
      ));
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'invoice-settlement',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'cash-${register.currencyCode}-$registerId',
            debitMinor: amountInRegisterCurrency,
            branchId: invoice.branchId,
            warehouseId: invoice.warehouseId,
            memo: 'دخول الصندوق $registerId (${register.currencyCode})',
          ),
          JournalLine(
            account: 'fx-cash-in',
            creditMinor: amountInRegisterCurrency,
            branchId: invoice.branchId,
            warehouseId: invoice.warehouseId,
            memo: 'مقابل تحويل عملة الفاتورة ${invoice.currencyCode}',
          ),
        ],
      ));
    }

    final paid = invoice.withPayment(
      paidMinor: invoice.totalMinor,
      status: SalesInvoiceStatus.paid,
    );
    db.salesInvoices[invoiceId] = paid;
    db.audit.append(
      actor: session.userId,
      action: 'invoice-settled',
      docType: 'invoice',
      docRef: invoiceId,
      payload: {
        'registerId': registerId,
        'amountInRegisterMinor': amountInRegisterCurrency,
        'rateMicro': rateToRegisterCurrencyMicro,
      },
      at: at,
    );
    return paid;
  }

  /// فواتير فرع محدد (للواجهات والتقارير).
  List<SalesInvoiceState> invoicesOfBranch(int branchId) {
    final list = db.salesInvoices.values
        .where((i) => i.branchId == branchId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }
}
