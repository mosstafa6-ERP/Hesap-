import 'package:governance/governance.dart';

import '../db/app_transaction.dart';

/// **خدمة الإعدادات** — حد الاعتماد (Maker-Checker) والفترات المالية.
/// كلاهما صلاحيات مدير حصراً في المصفوفة.
class SettingsService {
  const SettingsService();

  /// تعيين حد الاعتماد لعملة — المدير فقط. الحد غير سالب.
  Future<void> setApprovalThreshold(
    UserSession session, {
    required String currencyCode,
    required int thresholdMinor,
    required AppTransactionProvider db,
  }) {
    return db.transaction<void>((txn) async {
      RbacGuard.require(
        session,
        Permission.manageSettings,
        operation: 'SettingsService.setApprovalThreshold',
      );
      IntAudit.requireNonNegative(thresholdMinor, field: 'threshold');
      await txn.saveApprovalThreshold(currencyCode, thresholdMinor);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'setApprovalThreshold',
        entityType: 'setting',
        entityId: currencyCode.hashCode,
        afterState: '$currencyCode=$thresholdMinor',
      );
    });
  }

  /// إضافة فترة مالية — المدير فقط.
  Future<void> addFiscalPeriod(
    UserSession session, {
    required FiscalPeriod period,
    required AppTransactionProvider db,
  }) {
    return db.transaction<void>((txn) async {
      RbacGuard.require(
        session,
        Permission.manageFiscalPeriods,
        operation: 'SettingsService.addFiscalPeriod',
      );
      if (!period.endDate.isAfter(period.startDate)) {
        throw ArgumentError('نهاية الفترة يجب أن تكون بعد بدايتها.');
      }
      await txn.saveFiscalPeriod(period);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'addFiscalPeriod',
        entityType: 'fiscal_period',
        entityId: period.id,
        afterState: '${period.name} [${period.status.name}]',
      );
    });
  }

  /// قفل فترة — المدير فقط عبر [PeriodLockingService.closePeriod].
  Future<FiscalPeriod> closeFiscalPeriod(
    UserSession session, {
    required int periodId,
    required AppTransactionProvider db,
  }) {
    return db.transaction<FiscalPeriod>((txn) async {
      RbacGuard.require(
        session,
        Permission.manageFiscalPeriods,
        operation: 'SettingsService.closeFiscalPeriod',
      );
      final periods = await txn.fiscalPeriods();
      final period = periods.where((p) => p.id == periodId).firstOrNull;
      if (period == null) {
        throw StateError('الفترة #$periodId غير موجودة.');
      }
      final closed = PeriodLockingService.closePeriod(period, session);
      // حفظ: استبدال الفترة القديمة بالمغلقة.
      await txn.saveFiscalPeriod(closed);
      await AuditLog.record(
        txn: txn,
        actorId: session.userId,
        deviceId: session.deviceId,
        operation: 'closeFiscalPeriod',
        entityType: 'fiscal_period',
        entityId: periodId,
        beforeState: period.status.name,
        afterState: closed.status.name,
      );
      return closed;
    });
  }

  /// عرض الفترات — المدير فقط (قيود إدارية).
  Future<List<FiscalPeriod>> fiscalPeriods(
    UserSession session, {
    required AppTransactionProvider db,
  }) {
    return db.transaction<List<FiscalPeriod>>((txn) async {
      RbacGuard.require(
        session,
        Permission.manageFiscalPeriods,
        operation: 'SettingsService.fiscalPeriods',
      );
      return txn.fiscalPeriods();
    });
  }
}
