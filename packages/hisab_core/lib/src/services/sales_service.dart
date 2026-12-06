/// خدمة المبيعات — المخرجات 2، 3، 4، 7، 8، 9 من بطاقة T8.
///
/// ترتيب الفرض داخل المعاملة موثق في وثيقة القرار:
/// فحص العميل وعملته ← لقطة التكلفة T5 ← بناء الفاتورة (بوابات المال والضريبة
/// والخصم) ← **حد الائتمان قبل الصلاحيات** ← صلاحية البيع ← قفل الفترة ←
/// الصرف من المخزون ← الرقم القانوني ← القيد المتوازن ← التدقيق بسلسلة الهاش.
library;

import 'package:governance/governance.dart';

import '../in_memory_db.dart';
import '../inventory_service.dart';
import '../models/invoice.dart';
import '../o2c_exceptions.dart';

/// خدمة المبيعات — المسار المشترك الموثق الذي يستدعيه POS (د4).
class SalesService {
  final InMemoryDb db;
  final PeriodLockingService periods;
  final InventoryService inventory;

  SalesService(this.db, this.periods, this.inventory);

  /// إنشاء فاتورة ذرّياً — قيد واحد متوازن يتضمن الإيراد والضريبة والخصم
  /// والتكلفة بلقطة T5، والآجل على `customer_<id>` (نفس حساب POS).
  Invoice createInvoice({
    required UserSession session,
    required String actor,
    required String currency,
    required List<InvoiceLineSpec> lines,
    required DateTime at,
    required int branchId,
    required int warehouseId,
    int invoiceDiscountMinor = 0,
    List<PaymentLine> payments = const [],
    String? customerId,
    String? shiftId,
  }) {
    return db.run('invoice-create', (db) {
      final custId = customerId; // تثبيت محلي لكسر حدود الإغلاق
      // 1) العميل: موجود وغير محذوف وعملته التعاقدية تفرض نفسها.
      if (custId != null) {
        final customer = db.customers[custId];
        if (customer == null) throw CustomerNotFoundException(custId);
        if (customer.isDeleted) {
          throw DeletedEntityException(
              'customer', custId, customer.deletion.deletedReason ?? '');
        }
        if (customer.currency != currency) {
          throw ContractCurrencyMismatchException(custId, customer.currency, currency);
        }
      }

      // 2) لقطة تكلفة اللحظة لكل سطر (د4) مع فحص الصنف وعملته.
      final specs = <InvoiceLineSpec>[];
      for (final input in lines) {
        final item = db.items[input.itemId];
        if (item == null) {
          throw StateError('الصنف غير موجود (${input.itemId})');
        }
        if (item.isDeleted) {
          throw DeletedEntityException('item', input.itemId, item.deletion.deletedReason ?? '');
        }
        if (item.currency != currency) {
          throw ItemCurrencyMismatchException(input.itemId, item.currency, currency);
        }
        specs.add(InvoiceLineSpec(
          itemId: input.itemId,
          itemName: item.name,
          qty: input.qty,
          unitPriceMinor: input.unitPriceMinor,
          costMinor: item.costMinor,
          vatBasisPoints: input.vatBasisPoints,
          lineDiscountMinor: input.lineDiscountMinor,
        ));
      }

      // 3) بناء الفاتورة — بوابة المال والضريبة والخصم والآجل-بلا-عميل.
      // الرقم القانوني يُستهلك داخل المعاملة؛ التراجع الذري يستعيد العداد
      // (الخيار الموثق: الفشل الذري لا يستهلك رقماً).
      final legalSeq = db.nextSequence('legal-invoice');
      final invoice = Invoice.build(
        id: 'INV-${legalSeq.toString().padLeft(6, '0')}',
        at: at,
        branchId: branchId,
        warehouseId: warehouseId,
        currency: currency,
        customerId: customerId,
        shiftId: shiftId,
        specs: specs,
        payments: payments,
        invoiceDiscountMinor: invoiceDiscountMinor,
      );

      // 4) حد الائتمان **قبل الصلاحيات** — لا تجاوز بأي دور (المخرج 2).
      if (invoice.isDeferred) {
        final customer = db.customers[custId]!;
        final outstanding = TrialBalance.of(db.journalEntries).balanceOf(customer.account);
        if (outstanding + invoice.creditMinor > customer.creditLimitMinor) {
          throw CreditLimitExceededException(
              custId!, outstanding, customer.creditLimitMinor, invoice.creditMinor);
        }
      }

      // 5) الصلاحية ثم قفل الفترة.
      Rbac.check(session, Permission.sell);
      periods.assertEditable(at);

      // 6) الصرف من المخزون — المخزون الناقص مرفوض.
      final totalCost = invoice.lines.fold(0, (a, l) => a + l.costTotalMinor);
      for (final line in invoice.lines) {
        inventory.issueForSale(
          itemId: line.itemId,
          qty: line.qty,
          branchId: branchId,
          warehouseId: warehouseId,
          actor: actor,
          at: at,
          docRef: invoice.id,
        );
      }

      // 7) القيد المتوازن الواحد (د22): نقد/بطاقة/آجل/خصم/تكلفة ↔ إيراد/ضريبة/مخزون.
      final cashLine = invoice.payments
          .where((p) => p.method == PaymentMethod.cash)
          .fold(0, (a, p) => a + p.amountMinor);
      final cardLine = invoice.payments
          .where((p) => p.method == PaymentMethod.card)
          .fold(0, (a, p) => a + p.amountMinor);
      final cashAccount = shiftId != null ? 'pos_cash' : 'central_cash';

      final entryLines = <JournalLine>[];
      void debit(String account, int amount) {
        if (amount > 0) {
          entryLines.add(JournalLine(
              account: account, debitMinor: amount, branchId: branchId, warehouseId: warehouseId));
        }
      }

      void credit(String account, int amount) {
        if (amount > 0) {
          entryLines.add(JournalLine(
              account: account, creditMinor: amount, branchId: branchId, warehouseId: warehouseId));
        }
      }

      debit(cashAccount, cashLine);
      debit('card_clearing', cardLine);
      if (customerId != null) debit('customer_$customerId', invoice.creditMinor);
      debit('sales_discount', invoice.totalDiscountMinor);
      debit('cogs', totalCost);
      credit('sales_revenue', invoice.totalGrossMinor);
      credit('vat_payable', invoice.totalVatMinor);
      credit('inventory', totalCost);

      final entry = JournalEntry.balanced(
        id: 'je-${db.nextSequence('journal')}',
        at: at,
        docType: 'invoice',
        docId: invoice.id,
        posShiftId: shiftId,
        lines: entryLines,
      );
      db.journalEntries.add(entry);

      // 8) التثبيت والتدقيق بسلسلة الهاش.
      db.invoices.add(invoice);
      db.audit.append(
        actor: actor,
        action: 'invoice-posted',
        docType: 'invoice',
        docRef: invoice.id,
        payload: {
          'totalMinor': invoice.totalMinor,
          'vatMinor': invoice.totalVatMinor,
          'creditMinor': invoice.creditMinor,
          if (customerId != null) 'customerId': customerId,
        },
        at: at,
      );
      return invoice;
    });
  }

