/// الولاء — بطاقة T21 (ب): نقاط اكتساب واستبدال وعروض موسمية.
///
/// - القاعدة: نقاط لكل 1000 وحدة مصغرة مستهلكة، لكل عملة قاعدة مستقلة
///   (`loyaltyRules`) — الحساب الصحيح حصراً (القاعدة 1: لا كسور مالية).
/// - الاكتساب مرتبط بمرجع فاتورة فريد — لا اكتساب مكرر لنفس الفاتورة.
/// - العروض: مكافأة نقاط ثابتة بشرط حد أدنى للفاتورة داخل نافذة زمنية —
///   تُطبق مرة واحدة لكل فاتورة (`loyaltyLedger` مرجع الفحص).
/// - الصلاحيات: ضبط القواعد وإدارة الحسابات والعروض → `manageCustomers`
///   (المحاسب والمدير)؛ الاكتساب والاستبدال عند نقطة البيع → `sell`.
/// - كل كتابة عبر [InMemoryDb.run] — الذرّية الكاملة بلا أثر عند الفشل.
/// - جداول T21 تُدار هنا حصراً ولا يدخلها النسخ الاحتياطي (بطاقة T19)
///   — سلوك موثق في رسالة الدفع.
library;

import 'package:governance/governance.dart';

import 'in_memory_db.dart';

/// قاعدة اكتساب النقاط لعملة معينة.
class LoyaltyRuleState {
  final String currency;
  final int pointsPerThousandMinor;

  const LoyaltyRuleState({
    required this.currency,
    required this.pointsPerThousandMinor,
  });
}

/// حالة حساب ولاء عميل — غير قابلة للتعديل، تُستبدل بنسخة جديدة.
class LoyaltyAccountState {
  final String customerId;
  final int points;
  final int lifetimeEarned;
  final int lifetimeRedeemed;
  final bool suspended;
  final SoftDeleteState deletion;

