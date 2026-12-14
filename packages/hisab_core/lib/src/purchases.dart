/// دورة المشتريات P2P — أمر شراء ← اعتماد ← استلام ← فاتورة مورد ← سداد.
///
/// واجهة 2026 (تنفيذ مباشر بقرار المالك) على النمط الموثق لT7:
/// - الأوامر بأربع حالات إلزامية: draft → approved → received → invoiced،
///   والانتقال للخلف مرفوض (المرحَّل يُعكس لا يُعدل — القاعدة 8).
/// - الاستلام يحدّث التكلفة بالمتوسط المرجح فوراً بنسخة واحدة (القرار د3).
/// - فاتورة المورد وسدادها عبر الصناديق متعددة العملات، والسداد المرحَّل
///   يُعكس ولا يُعدل.
/// - العملة واحدة لكل أمر شراء (تفادي اختلاط عملات الأسطر في القيد).
/// - الرفض في طبقة الخدمة عبر Rbac (البند 9)، والمال int حصراً (القاعدة 1).
/// - بطاقة T9: المطابقة الثلاثية (PO ↔ GRN ↔ الإجمالي المعلن) حاجز قبل
///   اعتماد الفاتورة وقبل السداد، وفارق المشتريات المسموح بحساب مخصص.
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';
import 'inventory_service.dart';
import 'three_way_match.dart';

/// حالة أمر الشراء — تقدم للأمام حصراً.
enum PurchaseOrderStatus { draft, approved, received, invoiced, cancelled }

/// حالة فاتورة المورد.
enum SupplierInvoiceStatus { unpaid, partial, paid }

/// سطر أمر شراء.
class PurchaseLine {
  final String itemId;
  final int qty;
  final int unitCostMinor;

  PurchaseLine({
    required this.itemId,
    required int qty,
    required int unitCostMinor,
  })  : qty = IntAudit.requirePositive(qty, name: 'qty'),
        unitCostMinor = IntAudit.requireIntMoney(unitCostMinor, name: 'unitCostMinor');

  int get lineTotalMinor => qty * unitCostMinor;
}

/// أمر شراء — بُعدا الفرع والمستودع إلزاميان (القاعدة 3).
class PurchaseOrderState {
  final String id;
  final String supplierId;
  final List<PurchaseLine> lines;
  final String currencyCode;
  final PurchaseOrderStatus status;
  final int branchId;
  final int warehouseId;
  final String createdBy;
  final DateTime createdAt;
  final String? approvedBy;
  final DateTime? approvedAt;
  final SoftDeleteState deletion;

  PurchaseOrderState({
    required this.id,
    required this.supplierId,
    required List<PurchaseLine> lines,
    required this.currencyCode,
    required this.status,
    required this.branchId,
    required this.warehouseId,
    required this.createdBy,
    required this.createdAt,
    this.approvedBy,
    this.approvedAt,
    this.deletion = const SoftDeleteState(),
  }) : lines = List.unmodifiable(lines);

  bool get isDeleted => deletion.isDeleted;

  int get totalMinor => lines.fold(0, (acc, l) => acc + l.lineTotalMinor);

  PurchaseOrderState withStatus(
    PurchaseOrderStatus status, {
    String? approvedBy,
    DateTime? approvedAt,
  }) =>
      PurchaseOrderState(
        id: id,
        supplierId: supplierId,
        lines: lines,
        currencyCode: currencyCode,
        status: status,
        branchId: branchId,
        warehouseId: warehouseId,
        createdBy: createdBy,
        createdAt: createdAt,
        approvedBy: approvedBy ?? this.approvedBy,
        approvedAt: approvedAt ?? this.approvedAt,
        deletion: deletion,
      );
}

/// سند استلام بضاعة.
class GoodsReceiptState {
  final String id;
  final String poId;
  final List<PurchaseLine> lines;
  final String currencyCode;
  final int branchId;
  final int warehouseId;
  final String receivedBy;
  final DateTime receivedAt;

  GoodsReceiptState({
    required this.id,
    required this.poId,
    required List<PurchaseLine> lines,
    required this.currencyCode,
    required this.branchId,
    required this.warehouseId,
    required this.receivedBy,
    required this.receivedAt,
  }) : lines = List.unmodifiable(lines);

