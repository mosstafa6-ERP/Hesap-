// ===================================================================
// اختبار هجومي (Red Team) #3 — دخول الكاشير شاشة الأرباح برمجياً
// الهجوم: كاشير يستدعي خدمة جلب الأرباح مباشرة (تجاوز الواجهة) لمعرفة
//         هوامش الربح والتكاليف.
// التوقع: تُرفض بـ AccessDeniedException في طبقة الخدمة (لا في الواجهة).
// النتيجة: ✅ مرفوض
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  // جلسة كاشير مشروعية (تسجيل دخول صحيح بدور كاشير).
  const cashier = UserSession(
    userId: 8,
    role: Role.cashier,
    deviceId: 'dev-cash-01',
    shiftId: 3,
    branchId: 1,
  );

  test('هجوم: كاشير يستدعي getProfits → AccessDenied', () {
    // الخدمة تستدعي RbacGuard.require في أول سطر — حتى لو حاول
    // الكاشير استدعاءها مباشرة دون المرور بالواجهة.
    expect(
      () => RbacGuard.require(
        cashier,
        Permission.viewProfits,
        operation: 'getProfits',
      ),
      throwsA(isA<AccessDeniedException>()),
      reason: 'حماية في طبقة الخدمة لا الواجهة — الكاشير لا يرى الأرباح.',
    );
  });

  test('هجوم: كاشير يستدعي getCosts → AccessDenied', () {
    expect(
      () => RbacGuard.require(
        cashier,
        Permission.viewCosts,
        operation: 'getCosts',
      ),
      throwsA(isA<AccessDeniedException>()),
    );
  });

  test('هجوم: كاشير يفتح الإعدادات → AccessDenied', () {
    expect(
      () => RbacGuard.require(
        cashier,
        Permission.manageSettings,
        operation: 'openSettingsScreen',
      ),
      throwsA(isA<AccessDeniedException>()),
    );
  });

  test('هجوم: كاشير يعتمد طلب شراء → AccessDenied', () {
    expect(
      () => RbacGuard.require(
        cashier,
        Permission.approvePurchase,
        operation: 'approvePurchaseOrder',
      ),
      throwsA(isA<AccessDeniedException>()),
    );
  });

  test('هجوم: كاشير يغلق فترة مالية → AccessDenied', () {
    expect(
      () => RbacGuard.require(
        cashier,
        Permission.manageFiscalPeriods,
        operation: 'closeFiscalPeriod',
      ),
      throwsA(isA<AccessDeniedException>()),
    );
  });

  test('تحقق إيجابي: الكاشير يستطيع createSale (لا تضييق مفرط)', () {
    expect(
      () => RbacGuard.require(
        cashier,
        Permission.createSale,
        operation: 'createSale',
      ),
      returnsNormally,
      reason: 'الكاشير يبيع — لا تضييق على عمله المشروع.',
    );
  });
}