  const LoyaltyAccountState({
    required this.customerId,
    required this.points,
    this.lifetimeEarned = 0,
    this.lifetimeRedeemed = 0,
    this.suspended = false,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  LoyaltyAccountState withPoints({
    required int points,
    required int earnedDelta,
    required int redeemedDelta,
  }) =>
      LoyaltyAccountState(
        customerId: customerId,
        points: points,
        lifetimeEarned: lifetimeEarned + earnedDelta,
        lifetimeRedeemed: lifetimeRedeemed + redeemedDelta,
        suspended: suspended,
        deletion: deletion,
      );

  LoyaltyAccountState withSuspended({required bool suspended}) =>
      LoyaltyAccountState(
        customerId: customerId,
        points: points,
        lifetimeEarned: lifetimeEarned,
        lifetimeRedeemed: lifetimeRedeemed,
        suspended: suspended,
        deletion: deletion,
      );

  LoyaltyAccountState withDeletion(SoftDeleteState deletion) =>
      LoyaltyAccountState(
        customerId: customerId,
        points: points,
        lifetimeEarned: lifetimeEarned,
        lifetimeRedeemed: lifetimeRedeemed,
        suspended: suspended,
        deletion: deletion,
      );
}

/// نوع حركة الولاء.
enum LoyaltyEntryKind { earn, redeem, offerBonus }

/// حركة ولاء إلحاقية بسلسلة سجل موحدة.
class LoyaltyLedgerEntry {
  final String id;
  final String customerId;
  final LoyaltyEntryKind kind;
  final int pointsDelta;
  final String? invoiceRef;
  final String? offerId;
  final String memo;
  final String actor;
  final DateTime at;

  const LoyaltyLedgerEntry({
    required this.id,
    required this.customerId,
    required this.kind,
    required this.pointsDelta,
    required this.memo,
    required this.actor,
    required this.at,
    this.invoiceRef,
    this.offerId,
  });
}

/// عرض ولاء موسمي — مكافأة نقاط بشرط حد أدنى للفاتورة داخل نافذة زمنية.
class LoyaltyOfferState {
  final String id;
  final String name;
  final int bonusPoints;
  final int minInvoiceMinor;
  final DateTime from;
  final DateTime to;
  final SoftDeleteState deletion;

  const LoyaltyOfferState({
    required this.id,
    required this.name,
    required this.bonusPoints,
    required this.minInvoiceMinor,
    required this.from,
    required this.to,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  bool activeAt(DateTime at) =>
      !at.isBefore(from) && !at.isAfter(to) && !isDeleted;
}

/// خدمة الولاء — قواعد وحسابات واكتساب واستبدال وعروض.
class LoyaltyService {
  final InMemoryDb db;

  LoyaltyService(this.db);

  LoyaltyAccountState _requireAccount(String customerId) {
    final account = db.loyaltyAccounts[customerId];
    if (account == null || account.isDeleted) {
      throw StateError('حساب ولاء العميل «$customerId» غير موجود');
    }
    return account;
  }

  // ── القواعد ──

  /// ضبط قاعدة اكتساب لعملة — المحاسب والمدير.
  LoyaltyRuleState setRule({
    required UserSession session,
    required String currency,
    required int pointsPerThousandMinor,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCustomers);
    IntAudit.requirePositive(pointsPerThousandMinor,
        name: 'pointsPerThousandMinor');
    if (currency.trim().isEmpty) {
      throw ArgumentError('عملة القاعدة إلزامية');
    }
    return db.run('loyalty-set-rule', (db) {
      final rule = LoyaltyRuleState(
        currency: currency,
        pointsPerThousandMinor: pointsPerThousandMinor,
      );
      db.loyaltyRules[currency] = rule;
      db.audit.append(
        actor: session.userId,
        action: 'loyalty-rule-set',
        docType: 'loyalty-rule',
        docRef: currency,
        payload: {'pointsPerThousandMinor': pointsPerThousandMinor},
        at: at,
      );
      return rule;
    });
  }

  // ── الحسابات ──

  /// فتح حساب ولاء لعميل قائم — المحاسب والمدير. العميل مجهول مرفوض.
  LoyaltyAccountState ensureAccount({
    required UserSession session,
    required String customerId,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCustomers);
    final existing = db.loyaltyAccounts[customerId];
    if (existing != null && !existing.isDeleted) return existing;
    if (!db.customers.containsKey(customerId) ||
        db.customers[customerId]!.isDeleted) {
      throw StateError('العميل «$customerId» غير موجود — لا حساب ولاء');
    }
    return db.run('loyalty-ensure', (db) {
      final account =
          LoyaltyAccountState(customerId: customerId, points: 0);
      db.loyaltyAccounts[customerId] = account;
      db.audit.append(
        actor: session.userId,
        action: 'loyalty-account-opened',
        docType: 'loyalty-account',
        docRef: customerId,
        payload: const {},
        at: at,
      );
      return account;
    });
  }

  /// إيقاف حساب — المحاسب والمدير. الحساب الموقوف يمنع الاكتساب والاستبدال.
  LoyaltyAccountState setSuspended({
    required UserSession session,
    required String customerId,
    required bool suspended,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCustomers);
    final account = _requireAccount(customerId);
    if (account.suspended == suspended) {
      throw StateError('حساب «$customerId» بحالة الإيقاف المطلوبة مسبقاً');
    }
    return db.run('loyalty-suspend', (db) {
      final updated = account.withSuspended(suspended: suspended);
      db.loyaltyAccounts[customerId] = updated;
      db.audit.append(
        actor: session.userId,
        action: suspended ? 'loyalty-account-suspended' : 'loyalty-account-resumed',
        docType: 'loyalty-account',
        docRef: customerId,
        payload: const {},
        at: at,
      );
      return updated;
    });
  }

  // ── الاكتساب والاستبدال ──

  /// اكتساب نقاط من فاتورة — بصلاحية البيع (نقطة البيع). مرجع الفاتورة
  /// فريد — التكرار مرفوض. المبلغ تحت 1000 وحدة مصغرة لا يمنح نقاطاً.
  LoyaltyLedgerEntry earn({
    required UserSession session,
    required String customerId,
    required String invoiceId,
    required String currency,
    required int amountMinor,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.sell);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    final account = _requireAccount(customerId);
    if (account.suspended) {
      throw StateError('حساب ولاء «$customerId» موقوف — الاكتساب مرفوض');
    }
    final rule = db.loyaltyRules[currency];
    if (rule == null) {
      throw StateError('لا قاعدة اكتساب لعملة «$currency» — ضبط القاعدة أولاً');
    }
    if (db.loyaltyLedger.any((e) =>
        e.kind == LoyaltyEntryKind.earn && e.invoiceRef == invoiceId)) {
      throw StateError('فاتورة «$invoiceId» اكتسبت نقاطها مسبقاً — لا تكرار');
    }
    final points = (amountMinor ~/ 1000) * rule.pointsPerThousandMinor;
    if (points <= 0) {
      throw StateError('المبلغ $amountMinor دون ألف وحدة مصغرة — '
          'لا نقاط مستحقة');
    }
    return db.run('loyalty-earn', (db) {
      final entry = LoyaltyLedgerEntry(
        id: 'LOY-${db.nextSequence('loyalty').toString().padLeft(6, '0')}',
        customerId: customerId,
        kind: LoyaltyEntryKind.earn,
        pointsDelta: points,
        invoiceRef: invoiceId,
        memo: 'اكتساب من فاتورة $invoiceId ($amountMinor $currency)',
        actor: session.userId,
        at: at.toUtc(),
      );
      db.loyaltyLedger.add(entry);
      db.loyaltyAccounts[customerId] = account.withPoints(
        points: account.points + points,
        earnedDelta: points,
        redeemedDelta: 0,
      );
      db.audit.append(
        actor: session.userId,
        action: 'loyalty-points-earned',
        docType: 'loyalty-ledger',
        docRef: entry.id,
        payload: {
          'customerId': customerId,
          'invoiceRef': invoiceId,
          'points': points,
        },
        at: at,
      );
      return entry;
    });
  }

  /// استبدال نقاط — بصلاحية البيع. لا استبدال يتجاوز الرصيد أو يساوي صفراً.
  LoyaltyLedgerEntry redeem({
    required UserSession session,
    required String customerId,
    required int points,
    required String memo,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.sell);
    IntAudit.requirePositive(points, name: 'points');
    final account = _requireAccount(customerId);
    if (account.suspended) {
      throw StateError('حساب ولاء «$customerId» موقوف — الاستبدال مرفوض');
    }
    if (points > account.points) {
      throw StateError('الرصيد ${account.points} لا يكفي استبدال $points نقطة '
          '— العميل «$customerId»');
    }
    return db.run('loyalty-redeem', (db) {
      final entry = LoyaltyLedgerEntry(
        id: 'LOY-${db.nextSequence('loyalty').toString().padLeft(6, '0')}',
        customerId: customerId,
        kind: LoyaltyEntryKind.redeem,
        pointsDelta: -points,
        memo: memo,
        actor: session.userId,
        at: at.toUtc(),
      );
      db.loyaltyLedger.add(entry);
      db.loyaltyAccounts[customerId] = account.withPoints(
        points: account.points - points,
        earnedDelta: 0,
        redeemedDelta: points,
      );
      db.audit.append(
        actor: session.userId,
        action: 'loyalty-points-redeemed',
        docType: 'loyalty-ledger',
        docRef: entry.id,
        payload: {'customerId': customerId, 'points': points, 'memo': memo},
        at: at,
      );
      return entry;
    });
  }

  // ── العروض ──

  /// إنشاء عرض موسمي — المحاسب والمدير. النافذة الزمنية صحيحة إلزاماً.
  LoyaltyOfferState createOffer({
    required UserSession session,
    required String id,
    required String name,
    required int bonusPoints,
    required int minInvoiceMinor,
    required DateTime from,
    required DateTime to,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageCustomers);
    IntAudit.requirePositive(bonusPoints, name: 'bonusPoints');
    IntAudit.requirePositive(minInvoiceMinor, name: 'minInvoiceMinor');
    if (!to.isAfter(from)) {
      throw ArgumentError('نافذة العرض غير صالحة — النهاية بعد البداية');
    }
    if (db.loyaltyOffers.containsKey(id)) {
      throw StateError('العرض «$id» موجود مسبقاً — لا تكرار');
    }
    return db.run('loyalty-create-offer', (db) {
      final offer = LoyaltyOfferState(
        id: id,
        name: name,
        bonusPoints: bonusPoints,
        minInvoiceMinor: minInvoiceMinor,
        from: from.toUtc(),
        to: to.toUtc(),
      );
      db.loyaltyOffers[id] = offer;
      db.audit.append(
        actor: session.userId,
        action: 'loyalty-offer-created',
        docType: 'loyalty-offer',
        docRef: id,
        payload: {
          'bonusPoints': bonusPoints,
          'minInvoiceMinor': minInvoiceMinor,
          'from': from.toIso8601String(),
          'to': to.toIso8601String(),
        },
        at: at,
      );
      return offer;
    });
  }

  /// تطبيق عرض على فاتورة — مرة واحدة لكل (عرض، فاتورة) داخل النافذة
  /// وبالحد الأدنى المعتمد. يمنح النقاط لحساب العميل مباشرة.
  LoyaltyLedgerEntry applyOffer({
    required UserSession session,
    required String offerId,
    required String customerId,
    required String invoiceId,
    required int amountMinor,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.sell);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    final offer = db.loyaltyOffers[offerId];
    if (offer == null || offer.isDeleted) {
      throw StateError('العرض «$offerId» غير موجود');
    }
    if (!offer.activeAt(at.toUtc())) {
      throw StateError('العرض «$offerId» خارج نافذته الزمنية '
          '(${offer.from.toIso8601String()} → ${offer.to.toIso8601String()})');
    }
    if (amountMinor < offer.minInvoiceMinor) {
      throw StateError('الفاتورة $amountMinor دون حد العرض '
          '${offer.minInvoiceMinor} — غير مستحقة');
    }
    final account = _requireAccount(customerId);
    if (account.suspended) {
      throw StateError('حساب ولاء «$customerId» موقوف — العرض مرفوض');
    }
    if (db.loyaltyLedger.any((e) =>
        e.kind == LoyaltyEntryKind.offerBonus &&
        e.offerId == offerId &&
        e.invoiceRef == invoiceId)) {
      throw StateError('الفاتورة «$invoiceId» حصلت على العرض «$offerId» '
          'مسبقاً — لا تكرار');
    }
    return db.run('loyalty-apply-offer', (db) {
      final entry = LoyaltyLedgerEntry(
        id: 'LOY-${db.nextSequence('loyalty').toString().padLeft(6, '0')}',
        customerId: customerId,
        kind: LoyaltyEntryKind.offerBonus,
        pointsDelta: offer.bonusPoints,
        invoiceRef: invoiceId,
        offerId: offerId,
        memo: 'مكافأة العرض ${offer.id} (${offer.name}) لفاتورة $invoiceId',
        actor: session.userId,
        at: at.toUtc(),
      );
      db.loyaltyLedger.add(entry);
      db.loyaltyAccounts[customerId] = account.withPoints(
        points: account.points + offer.bonusPoints,
        earnedDelta: offer.bonusPoints,
        redeemedDelta: 0,
      );
      db.audit.append(
        actor: session.userId,
        action: 'loyalty-offer-applied',
        docType: 'loyalty-ledger',
        docRef: entry.id,
        payload: {
          'offerId': offerId,
          'invoiceRef': invoiceId,
          'customerId': customerId,
          'bonusPoints': offer.bonusPoints,
        },
        at: at,
      );
      return entry;
    });
  }
}
