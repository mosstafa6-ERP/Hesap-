/// المنصة كخدمة (SaaS) — بطاقة T20: خطط واشتراكات مستأجرين وحدود استخدام
/// وفوترة اشتراك شهرية بقيود يومية متوازنة.
///
/// - الصلاحية: `manageSaas` (المدير حصراً — نمط manageUsers الموثق: إدارة
///   المنصة بقرارات مالية وحدود موارد) — الرفض في طبقة الخدمة (البند 9).
/// - كل كتابة تمر عبر [InMemoryDb.run] — فشل أي خطوة يترك بلا أثر إطلاقاً.
/// - المال int بالوحدة المصغرة (القاعدة 1) والتواريخ كائنات DateTime.
/// - الفوترة: التجديد يولّد فاتورة SINV-XXXXXX بقيد متوازن واحد — مدين
///   «accounts-receivable-tenant-<id>» / دائن «saas-revenue» — والسداد يمرّ
///   عبر بوابة الإيداع النقدي بحساب التصفية نفسه فيصفّي الذمم بالكامل
///   (لا سداد جزئي — نفس نمط المسيوب النقدي الموثق).
/// - جداول T20 تُدار هنا حصراً؛ النسخ الاحتياطي (بطاقة T19) يغطي جداول
///   العمليات المالية المكتملة قبله ولا يمس هذه الجداول (سلوك موثق في رسالة
///   الدفع — النسخة تعيد جداول التشغيل وتترك بيانات المنصة كما هي).
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';

/// حالة خطة اشتراك — غير قابلة للتعديل، تُستبدل بنسخة جديدة عند التحديث.
class SaasPlanState {
  final String id;
  final String name;
  final int monthlyFeeMinor;
  final String currency;
  final int maxUsers;
  final int maxInvoicesPerMonth;
  final SoftDeleteState deletion;

