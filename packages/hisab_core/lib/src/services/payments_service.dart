import 'package:governance/governance.dart';

import '../db/app_transaction.dart';
import '../models/invoice.dart';
import '../models/payment.dart';
import 'service_exceptions.dart';

/// **خدمة السدادات** — لا سداد أكبر من المتبقي، ولا سداد فاتورة محذوفة،
/// ولا عملة مخالفة. كل سداد يُسجّل في audit_log داخل نفس المعاملة.
class PaymentsService {
  const PaymentsService();

  Future<Payment> createPayment(
    UserSession session, {
    required int invoiceId,
    required int amountMinor,
    required String currencyCode,
    required AppTransactionProvider db,
  }) {
    return db.transaction<Payment>((txn) async {
      // 1) الصلاحية.
      RbacGuard.require(
        session,
        Permission.createPayment,
        operation: 'PaymentsService.createPayment',
      );

      // 2) الفاتورة موجودة ونشطة.
      final invoice = await txn.getInvoice(invoiceId);
      if (invoice == null) {
        throw InvoiceNotFoundException(invoiceId);
      }
      SoftDeleteGuard.requireActive<Invoice>(
        invoice,
        operation: 'createPayment',
      );

      // 3) العملة مطابقة.
      if (currencyCode != invoice.currencyCode) {
        throw CurrencyMismatchException(currencyCode, invoice.currencyCode);
      }

      // 4) المبلغ سليم وضمن المتبقي.
      IntAudit.requireNonNegative(amountMinor, field: 'paymentAmount');
      var paidSoFar = 0;
      for (final p in await txn.paymentsFor(invoiceId)) {
        paidSoFar = IntAudit.add(paidSoFar, p.amountMinor, op: 'paidSoFar');
      }
      final remaining =
          IntAudit.subtract(invoice.totalMinor, paidSoFar, op: 'remaining');
      IntAudit.requireWithin(amountMinor, remaining, field: 'paymentAmount');

      // 5) الكتابة + التدقيق في نفس المعاملة.
      final id = await txn.nextPaymentId();
      final payment = Payment(
        id: id,
        invoiceId: invoiceId,
        amountMinor: amountMinor,
        currencyCode: currencyCode,
        dateUtc: DateTime.now().toUtc(),
        actorId: session.userId,
      );
      await txn.savePayment(payment);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'createPayment',
        entityType: 'invoice',
        entityId: invoiceId,
        afterState: 'paid=$amountMinor remainingAfter='
            '${IntAudit.subtract(remaining, amountMinor, op: 'r2')}',
      );
      return payment;
    });
  }

  /// المتبقي على فاتورة — القراءة تتطلب صلاحية عرض المدفوعات.
  Future<int> remainingOn(
    UserSession session, {
    required int invoiceId,
    required AppTransactionProvider db,
  }) {
    return db.transaction<int>((txn) async {
      RbacGuard.require(
        session,
        Permission.viewPayments,
        operation: 'PaymentsService.remainingOn',
      );
      final invoice = await txn.getInvoice(invoiceId);
      if (invoice == null) {
        throw InvoiceNotFoundException(invoiceId);
      }
      var paid = 0;
      for (final p in await txn.paymentsFor(invoiceId)) {
        paid = IntAudit.add(paid, p.amountMinor, op: 'paidSum');
      }
      return IntAudit.subtract(invoice.totalMinor, paid, op: 'remaining');
    });
  }
}
