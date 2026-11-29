import '../rbac/permission.dart';
import '../rbac/rbac_guard.dart';
import '../rbac/user_session.dart';
import 'closed_period_exception.dart';
import 'fiscal_period.dart';
import 'period_status.dart';

/// **خدمة قفل الفترات المالية — ميثاق الحوكمة 2026.**
///
/// القاعدة العليا: جدول `fiscal_periods` للفترات المقفلة؛ أي قيد/فاتورة
/// بتاريخ داخل فترة مقفلة يُرفض، **إلا قيد تسوية خاص بصلاحية المدير**.
///
/// يُستدعى الفحص في **بداية كل دالة قيد أو فاتورة** (لا في نهايتها) لضمان
/// الرفض قبل أي تعديل للبيانات.
class PeriodLockingService {
  const PeriodLockingService._();

  /// **الفحص الرئيسي**: يتحقق أن التاريخ غير داخل فترة مقفلة، وإلا
  /// يُرمي [ClosedPeriodException].
  ///
  /// [date]: تاريخ العملية (تاريخ الفاتورة/القيد).
  /// [periods]: كل الفترات المالية المسجَّلة.
  /// [session]: جلسة المستخدم — لمعرفة إن كان مديراً يُسمح له بقيد تسوية.
  /// [isSettlementEntry]: هل العملية قيد تسوية؟ (المدير فقط يُسمح له
  ///   بقيد تسوية في فترة مقفلة).
  /// [operation]: اسم العملية لرسالة الخطأ والسجل.
  static void assertEditable({
    required DateTime date,
    required List<FiscalPeriod> periods,
    required UserSession session,
    bool isSettlementEntry = false,
    String operation = 'unspecified',
  }) {
    final covering = periods.where((p) => p.covers(date)).toList();
    if (covering.isEmpty) return; // لا فترة تغطي هذا التاريخ — مسموح.

    for (final p in covering) {
      if (!p.isClosed) continue; // فترة مفتوحة — مسموح.

      // فترة مقفلة: فقط قيد تسوية من مدير يُسمح.
      if (isSettlementEntry) {
        RbacGuard.require(
          session,
          Permission.postClosedPeriodSettlement,
          operation: 'PeriodLock.settlementInClosed(${p.name})',
        );
        // مدير + قيد تسوية → مسموح في هذه الفترة، استمر.
        continue;
      }
      // غير تسوية في فترة مقفلة → رفض قاطع (حتى للمدير).
      throw ClosedPeriodException(
        period: p,
        operation: operation,
        date: date,
        actorId: session.userId,
      );
    }
  }

  /// فحص لين (bool) دون رمي — للواجهة فقط.
  static bool isEditable(
    DateTime date,
    List<FiscalPeriod> periods,
  ) {
    for (final p in periods) {
      if (p.covers(date) && p.isClosed) return false;
    }
    return true;
  }

  /// يُغلق فترة — المدير فقط. يُستدعى عبر [RbacGuard] في طبقة الخدمة.
  static FiscalPeriod closePeriod(
    FiscalPeriod period,
    UserSession session,
  ) {
    RbacGuard.require(
      session,
      Permission.manageFiscalPeriods,
      operation: 'PeriodLock.close(${period.name})',
    );
    return FiscalPeriod(
      id: period.id,
      name: period.name,
      startDate: period.startDate,
      endDate: period.endDate,
      status: PeriodStatus.closed,
    );
  }
}