  const SaasPlanState({
    required this.id,
    required this.name,
    required this.monthlyFeeMinor,
    required this.currency,
    required this.maxUsers,
    required this.maxInvoicesPerMonth,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  SaasPlanState withDeletion(SoftDeleteState deletion) => SaasPlanState(
        id: id,
        name: name,
        monthlyFeeMinor: monthlyFeeMinor,
        currency: currency,
        maxUsers: maxUsers,
        maxInvoicesPerMonth: maxInvoicesPerMonth,
        deletion: deletion,
      );
}

/// حالة المستأجر.
enum SaasTenantStatus { active, suspended, cancelled }

/// حالة اشتراك مستأجر — فترة شهرية محسومة بتاريخ البداية والنهاية.
class SaasTenantState {
  final String id;
  final String name;
  final String planId;
  final SaasTenantStatus status;
  final DateTime periodStart;
  final DateTime periodEnd;
  final List<String> enrolledUsers;
  final SoftDeleteState deletion;

  SaasTenantState({
    required this.id,
    required this.name,
    required this.planId,
    required this.status,
    required this.periodStart,
    required this.periodEnd,
    List<String> enrolledUsers = const [],
    this.deletion = const SoftDeleteState(),
  }) : enrolledUsers = List<String>.unmodifiable(enrolledUsers);

  bool get isDeleted => deletion.isDeleted;
  bool get isActive => status == SaasTenantStatus.active;

  SaasTenantState withStatus(SaasTenantStatus status) => SaasTenantState(
        id: id,
        name: name,
        planId: planId,
        status: status,
        periodStart: periodStart,
        periodEnd: periodEnd,
        enrolledUsers: enrolledUsers,
        deletion: deletion,
      );

  SaasTenantState withPeriod({
    required DateTime periodStart,
    required DateTime periodEnd,
  }) =>
      SaasTenantState(
        id: id,
        name: name,
        planId: planId,
        status: status,
        periodStart: periodStart,
        periodEnd: periodEnd,
        enrolledUsers: enrolledUsers,
        deletion: deletion,
      );

  SaasTenantState withEnrolledUsers(List<String> users) => SaasTenantState(
        id: id,
        name: name,
        planId: planId,
        status: status,
        periodStart: periodStart,
        periodEnd: periodEnd,
        enrolledUsers: users,
        deletion: deletion,
      );

  SaasTenantState withDeletion(SoftDeleteState deletion) => SaasTenantState(
        id: id,
        name: name,
        planId: planId,
        status: status,
        periodStart: periodStart,
        periodEnd: periodEnd,
        enrolledUsers: enrolledUsers,
        deletion: deletion,
      );
}

/// فاتورة اشتراك شهرية — تُولَّد عند التجديد وتُصفّى بالسداد النقدي كاملة.
class SaasInvoiceState {
  final String id;
  final String tenantId;
  final String periodKey;
  final int amountMinor;
  final String currency;
  final bool paid;
  final String? paymentRef;
  final DateTime at;

  const SaasInvoiceState({
    required this.id,
    required this.tenantId,
    required this.periodKey,
    required this.amountMinor,
    required this.currency,
    required this.at,
    this.paid = false,
    this.paymentRef,
  });

  SaasInvoiceState withPaid({required String paymentRef}) => SaasInvoiceState(
        id: id,
        tenantId: tenantId,
        periodKey: periodKey,
        amountMinor: amountMinor,
        currency: currency,
        at: at,
        paid: true,
        paymentRef: paymentRef,
      );
}

/// سند سداد فاتورة اشتراك من صندوق نقدي — إلحاقي.
class SaasPaymentState {
  final String id;
  final String tenantId;
  final String invoiceId;
  final String registerId;
  final int amountMinor;
  final String currency;
  final String actor;
  final DateTime at;

  const SaasPaymentState({
    required this.id,
    required this.tenantId,
    required this.invoiceId,
    required this.registerId,
    required this.amountMinor,
    required this.currency,
    required this.actor,
    required this.at,
  });
}

/// خدمة المنصة كخدمة — خطط واشتراكات وحدود استخدام وفوترة.
class SaasService {
  final InMemoryDb db;
  final CashRegisterService cash;

  SaasService(this.db, this.cash);

  SaasPlanState _requirePlan(String planId) {
    final plan = db.saasPlans[planId];
    if (plan == null || plan.isDeleted) {
      throw StateError('الخطة «$planId» غير موجودة');
    }
    return plan;
  }

  SaasTenantState _requireTenant(String tenantId) {
    final tenant = db.saasTenants[tenantId];
    if (tenant == null || tenant.isDeleted) {
      throw StateError('المستأجر «$tenantId» غير موجود');
    }
    return tenant;
  }

  /// نهاية الفترة الشهرية: نفس اليوم من الشهر التالي (بالتوقيت المطلق
  /// UTC — Dart يعالج تجاوز الشهر والسنة تلقائياً).
  static DateTime _nextMonthly(DateTime at) {
    return DateTime.utc(at.year, at.month + 1, at.day, at.hour, at.minute);
  }

  static String periodKeyOf(DateTime at) =>
      '${at.year.toString().padLeft(4, '0')}-${at.month.toString().padLeft(2, '0')}';

  // ── الخطط ──

  /// إنشاء خطة اشتراك — المدير حصراً.
  SaasPlanState createPlan({
    required UserSession session,
    required String id,
    required String name,
    required int monthlyFeeMinor,
    required String currency,
    required int maxUsers,
    required int maxInvoicesPerMonth,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    IntAudit.requirePositive(monthlyFeeMinor, name: 'monthlyFeeMinor');
    IntAudit.requirePositive(maxUsers, name: 'maxUsers');
    IntAudit.requirePositive(maxInvoicesPerMonth, name: 'maxInvoicesPerMonth');
    if (currency.trim().isEmpty) {
      throw ArgumentError('عملة الخطة إلزامية');
    }
    if (db.saasPlans.containsKey(id)) {
      throw StateError('الخطة «$id» موجودة مسبقاً — لا تكرار');
    }
    final plan = SaasPlanState(
      id: id,
      name: name,
      monthlyFeeMinor: monthlyFeeMinor,
      currency: currency,
      maxUsers: maxUsers,
      maxInvoicesPerMonth: maxInvoicesPerMonth,
    );
    return db.run('saas-create-plan', (db) {
      db.saasPlans[id] = plan;
      db.audit.append(
        actor: session.userId,
        action: 'saas-plan-created',
        docType: 'saas-plan',
        docRef: id,
        payload: {
          'name': name,
          'monthlyFeeMinor': monthlyFeeMinor,
          'currency': currency,
          'maxUsers': maxUsers,
          'maxInvoicesPerMonth': maxInvoicesPerMonth,
        },
        at: at,
      );
      return plan;
    });
  }

  /// تعطيل خطة — المدير حصراً. الرفض إذا توجد مستأجرين نشطين عليها.
  SaasPlanState deactivatePlan({
    required UserSession session,
    required String planId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    final plan = _requirePlan(planId);
    if (plan.isDeleted) {
      throw StateError('الخطة «$planId» معطلة مسبقاً');
    }
    final activeOnPlan = db.saasTenants.values
        .any((t) => t.planId == planId && t.isActive && !t.isDeleted);
    if (activeOnPlan) {
      throw StateError('الخطة «$planId» عليها مستأجرون نشطون — '
          'التعطيل مرفوض حتى نقلهم أو إيقافهم');
    }
    return db.run('saas-deactivate-plan', (db) {
      final updated = plan.withDeletion(SoftDeleteState.deleted(
        deletedAt: at.toUtc(),
        deletedBy: session.userId,
        deletedReason: 'تعطيل خطة SaaS',
      ));
      db.saasPlans[planId] = updated;
      db.audit.append(
        actor: session.userId,
        action: 'saas-plan-deactivated',
        docType: 'saas-plan',
        docRef: planId,
        payload: const {},
        at: at,
      );
      return updated;
    });
  }

  // ── الاشتراكات ──

  /// اشتراك مستأجر جديد — ترقيم تلقائي TENANT-XXXXXX وفترة شهرية.
  SaasTenantState subscribe({
    required UserSession session,
    required String name,
    required String planId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    // فحص وجود الخطة — الرفض هنا قبل أي كتابة والقيمة نفسها غير محتاجة.
    _requirePlan(planId);
    if (name.trim().isEmpty) {
      throw ArgumentError('اسم المستأجر إلزامي');
    }
    final duplicateName = db.saasTenants.values
        .any((t) => t.name == name && !t.isDeleted && t.status != SaasTenantStatus.cancelled);
    if (duplicateName) {
      throw StateError('اسم المستأجر «$name» مستخدم مسبقاً — لا تكرار');
    }
    return db.run('saas-subscribe', (db) {
      final tenantId = 'TENANT-${db.nextSequence('saas-tenant').toString().padLeft(6, '0')}';
      final tenant = SaasTenantState(
        id: tenantId,
        name: name,
        planId: planId,
        status: SaasTenantStatus.active,
        periodStart: at.toUtc(),
        periodEnd: _nextMonthly(at),
      );
      db.saasTenants[tenantId] = tenant;
      db.audit.append(
        actor: session.userId,
        action: 'saas-subscribed',
        docType: 'saas-tenant',
        docRef: tenantId,
        payload: {
          'name': name,
          'planId': planId,
          'periodStart': at.toIso8601String(),
          'periodEnd': _nextMonthly(at).toIso8601String(),
        },
        at: at,
      );
      return tenant;
    });
  }

  /// إيقاف مستأجر (تعليق مؤقت) — يرفض العمليات المولِّدة عنده.
  SaasTenantState suspendTenant({
    required UserSession session,
    required String tenantId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    final tenant = _requireTenant(tenantId);
    if (tenant.status != SaasTenantStatus.active) {
      throw StateError('المستأجر «$tenantId» ليس نشطاً — الإيقاف مرفوض');
    }
    return db.run('saas-suspend', (db) {
      final updated = tenant.withStatus(SaasTenantStatus.suspended);
      db.saasTenants[tenantId] = updated;
      db.audit.append(
        actor: session.userId,
        action: 'saas-tenant-suspended',
        docType: 'saas-tenant',
        docRef: tenantId,
        payload: const {},
        at: at,
      );
      return updated;
    });
  }

  /// استئناف مستأجر موقوف.
  SaasTenantState resumeTenant({
    required UserSession session,
    required String tenantId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    final tenant = _requireTenant(tenantId);
    if (tenant.status != SaasTenantStatus.suspended) {
      throw StateError('المستأجر «$tenantId» ليس موقوفاً — الاستئناف مرفوض');
    }
    return db.run('saas-resume', (db) {
      final updated = tenant.withStatus(SaasTenantStatus.active);
      db.saasTenants[tenantId] = updated;
      db.audit.append(
        actor: session.userId,
        action: 'saas-tenant-resumed',
        docType: 'saas-tenant',
        docRef: tenantId,
        payload: const {},
        at: at,
      );
      return updated;
    });
  }

  /// تسجيل مستخدم على مستأجر ضمن سقف الخطة maxUsers.
  int enrollUser({
    required UserSession session,
    required String tenantId,
    required String userId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    final tenant = _requireTenant(tenantId);
    if (!tenant.isActive) {
      throw StateError('المستأجر «$tenantId» غير نشط — التسجيل مرفوض');
    }
    final plan = _requirePlan(tenant.planId);
    if (tenant.enrolledUsers.contains(userId)) {
      throw StateError('المستخدم «$userId» مسجّل مسبقاً على «$tenantId»');
    }
    if (tenant.enrolledUsers.length >= plan.maxUsers) {
      throw StateError('سقف مستخدمي الخطة «${plan.id}» (${plan.maxUsers}) '
          'مستوفى — ترقية الخطة قبل تسجيل المزيد');
    }
    return db.run('saas-enroll-user', (db) {
      final updated = tenant.withEnrolledUsers(
          [...tenant.enrolledUsers, userId]);
      db.saasTenants[tenantId] = updated;
      db.audit.append(
        actor: session.userId,
        action: 'saas-user-enrolled',
        docType: 'saas-tenant',
        docRef: tenantId,
        payload: {'userId': userId, 'usersCount': updated.enrolledUsers.length},
        at: at,
      );
      return updated.enrolledUsers.length;
    });
  }

  /// تسجيل استخدام مورد محسوب على سقف الخطة — مفاتيح السقوف المعروفة:
  /// «invoices» لحد فواتير الشهر. الاستخدام في فترة اشتراك منتهية مرفوض.
  int recordUsage({
    required UserSession session,
    required String tenantId,
    required String key,
    required int delta,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    IntAudit.requirePositive(delta, name: 'delta');
    final tenant = _requireTenant(tenantId);
    if (!tenant.isActive) {
      throw StateError('المستأجر «$tenantId» غير نشط — الاستخدام مرفوض');
    }
    if (at.isAfter(tenant.periodEnd)) {
      throw StateError('فترة اشتراك «$tenantId» منتهية (${periodKeyOf(tenant.periodEnd)}) '
          '— التجديد قبل الاستخدام');
    }
    final plan = _requirePlan(tenant.planId);
    final periodKey = periodKeyOf(at);
    final storageKey = '$tenantId:$periodKey:$key';
    final current = db.saasUsage[storageKey] ?? 0;
    final cap = key == 'invoices' ? plan.maxInvoicesPerMonth : null;
    if (cap != null && current + delta > cap) {
      throw StateError('سقف $key الشهري للخطة «${plan.id}» ($cap) '
          'سيُتجاوز بالاستخدام الجديد ($current + $delta) — مرفوض');
    }
    return db.run('saas-usage', (db) {
      db.saasUsage[storageKey] = current + delta;
      db.audit.append(
        actor: session.userId,
        action: 'saas-usage-recorded',
        docType: 'saas-usage',
        docRef: storageKey,
        payload: {'delta': delta, 'total': current + delta},
        at: at,
      );
      return current + delta;
    });
  }

  // ── الفوترة ──

  /// تجديد الاشتراك شهراً بفاتورة وقيد متوازن — المدير حصراً.
  /// يرفض: التجديد قبل انتهاء الفترة، أو الفاتورة المكررة لنفس الدورة.
  SaasInvoiceState renew({
    required UserSession session,
    required String tenantId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    final tenant = _requireTenant(tenantId);
    if (tenant.status != SaasTenantStatus.active) {
      throw StateError('المستأجر «$tenantId» غير نشط — التجديد مرفوض');
    }
    if (at.isBefore(tenant.periodEnd)) {
      throw StateError('فترة الاشتراك سارية حتى ${tenant.periodEnd.toIso8601String()} '
          '— التجديد المبكر مرفوض');
    }
    final plan = _requirePlan(tenant.planId);
    final periodKey = periodKeyOf(tenant.periodEnd);
    final cycleKey = '$tenantId:$periodKey';
    if (db.saasInvoices.any((i) => i.tenantId == tenantId && i.periodKey == periodKey)) {
      throw StateError('فاتورة دورة $periodKey صادرة مسبقاً للمستأجر '
          '«$tenantId» — لا تكرار');
    }
    return db.run('saas-renew', (db) {
      final invoice = SaasInvoiceState(
        id: 'SINV-${db.nextSequence('saas-invoice').toString().padLeft(6, '0')}',
        tenantId: tenantId,
        periodKey: periodKey,
        amountMinor: plan.monthlyFeeMinor,
        currency: plan.currency,
        at: at.toUtc(),
      );
      db.saasInvoices.add(invoice);
      db.saasInvoiceIndex[cycleKey] = invoice.id;
      db.journalEntries.add(JournalEntry.balanced(
        id: 'JE-${db.nextSequence('journal')}',
        at: at.toUtc(),
        docType: 'saas-renewal',
        docId: invoice.id,
        lines: [
          JournalLine(
            account: 'accounts-receivable-tenant-$tenantId',
            debitMinor: plan.monthlyFeeMinor,
            branchId: 1,
            warehouseId: 1,
            memo: 'اشتراك $periodKey للمستأجر $tenantId',
          ),
          JournalLine(
            account: 'saas-revenue',
            creditMinor: plan.monthlyFeeMinor,
            branchId: 1,
            warehouseId: 1,
            memo: 'إيراد اشتراك $periodKey للخطة ${plan.id}',
          ),
        ],
      ));
      final newPeriodEnd = _nextMonthly(tenant.periodEnd);
      db.saasTenants[tenantId] = tenant.withPeriod(
        periodStart: tenant.periodEnd,
        periodEnd: newPeriodEnd,
      );
      db.audit.append(
        actor: session.userId,
        action: 'saas-renewed',
        docType: 'saas-invoice',
        docRef: invoice.id,
        payload: {
          'tenantId': tenantId,
          'periodKey': periodKey,
          'amountMinor': plan.monthlyFeeMinor,
          'currency': plan.currency,
        },
        at: at,
      );
      return invoice;
    });
  }

  /// سداد فاتورة اشتراك من صندوق نقدي كاملة حصراً — يرفع رصيد الصندوق
  /// ويصفّي الذمم عبر بوابة الإيداع بحساب التصفية نفسه.
  SaasPaymentState payInvoice({
    required UserSession session,
    required String invoiceId,
    required String registerId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    final matches = db.saasInvoices.where((i) => i.id == invoiceId).toList();
    if (matches.isEmpty) {
      throw StateError('فاتورة الاشتراك «$invoiceId» غير موجودة');
    }
    final invoice = matches.first;
    if (invoice.paid) {
      throw StateError('الفاتورة «$invoiceId» مسددة مسبقاً '
          '(${invoice.paymentRef}) — لا سداد مكرر');
    }
    // عملة الصندوق تطابق عملة الفاتورة — لا تحويل ضمن السداد.
    final register = cash.requireActive(registerId);
    if (register.currencyCode != invoice.currency) {
      throw RegisterCurrencyMismatchException(
          registerId, register.currencyCode, invoice.currency);
    }
    final tenant = _requireTenant(invoice.tenantId);
    if (tenant.status == SaasTenantStatus.cancelled) {
      throw StateError('المستأجر «${tenant.id}» ملغى — السداد مرفوض');
    }
    return db.run('saas-pay-invoice', (db) {
      cash.deposit(
        session: session,
        registerId: registerId,
        amountMinor: invoice.amountMinor,
        memo: 'سداد فاتورة اشتراك ${invoice.id}',
        at: at,
        account: 'accounts-receivable-tenant-${invoice.tenantId}',
      );
      final payment = SaasPaymentState(
        id: 'SPAY-${db.nextSequence('saas-payment').toString().padLeft(6, '0')}',
        tenantId: invoice.tenantId,
        invoiceId: invoiceId,
        registerId: registerId,
        amountMinor: invoice.amountMinor,
        currency: invoice.currency,
        actor: session.userId,
        at: at.toUtc(),
      );
      db.saasPayments.add(payment);
      db.saasInvoices[db.saasInvoices.indexWhere((i) => i.id == invoiceId)] =
          invoice.withPaid(paymentRef: payment.id);
      db.audit.append(
        actor: session.userId,
        action: 'saas-invoice-paid',
        docType: 'saas-invoice',
        docRef: invoiceId,
        payload: {
          'paymentId': payment.id,
          'registerId': registerId,
          'amountMinor': invoice.amountMinor,
        },
        at: at,
      );
      return payment;
    });
  }

  /// إلغاء مستأجر — نهائي: يمنع كل العمليات حتى السداد.
  SaasTenantState cancelTenant({
    required UserSession session,
    required String tenantId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageSaas);
    final tenant = _requireTenant(tenantId);
    if (tenant.status == SaasTenantStatus.cancelled) {
      throw StateError('المستأجر «$tenantId» ملغى مسبقاً');
    }
    return db.run('saas-cancel', (db) {
      final updated = tenant.withStatus(SaasTenantStatus.cancelled);
      db.saasTenants[tenantId] = updated;
      db.audit.append(
        actor: session.userId,
        action: 'saas-tenant-cancelled',
        docType: 'saas-tenant',
        docRef: tenantId,
        payload: const {},
        at: at,
      );
      return updated;
    });
  }
}
