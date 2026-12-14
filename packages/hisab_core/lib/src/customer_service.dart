/// خدمة العملاء — المخرج 1 من بطاقة T8 (نمط إدارة الموردين T7).
///
/// مندمجة من فرع c08-sales-customers-loyalty مع التكييف على اصطلاح main
/// الأحدث: الرصيد المشتق من حساب `accounts-receivable-<id>` في القيود.
///
/// صلاحية `manageCustomers` (محاسب/مدير)، حذف منطقي عند صفر رصيد حصراً،
/// والقراءة تطبق الحذف المنطقي كما تكتبه (نمط م1). الرصيد يُشتق من القيود
/// حصراً (المصدر الواحد للحقيقة — د10).
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';
import 'customer.dart';
import 'o2c_exceptions.dart';

/// خدمة العملاء — كل دالة ذرّية عبر [InMemoryDb.run].
class CustomerService {
  final InMemoryDb db;

  CustomerService(this.db);

  /// إنشاء عميل — معرّف تلقائي `CUST-000001`، والحد الائتماني بالوحدة الصغرى.
  Customer createCustomer({
    required UserSession session,
    required String actor,
    required String name,
    required String currency,
    Object? creditLimitMinor = 0,
    String? phone,
  }) {
    return db.run('customer-create', (db) {
      Rbac.check(session, Permission.manageCustomers);
      final seq = db.nextSequence('customer');
      final customer = Customer(
        id: 'CUST-${seq.toString().padLeft(6, '0')}',
        name: name,
        currency: currency,
        creditLimitMinor: creditLimitMinor,
        phone: phone,
        createdAt: DateTime.now().toUtc(),
      );
      db.customers[customer.id] = customer;
      db.audit.append(
        actor: actor,
        action: 'customer-created',
        docType: 'customer',
        docRef: customer.id,
        payload: {
          'name': name,
          'currency': currency,
          'creditLimitMinor': creditLimitMinor,
        },
      );
      return customer;
    });
  }

  /// تعديل حد الائتمان — بالوحدة الصغرى، صفر = لا سماح آجل.
  Customer setCreditLimit({
    required UserSession session,
    required String actor,
    required String customerId,
    required Object? newLimitMinor,
  }) {
    return db.run('customer-credit-limit', (db) {
      Rbac.check(session, Permission.manageCustomers);
      final customer = _requireActive(customerId);
      final updated = customer.withCreditLimit(newLimitMinor);
      db.customers[customerId] = updated;
      db.audit.append(
        actor: actor,
        action: 'customer-credit-limit-set',
        docType: 'customer',
        docRef: customerId,
        payload: {'newLimitMinor': updated.creditLimitMinor},
      );
      return updated;
    });
  }

  /// حذف منطقي — فقط عند صفر رصيد مستحق (قرار وثيقة T8: لا ذمة يتيمة).
  Customer softDeleteCustomer({
    required UserSession session,
    required String actor,
    required String customerId,
    required String reason,
  }) {
    return db.run('customer-delete', (db) {
      Rbac.check(session, Permission.manageCustomers);
      final customer = _requireActive(customerId);
      if (reason.trim().isEmpty) {
        throw ArgumentError('سبب الحذف المنطقي إلزامي');
      }
      final outstanding = outstandingOf(customerId);
      if (outstanding != 0) {
        throw CustomerHasOutstandingBalanceException(customerId, outstanding);
      }
      final updated = customer.withDeletion(SoftDeleteState.deleted(
        deletedAt: DateTime.now().toUtc(),
        deletedBy: actor,
        deletedReason: reason,
      ));
      db.customers[customerId] = updated;
      db.audit.append(
        actor: actor,
        action: 'customer-deleted',
        docType: 'customer',
        docRef: customerId,
        payload: {'reason': reason},
      );
      return updated;
    });
  }

  /// القراءة تطبق الحذف المنطقي كما تكتبه (نمط م1) — المحذوف مرفوض.
  Customer getCustomer(String customerId) {
    final customer = db.customers[customerId];
    if (customer == null) throw CustomerNotFoundException(customerId);
    if (customer.isDeleted) {
      throw DeletedEntityException(
          'customer', customerId, customer.deletion.deletedReason ?? '');
    }
    return customer;
  }

  /// الرصيد المستحق من القيود حصراً: مدين − دائن على حساب الذمة (د10).
  int outstandingOf(String customerId) {
    final tb = TrialBalance.of(db.journalEntries);
    return tb.balanceOf('accounts-receivable-$customerId');
  }

  Customer _requireActive(String customerId) {
    final customer = db.customers[customerId];
    if (customer == null) throw CustomerNotFoundException(customerId);
    if (customer.isDeleted) {
      throw DeletedEntityException(
          'customer', customerId, customer.deletion.deletedReason ?? '');
    }
    return customer;
  }
}