  /// إصلاح م1: القراءة تطبق الحذف المنطقي — الفاتورة الملغاة لا تُعرض.
  Invoice getInvoice(String invoiceId) {
    final invoice = _findRaw(invoiceId);
    if (invoice.isDeleted) {
      throw DeletedEntityException(
          'invoice', invoiceId, invoice.deletion.deletedReason ?? '');
    }
    return invoice;
  }

  /// إلغاء منطقي للمدير حصراً — يحفظ رقمه (فجوة موثقة لا تُسد) ولا يحرك المال.
  Invoice voidInvoice({
    required UserSession session,
    required String actor,
    required String invoiceId,
    required String reason,
  }) {
    return db.run('invoice-void', (db) {
      Rbac.check(session, Permission.voidInvoice);
      final invoice = _findRaw(invoiceId);
      if (invoice.isDeleted) {
        throw DeletedEntityException(
            'invoice', invoiceId, invoice.deletion.deletedReason ?? '');
      }
      if (reason.trim().isEmpty) {
        throw ArgumentError('سبب الإلغاء إلزامي');
      }
      final updated = invoice.withVoid(SoftDeleteState.deleted(
        deletedAt: DateTime.now().toUtc(),
        deletedBy: actor,
        deletedReason: reason,
      ), reason);
      db.invoices[db.invoices.indexOf(invoice)] = updated;
      db.audit.append(
        actor: actor,
        action: 'invoice-voided',
        docType: 'invoice',
        docRef: invoiceId,
        payload: {'reason': reason, 'legalNumberKept': invoice.id},
      );
      return updated;
    });
  }

  /// البحث الخام (داخلي) — بدون تطبيق الحذف المنطقي.
  Invoice _findRaw(String invoiceId) {
    for (final inv in db.invoices) {
      if (inv.id == invoiceId) return inv;
    }
    throw InvoiceNotFoundException(invoiceId);
  }
}
