/// خدمة مرتجعات البيع — المخرج 5 من بطاقة T8.
///
/// قيد عكسي متوازن يقلب أسطر الفاتورة الأصلية بنسبتها (نمط قلب قيد الاستلام
/// د5)، ويعيد الكمية للمخزون بحركة `saleReturnIn` بتكلفة لقطة T5 دون إعادة
/// تسعير WAC، ولا يتجاوز المباع تراكمياً. المرتجع الجزئي الأخير يغلق بالفرق
/// الدقيق (قرار وثيقة T8).
library;

import 'package:governance/governance.dart';

import '../in_memory_db.dart';
import '../inventory_service.dart';
import '../models/invoice.dart';
import '../models/sale_return.dart';
import '../o2c_exceptions.dart';

/// مدخل سطر مرتجع: فهرس سطر الفاتورة الأصلية + الكمية المطلوب إرجاعها.
class SaleReturnLineInput {
  final int lineIndex;
  final int qty;

  const SaleReturnLineInput({required this.lineIndex, required this.qty});
}

/// خدمة المرتجعات — كل دالة ذرّية عبر [InMemoryDb.run].
class SaleReturnService {
  final InMemoryDb db;
  final PeriodLockingService periods;
  final InventoryService inventory;

  SaleReturnService(this.db, this.periods, this.inventory);