  int get totalMinor => lines.fold(0, (acc, l) => acc + l.lineTotalMinor);
}

/// فاتورة مورد.
class SupplierInvoiceState {
  final String id;
  final String poId;
  final String grnId;
  final String supplierId;
  final int totalMinor;
  final String currencyCode;
  final int paidMinor;
  final SupplierInvoiceStatus status;
  final DateTime createdAt;
  final String createdBy;

  SupplierInvoiceState({
    required this.id,
    required this.poId,
    required this.grnId,
    required this.supplierId,
    required int totalMinor,
    required this.currencyCode,
    required int paidMinor,
    required this.status,
    required this.createdAt,
    required this.createdBy,
  })  : totalMinor = IntAudit.requireIntMoney(totalMinor, name: 'totalMinor'),
        paidMinor = IntAudit.requireIntMoney(paidMinor, name: 'paidMinor');

  int get remainingMinor => totalMinor - paidMinor;

  SupplierInvoiceState withPayment({required int paidMinor, required SupplierInvoiceStatus status}) =>
      SupplierInvoiceState(
        id: id,
        poId: poId,
        grnId: grnId,
        supplierId: supplierId,
        totalMinor: totalMinor,
        currencyCode: currencyCode,
        paidMinor: paidMinor,
        status: status,
        createdAt: createdAt,
        createdBy: createdBy,
      );
}

