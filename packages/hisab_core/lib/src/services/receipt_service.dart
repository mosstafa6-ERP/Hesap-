/// خدمة القبض من العملاء — المخرج 6 من بطاقة T8 (نمط `paySupplierInvoice` د18).
///
/// القبض الجزئي مسموح؛ الزائد فوق المتبقي والصفر والسالب والعميل المحذوف
/// مرفوضون. فحص الفترة المالية مُطبَّق (يغلق ق9) والمبلغ موجب حصراً
/// (`requirePositive` — يغلق ق8 في هذا المسار). القيد متوازن واحد لكل قبض.
library;

import 'package:governance/governance.dart';

import '../in_memory_db.dart';
import '../models/invoice.dart';
import '../o2c_exceptions.dart';

/// خدمة القبض — كل دالة ذرّية عبر [InMemoryDb.run].
class ReceiptService {
  final InMemoryDb db;
  final PeriodLockingService periods;

  ReceiptService(this.db, this.periods);

  /// قبض من عميل بقيد متوازن: مدين الصندوق/البطاقة ↔ دائن ذمة العميل.
  JournalEntry receiveFromCustomer({
    required UserSession session,
    required String actor,
    required String customerId,
    required int amountMinor,
    required PaymentMethod method,
    required DateTime at,
    required int branchId,
    required int warehouseId,
  }) {
    // المبلغ موجب حصراً — الصفر والسالب مرفوضان قبل أي شيء (ق8).
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    return db.run('receipt-create', (db) {
      // العميل: موجود وغير محذوف منطقياً.
      final customer = db.customers[customerId];
      if (customer == null) throw CustomerNotFoundException(customerId);
      if (customer.isDeleted) {
        throw DeletedEntityException(
            'customer', customerId, customer.deletion.deletedReason ?? '');
      }

      // الزائد فوق المتبقي مرفوض — القبض الجزئي مسموح (د18).
      final outstanding = TrialBalance.of(db.journalEntries).balanceOf(customer.account);
      if (amountMinor > outstanding) {
        throw OverpaymentException(customerId, outstanding, amountMinor);
      }

      // فحص الفترة المالية ثم الصلاحية.
      periods.assertEditable(at);
      Rbac.check(session, Permission.createPayment);

      final seq = db.nextSequence('receipt');
      final docId = 'RCPT-${seq.toString().padLeft(6, '0')}';
      final cashAccount = method == PaymentMethod.cash ? 'central_cash' : 'card_clearing';
      final entry = JournalEntry.balanced(
        id: 'je-${db.nextSequence('journal')}',
        at: at,
        docType: 'receipt',
        docId: docId,
        lines: [
          JournalLine(
              account: cashAccount,
              debitMinor: amountMinor,
              branchId: branchId,
              warehouseId: warehouseId),
          JournalLine(
              account: customer.account,
              creditMinor: amountMinor,
              branchId: branchId,
              warehouseId: warehouseId),
        ],
      );
      db.journalEntries.add(entry);
      db.audit.append(
        actor: actor,
        action: 'receipt-posted',
        docType: 'receipt',
        docRef: docId,
        payload: {
          'customerId': customerId,
          'amountMinor': amountMinor,
          'method': method.name,
          'outstandingAfterMinor': outstanding - amountMinor,
        },
        at: at,
      );
      return entry;
    });
  }
}