  /// إنشاء مرتجع بيع — صلاحية `refundSale`، السبب إلزامي، لا مرتجع على
  /// فاتورة محذوفة، ولا تجاوز للمباع.
  SaleReturn createSaleReturn({
    required UserSession session,
    required String actor,
    required String invoiceId,
    required List<SaleReturnLineInput> lines,
    required String reason,
    required DateTime at,
    required int branchId,
    required int warehouseId,
  }) {
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب المرتجع إلزامي — المرتجع بلا سبب مرفوض');
    }
    if (lines.isEmpty) throw StateError('مرتجع بلا أسطر مرفوض');
    return db.run('sale-return-create', (db) {
      final invoice = _findRaw(invoiceId);
      if (invoice.isDeleted) {
        throw DeletedEntityException(
            'invoice', invoiceId, invoice.deletion.deletedReason ?? '');
      }

      Rbac.check(session, Permission.refundSale);
      periods.assertEditable(at);

      // حساب أجزاء العكس لكل سطر — تراكمياً على كل مرتجعات الفاتورة السابقة.
      final computed = <SaleReturnLine>[];
      var totalRevenue = 0;
      var totalVat = 0;
      var totalCost = 0;
      for (final input in lines) {
        if (input.lineIndex < 0 || input.lineIndex >= invoice.lines.length) {
          throw RangeError('فهرس سطر خارج الفاتورة ($input.lineIndex)');
        }
        final original = invoice.lines[input.lineIndex];
        final alreadyQty = _returnedQty(invoiceId, input.lineIndex);
        final alreadyNet = _returnedRevenue(invoiceId, input.lineIndex);
        final alreadyVat = _returnedVat(invoiceId, input.lineIndex);
        if (alreadyQty + input.qty > original.qty) {
          throw ReturnQuantityExceededException(
              invoiceId, input.lineIndex, original.qty, alreadyQty, input.qty);
        }
        final remainingQty = original.qty - alreadyQty;
        final isFinalClosure = input.qty == remainingQty;
        final netCap = original.netMinor - alreadyNet;
        final vatCap = original.vatMinor - alreadyVat;
        final revenuePart = isFinalClosure
            ? netCap
            : _cappedShare(original.netMinor, input.qty, original.qty, netCap);
        final vatPart = isFinalClosure
            ? vatCap
            : _cappedShare(original.vatMinor, input.qty, original.qty, vatCap);
        final costPart = input.qty * original.costMinor;
        computed.add(SaleReturnLine(
          lineIndex: input.lineIndex,
          qty: input.qty,
          revenueMinor: revenuePart,
          vatMinor: vatPart,
          costMinor: costPart,
        ));
        totalRevenue += revenuePart;
        totalVat += vatPart;
        totalCost += costPart;
      }

      // الترقيم المستقل للمرتجعات.
      final seq = db.nextSequence('sale-return');
      final saleReturn = SaleReturn(
        id: 'RET-${seq.toString().padLeft(6, '0')}',
        invoiceId: invoiceId,
        at: at,
        branchId: branchId,
        warehouseId: warehouseId,
        currency: invoice.currency,
        reason: reason,
        actor: actor,
        lines: computed,
      );

      // القيد العكسي المتوازن: عكس الإيراد والضريبة والتكلفة.
      final receivableCredit = saleReturn.totalReceivableMinor;
      final counterAccount =
          invoice.customerId != null ? 'customer_${invoice.customerId}' : 'walkin_returns_payable';
      final entryLines = <JournalLine>[];
      void dr(String account, int amount) {
        if (amount > 0) {
          entryLines.add(JournalLine(
              account: account, debitMinor: amount, branchId: branchId, warehouseId: warehouseId));
        }
      }

      void cr(String account, int amount) {
        if (amount > 0) {
          entryLines.add(JournalLine(
              account: account, creditMinor: amount, branchId: branchId, warehouseId: warehouseId));
        }
      }

      dr('sales_returns', totalRevenue);
      dr('vat_payable', totalVat);
      cr(counterAccount, receivableCredit);
      dr('inventory', totalCost);
      cr('cogs', totalCost);

      final entry = JournalEntry.balanced(
        id: 'je-${db.nextSequence('journal')}',
        at: at,
        docType: 'sale-return',
        docId: saleReturn.id,
        lines: entryLines,
      );
      db.journalEntries.add(entry);

      // العودة للمخزون داخلًا — بتكلفة اللقطة، والتكلفة الحالية لا تتغير (د5).
      for (final line in computed) {
        inventory.receiveFromSaleReturn(
          itemId: invoice.lines[line.lineIndex].itemId,
          qty: line.qty,
          unitCostMinor: line.costMinor,
          branchId: branchId,
          warehouseId: warehouseId,
          actor: actor,
          at: at,
          docRef: saleReturn.id,
        );
      }

      db.saleReturns.add(saleReturn);
      db.audit.append(
        actor: actor,
        action: 'sale-return-posted',
        docType: 'sale-return',
        docRef: saleReturn.id,
        payload: {
          'invoiceId': invoiceId,
          'revenueMinor': totalRevenue,
          'vatMinor': totalVat,
          'costMinor': totalCost,
        },
        at: at,
      );
      return saleReturn;
    });
  }

  int _returnedQty(String invoiceId, int lineIndex) => db.saleReturns
      .expand((r) => r.lines)
      .where((l) => l.lineIndex == lineIndex)
      .fold(0, (a, l) => a + l.qty);

  int _returnedRevenue(String invoiceId, int lineIndex) => db.saleReturns
      .expand((r) => r.lines)
      .where((l) => l.lineIndex == lineIndex)
      .fold(0, (a, l) => a + l.revenueMinor);

  int _returnedVat(String invoiceId, int lineIndex) => db.saleReturns
      .expand((r) => r.lines)
      .where((l) => l.lineIndex == lineIndex)
      .fold(0, (a, l) => a + l.vatMinor);

  /// الحصة التناسبية المقيدة بالسقف المتبقي — تقريب نصف وحدة لأعلى (نمط د2).
  int _cappedShare(int base, int qty, int soldQty, int cap) {
    final share = IntAudit.roundHalfUpDiv(base * qty, soldQty);
    return share > cap ? cap : share;
  }

  /// البحث الخام (داخلي) — بدون تطبيق الحذف المنطقي.
  Invoice _findRaw(String invoiceId) {
    for (final inv in db.invoices) {
      if (inv.id == invoiceId) return inv;
    }
    throw InvoiceNotFoundException(invoiceId);
  }
}