/// خدمة المشتريات — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class PurchasesService {
  final InMemoryDb db;
  final InventoryService inventory;
  final CashRegisterService cash;

  PurchasesService(this.db, this.inventory, this.cash);

  /// إنشاء أمر شراء — أمين المخزن حصراً (صلاحية createPurchase).
  PurchaseOrderState createPurchaseOrder({
    required UserSession session,
    required String supplierId,
    required List<({String itemId, int qty, int unitCostMinor})> items,
    required String currencyCode,
    required int branchId,
    required int warehouseId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.createPurchase);
    if (supplierId.trim().isEmpty) {
      throw ArgumentError('معرّف المورد إلزامي');
    }
    if (items.isEmpty) {
      throw ArgumentError('أمر شراء بلا أسطر مرفوض');
    }
    if (currencyCode.trim().isEmpty) {
      throw ArgumentError('عملة أمر الشراء إلزامية');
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
    final id = 'PO-${db.nextSequence('purchase-order')}';
    final po = PurchaseOrderState(
      id: id,
      supplierId: supplierId,
      lines: lines,
      currencyCode: currencyCode,
      status: PurchaseOrderStatus.draft,
      branchId: branchId,
      warehouseId: warehouseId,
      createdBy: session.userId,
      createdAt: at,
    );
    db.purchaseOrders[id] = po;
    db.audit.append(
      actor: session.userId,
      action: 'purchase-order-created',
      docType: 'purchase-order',
      docRef: id,
      payload: {
        'supplierId': supplierId,
        'totalMinor': po.totalMinor,
        'currencyCode': currencyCode,
        'lines': lines
            .map((l) => {'itemId': l.itemId, 'qty': l.qty, 'unitCostMinor': l.unitCostMinor})
            .toList(),
      },
      at: at,
    );
    return po;
  }

  /// اعتماد أمر الشراء — المدير حصراً (صلاحية approvePurchaseOrder، القرار د17).
  PurchaseOrderState approvePurchaseOrder({
    required UserSession session,
    required String poId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.approvePurchaseOrder);
    final po = _requireActiveOrder(poId);
    if (po.status != PurchaseOrderStatus.draft) {
      throw StateError('لا يُعتمد أمر بحالة ${po.status.name} — الاعتماد من المسودة حصراً');
    }
    final approved = po.withStatus(
      PurchaseOrderStatus.approved,
      approvedBy: session.userId,
      approvedAt: at,
    );
    db.purchaseOrders[poId] = approved;
    db.audit.append(
      actor: session.userId,
      action: 'purchase-order-approved',
      docType: 'purchase-order',
      docRef: poId,
      payload: {'totalMinor': po.totalMinor, 'currencyCode': po.currencyCode},
      at: at,
    );
    return approved;
  }

  /// استلام البضاعة — أمين المخزن حصراً؛ يحدّث المخزون والتكلفة فوراً (د3)
  /// ويسجل قيد متوازن: مدين المخزون / دائن بضاعة قيد الفوترة (GRNI).
  ({
    PurchaseOrderState po,
    GoodsReceiptState grn,
  }) receiveGoods({
    required UserSession session,
    required String poId,
    required DateTime at,
    List<({String itemId, int qty, int unitCostMinor})>? overrides,
  }) {
    Rbac.check(session, Permission.createPurchase);
    final po = _requireActiveOrder(poId);
    if (po.status != PurchaseOrderStatus.approved) {
      throw StateError('لا يُستلم إلا أمر معتمد — الحالة الحالية ${po.status.name}');
    }
    final lines = (overrides ?? po.lines
            .map((l) => (
                  itemId: l.itemId,
                  qty: l.qty,
                  unitCostMinor: l.unitCostMinor,
                ))
            .toList())
        .map((i) => PurchaseLine(
              itemId: i.itemId,
              qty: i.qty,
              unitCostMinor: i.unitCostMinor,
            ))
        .toList();
    if (lines.isEmpty) {
      throw ArgumentError('استلام بلا أسطر مرفوض');
    }

    final grnId = 'GRN-${db.nextSequence('goods-receipt')}';
    var receivedValue = 0;
    for (final l in lines) {
      inventory.receive(
        itemId: l.itemId,
        qty: l.qty,
        unitCostMinor: l.unitCostMinor,
        currency: po.currencyCode,
        branchId: po.branchId,
        warehouseId: po.warehouseId,
        actor: session.userId,
        at: at,
        docType: 'goods-receipt',
        docRef: grnId,
      );
      receivedValue += l.lineTotalMinor;
    }

    final grn = GoodsReceiptState(
      id: grnId,
      poId: poId,
      lines: lines,
      currencyCode: po.currencyCode,
      branchId: po.branchId,
      warehouseId: po.warehouseId,
      receivedBy: session.userId,
      receivedAt: at,
    );
    db.goodsReceipts[grnId] = grn;
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'goods-receipt',
      docId: grnId,
      lines: [
        JournalLine(
          account: 'inventory',
          debitMinor: receivedValue,
          branchId: po.branchId,
          warehouseId: po.warehouseId,
          memo: 'استلام بضاعة $grnId (${po.currencyCode})',
        ),
        JournalLine(
          account: 'goods-received-not-invoiced',
          creditMinor: receivedValue,
          branchId: po.branchId,
          warehouseId: po.warehouseId,
          memo: 'بضاعة قيد الفوترة من المورد ${po.supplierId}',
        ),
      ],
    ));
    db.purchaseOrders[poId] = po.withStatus(PurchaseOrderStatus.received);
    db.audit.append(
      actor: session.userId,
      action: 'goods-received',
      docType: 'goods-receipt',
      docRef: grnId,
      payload: {
        'poId': poId,
        'receivedValueMinor': receivedValue,
        'currencyCode': po.currencyCode,
      },
      at: at,
    );
    return (po: db.purchaseOrders[poId]!, grn: grn);
  }

  /// فاتورة مورد على أمر مستلَم — محاسب/مدير؛ تحوّل GRNI إلى دائن مورد.
  ///
  /// بطاقة T9: قبل الإنشاء تُفرض المطابقة الثلاثية (PO ↔ GRN ↔ الإجمالي
  /// المعلن). [declaredTotalMinor] الإجمالي المعلن من وثيقة المورد —
  /// الافتراضي إجمالي المستلَم؛ [totalToleranceBps] سماح فارق الإجمالي بنقاط
  /// الأساس (الافتراضي صفر — مطابقة حازمة). الفاتورة المحجوبة لا تُنشأ إطلاقاً.
  SupplierInvoiceState createSupplierInvoice({
    required UserSession session,
    required String poId,
    required DateTime at,
    int? declaredTotalMinor,
    int totalToleranceBps = 0,
  }) {
    Rbac.check(session, Permission.createSupplierInvoice);
    final po = _requireActiveOrder(poId);
    if (po.status != PurchaseOrderStatus.received) {
      throw StateError('لا تُفوتر إلا أوامر مستلمة — الحالة الحالية ${po.status.name}');
    }
    final grns = db.goodsReceipts.values.where((g) => g.poId == poId).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    if (grns.isEmpty) {
      throw StateError('لا سند استلام لأمر الشراء ($poId)');
    }
    final grn = grns.last;
    final total = declaredTotalMinor ?? grn.totalMinor;
    final match = ThreeWayMatcher.match(
      po: po,
      grn: grn,
      declaredInvoiceTotalMinor: total,
      totalToleranceBps: totalToleranceBps,
    );
    if (match.isBlocked) {
      throw InvoiceMismatchException(match);
    }
    final id = 'SI-${db.nextSequence('supplier-invoice')}';
    final invoice = SupplierInvoiceState(
      id: id,
      poId: poId,
      grnId: grn.id,
      supplierId: po.supplierId,
      totalMinor: total,
      currencyCode: po.currencyCode,
      paidMinor: 0,
      status: SupplierInvoiceStatus.unpaid,
      createdAt: at,
      createdBy: session.userId,
    );
    db.supplierInvoices[id] = invoice;
    // GRNI يُرحَّل بقيمة المستلَم الفعلية، ودائن المورد بالإجمالي المعلن،
    // والفارق المسموح يمتصه حساب فارق المشتريات — القيد متوازن بناءً.
    final grnValue = grn.totalMinor;
    final varianceMinor = total - grnValue;
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'supplier-invoice',
      docId: id,
      lines: [
        JournalLine(
          account: 'goods-received-not-invoiced',
          debitMinor: grnValue,
          branchId: po.branchId,
          warehouseId: po.warehouseId,
          memo: 'ترحيل GRNI ${grn.id} إلى فاتورة مورد',
        ),
        JournalLine(
          account: 'accounts-payable-${po.supplierId}',
          creditMinor: total,
          branchId: po.branchId,
          warehouseId: po.warehouseId,
          memo: 'دائن مورد ${po.supplierId} (${po.currencyCode})',
        ),
        if (varianceMinor > 0)
          JournalLine(
            account: 'purchase-variance',
            debitMinor: varianceMinor,
            branchId: po.branchId,
            warehouseId: po.warehouseId,
            memo: 'فارق مشتريات: الإجمالي المعلن أعلى من المستلَم',
          ),
        if (varianceMinor < 0)
          JournalLine(
            account: 'purchase-variance',
            creditMinor: -varianceMinor,
            branchId: po.branchId,
            warehouseId: po.warehouseId,
            memo: 'فارق مشتريات: الإجمالي المعلن أقل من المستلَم',
          ),
      ],
    ));
    db.purchaseOrders[poId] = po.withStatus(PurchaseOrderStatus.invoiced);
    db.audit.append(
      actor: session.userId,
      action: 'supplier-invoice-created',
      docType: 'supplier-invoice',
      docRef: id,
      payload: {
        'poId': poId,
        'grnId': grn.id,
        'totalMinor': total,
        'currencyCode': po.currencyCode,
      },
      at: at,
    );
    return invoice;
  }

  /// سداد فاتورة مورد عبر صندوق — محاسب/مدير؛ يرفض الرصيد الناقص قبل
  /// الكتابة، ويدعم الدفع بعملة مخالفة عبر سعر صرف معتمد.
  SupplierInvoiceState paySupplierInvoice({
    required UserSession session,
    required String invoiceId,
    required String registerId,
    required DateTime at,
    int? rateToRegisterCurrencyMicro,
  }) {
    Rbac.check(session, Permission.settlePayment);
    final invoice = db.supplierInvoices[invoiceId];
    if (invoice == null) {
      throw StateError('فاتورة مورد غير موجودة ($invoiceId)');
    }
    if (invoice.status == SupplierInvoiceStatus.paid) {
      throw StateError('فاتورة مسددة سابقاً ($invoiceId) — المرحَّل يُعكس لا يُعدل');
    }
    // T9 دفاع معمّق: لا سداد قبل اجتياز المطابقة الثلاثية للحالة الراهنة.
    final po = db.purchaseOrders[invoice.poId];
    final grn = db.goodsReceipts[invoice.grnId];
    if (po != null && grn != null) {
      final match = ThreeWayMatcher.match(
        po: po,
        grn: grn,
        declaredInvoiceTotalMinor: invoice.totalMinor,
      );
      if (match.isBlocked) {
        throw InvoiceMismatchException(match);
      }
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
      throw StateError('قيمة السداد بعد التحويل صفر — مرفوض');
    }

    // السحب من الصندوق (يرفض الناقص) — لكن بلا قيد سحب حرّ: نضبط القيد
    // يدوياً هنا بعملة الصندوق، فنسحب الرصيد فقط ثم نسجل القيد المتوازن.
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
        docType: 'supplier-payment',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'accounts-payable-${invoice.supplierId}',
            debitMinor: remaining,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'سداد فاتورة مورد $invoiceId (${invoice.currencyCode})',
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
        docType: 'supplier-payment',
        docId: invoiceId,
        lines: [
          JournalLine(
            account: 'accounts-payable-${invoice.supplierId}',
            debitMinor: remaining,
            branchId: register.branchId,
            warehouseId: register.warehouseId,
            memo: 'سداد فاتورة مورد $invoiceId (${invoice.currencyCode})',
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
        docType: 'supplier-payment',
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
      memo: 'سداد فاتورة مورد $invoiceId',
      at: at,
      invoiceRef: invoiceId,
      exchangeRateMicro: rateToRegisterCurrencyMicro,
    );

    final status = SupplierInvoiceStatus.paid;
    final updated = invoice.withPayment(paidMinor: invoice.totalMinor, status: status);
    db.supplierInvoices[invoiceId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'supplier-invoice-paid',
      docType: 'supplier-invoice',
      docRef: invoiceId,
      payload: {
        'registerId': registerId,
        'amountInRegisterMinor': amountInRegisterCurrency,
        'rateMicro': rateToRegisterCurrencyMicro,
      },
      at: at,
    );
    return updated;
  }

  /// إلغاء أمر شراء مسودة — أمين المخزن أو المدير (حذف منطقي — القاعدة 2).
  PurchaseOrderState cancelPurchaseOrder({
    required UserSession session,
    required String poId,
    required String reason,
    required DateTime at,
  }) {
    if (session.role != Role.manager && session.role != Role.warehouseKeeper) {
      Rbac.check(session, Permission.createPurchase);
    }
    final po = _requireActiveOrder(poId);
    if (po.status != PurchaseOrderStatus.draft) {
      throw StateError('لا يُلغى إلا أمر مسودة — الحالة الحالية ${po.status.name}');
    }
    final cancelled = po.withStatus(PurchaseOrderStatus.cancelled).copyDeletion(
          SoftDeleteState.deleted(
            deletedAt: at,
            deletedBy: session.userId,
            deletedReason: reason,
          ),
        );
    db.purchaseOrders[poId] = cancelled;
    db.audit.append(
      actor: session.userId,
      action: 'purchase-order-cancelled',
      docType: 'purchase-order',
      docRef: poId,
      payload: {'reason': reason},
      at: at,
    );
    return cancelled;
  }

  PurchaseOrderState _requireActiveOrder(String poId) {
    final po = db.purchaseOrders[poId];
    if (po == null) throw StateError('أمر شراء غير موجود ($poId)');
    if (po.isDeleted) {
      throw DeletedEntityException('purchase-order', poId, po.deletion.deletedReason ?? '');
    }
    return po;
  }
}

/// امتداد نسخ داخلي — يبقي بقية الحقول عند التحديث.
extension _PurchaseOrderCopy on PurchaseOrderState {
  PurchaseOrderState copyDeletion(SoftDeleteState deletion) => PurchaseOrderState(
        id: id,
        supplierId: supplierId,
        lines: lines,
        currencyCode: currencyCode,
        status: status,
        branchId: branchId,
        warehouseId: warehouseId,
        createdBy: createdBy,
        createdAt: createdAt,
        approvedBy: approvedBy,
        approvedAt: approvedAt,
        deletion: deletion,
      );
}
