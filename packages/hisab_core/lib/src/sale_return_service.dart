/// خدمة مرتجعات البيع — المخرج 5 من بطاقة T8.
///
/// مندمجة من فرع c08-sales-customers-loyalty ومكيّفة على فاتورة main الأحدث
/// ([SalesInvoiceState]): الإيراد من مجموع الأسطر، لا ضريبة سطرة (قيود main
/// بلا ضريبة)، والتكلفة من لقطة لحظة البيع. قيد عكسي متوازن يقلب أسطر
/// الفاتورة الأصلية بنسبتها، ويعيد الكمية للمخزون بحركة `saleReturnIn`
/// بتكلفة اللقطة دون إعادة تسعير WAC، ولا يتجاوز المباع تراكمياً. المرتجع
/// الجزئي الأخير يغلق بالفرق الدقيق (قرار وثيقة T8).
/// بطاقة T11: كل مرتجع يكتب قيد عكس التكلفة — مدين inventory / دائن cogs.
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';
import 'inventory_service.dart';
import 'o2c_exceptions.dart';
import 'sale_return.dart';
import 'sales_cash.dart';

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
  /// فاتورة ملغاة، ولا تجاوز للمباع.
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
      if (invoice.status == SalesInvoiceStatus.voided) {
        throw DeletedEntityException('invoice', invoiceId, 'فاتورة ملغاة');
      }

      Rbac.check(session, Permission.refundSale);
      periods.assertEditable(at);

      // حساب أجزاء العكس لكل سطر — تراكمياً على كل مرتجعات الفاتورة السابقة.
      final computed = <SaleReturnLine>[];
      var totalRevenue = 0;
      var totalCost = 0;
      for (final input in lines) {
        if (input.lineIndex < 0 || input.lineIndex >= invoice.lines.length) {
          throw RangeError('فهرس سطر خارج الفاتورة (${input.lineIndex})');
        }
        final original = invoice.lines[input.lineIndex];
        final alreadyQty = _returnedQty(invoiceId, input.lineIndex);
        final alreadyNet = _returnedRevenue(invoiceId, input.lineIndex);
        if (alreadyQty + input.qty > original.qty) {
          throw ReturnQuantityExceededException(
              invoiceId, input.lineIndex, original.qty, alreadyQty, input.qty);
        }
        final remainingQty = original.qty - alreadyQty;
        final isFinalClosure = input.qty == remainingQty;
        final netCap = original.lineTotalMinor - alreadyNet;
        final revenuePart = isFinalClosure
            ? netCap
            : _cappedShare(original.lineTotalMinor, input.qty, original.qty, netCap);
        final costPart = input.qty * original.costSnapshotMinor;
        computed.add(SaleReturnLine(
          lineIndex: input.lineIndex,
          qty: input.qty,
          revenueMinor: revenuePart,
          costMinor: costPart,
        ));
        totalRevenue += revenuePart;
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
        currency: invoice.currencyCode,
        reason: reason,
        actor: actor,
        lines: computed,
      );

      // القيد العكسي المتوازن — نمط قيود main (بلا ضريبة ولا أرجل cogs):
      // عكس الإيراد على حساب الذمة أو «مردود الزبون العابر».
      final counterAccount = invoice.customerId != null
          ? 'accounts-receivable-${invoice.customerId}'
          : 'walkin_returns_payable';
      final entry = JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at,
        docType: 'sale-return',
        docId: saleReturn.id,
        lines: [
          JournalLine(
            account: 'sales_returns',
            debitMinor: totalRevenue,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'مرتجع بيع $invoiceId',
          ),
          JournalLine(
            account: counterAccount,
            creditMinor: saleReturn.totalReceivableMinor,
            branchId: branchId,
            warehouseId: warehouseId,
            memo: 'مردود ${invoice.customerId ?? 'زبون عابر'}',
          ),
        ],
      );
      db.journalEntries.add(entry);

      // T11: عكس تكلفة البضاعة المبيعة للمرتجع — مدين المخزون / دائن COGS
      // بتكلفة لقطة سطر الفاتورة الأصلية (د5) — قيد مستقل متوازن.
      final cogsReversal = saleReturn.lines.fold(0, (acc, l) => acc + l.costMinor);
      if (cogsReversal > 0) {
        db.journalEntries.add(JournalEntry.balanced(
          id: 'JE-${db.nextSequence('journal')}',
          at: at,
          docType: 'sale-return',
          docId: saleReturn.id,
          lines: [
            JournalLine(
              account: 'inventory',
              debitMinor: cogsReversal,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'عودة بضاعة المرتجع ${saleReturn.id} للمخزون',
            ),
            JournalLine(
              account: 'cogs',
              creditMinor: cogsReversal,
              branchId: branchId,
              warehouseId: warehouseId,
              memo: 'مقابل عكس تكلفة المبيعة',
            ),
          ],
        ));
      }

      // العودة للمخزون داخلًا — بتكلفة اللقطة، والتكلفة الحالية لا تتغير (د5).
      for (final line in computed) {
        inventory.receiveFromSaleReturn(
          itemId: invoice.lines[line.lineIndex].itemId,
          qty: line.qty,
          unitCostMinor: invoice.lines[line.lineIndex].costSnapshotMinor,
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
          'costMinor': totalCost,
        },
        at: at,
      );
      return saleReturn;
    });
  }

  int _returnedQty(String invoiceId, int lineIndex) => db.saleReturns
      .where((r) => r.invoiceId == invoiceId)
      .expand((r) => r.lines)
      .where((l) => l.lineIndex == lineIndex)
      .fold(0, (a, l) => a + l.qty);

  int _returnedRevenue(String invoiceId, int lineIndex) => db.saleReturns
      .where((r) => r.invoiceId == invoiceId)
      .expand((r) => r.lines)
      .where((l) => l.lineIndex == lineIndex)
      .fold(0, (a, l) => a + l.revenueMinor);

  /// الحصة التناسبية المقيدة بالسقف المتبقي — تقريب نصف وحدة لأعلى (نمط د2).
  int _cappedShare(int base, int qty, int soldQty, int cap) {
    final share = IntAudit.roundHalfUpDiv(base * qty, soldQty);
    return share > cap ? cap : share;
  }

  /// البحث الخام (داخلي) — فاتورة main بجدول salesInvoices.
  SalesInvoiceState _findRaw(String invoiceId) {
    final inv = db.salesInvoices[invoiceId];
    if (inv == null) throw InvoiceNotFoundException(invoiceId);
    return inv;
  }
}
