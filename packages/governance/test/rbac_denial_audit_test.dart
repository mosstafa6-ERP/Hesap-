import 'package:governance/governance.dart';
import 'package:test/test.dart';

/// **خطاف تسجيل الرفض** — كل محاولة اختراق عبر [RbacGuard] تُمرَّر إلى
/// [RbacGuard.deniedSink] تلقائياً قبل رمي الاستثناء، فتصبح المحاولات
/// المرفوضة قابلة للتدقيق الأمني (outcome=denied في audit_log).
void main() {
  final collected = <AccessDeniedException>[];

  setUp(() {
    collected.clear();
    RbacGuard.deniedSink = collected.add;
  });

  tearDown(() {
    RbacGuard.deniedSink = null; // عزل الاختبارات
  });

  UserSession cashierSession() => UserSession.open(
        userId: 8,
        role: Role.cashier,
        deviceId: 'dev-cash',
        shiftId: 1,
        branchId: 1,
        duration: const Duration(hours: 1),
      );

  test('الرفض يُستدعى في الخطاف مع تفاصيل كاملة', () {
    final s = cashierSession();
    expect(
      () => RbacGuard.require(s, Permission.viewProfits, operation: 'profits'),
      throwsA(isA<AccessDeniedException>()),
    );
    expect(collected, hasLength(1));
    final d = collected.single;
    expect(d.role, Role.cashier);
    expect(d.permission, Permission.viewProfits);
    expect(d.operation, 'profits');
    expect(d.actorId, 8);
  });

  test('كل رفض متكرر يُسجَّل — عدّاد المحاولات يعمل', () {
    final s = cashierSession();
    for (var i = 0; i < 3; i++) {
      try {
        RbacGuard.require(s, Permission.manageSettings, operation: 'probe#$i');
        fail('محاولة #$i نجحت — الاختراق ممكن!');
      } on AccessDeniedException {
        // متوقَّع — والخطاف سجّل المحاولة.
      }
    }
    expect(collected, hasLength(3));
    expect(collected.map((e) => e.operation).toList(),
        ['probe#0', 'probe#1', 'probe#2']);
  });

  test('النجاح لا يُسجَّل في الخطاف — فقط الرفض', () {
    RbacGuard.require(cashierSession(), Permission.createSale, operation: 'sale');
    expect(collected, isEmpty);
  });

  test('الخطاف لا يلغي الرمي — الاستثناء يُرمى بعد التسجيل', () {
    expect(
      () => RbacGuard.requirePermission(
        Role.storekeeper,
        Permission.viewCosts,
        actorId: 5,
        operation: 'costPeek',
      ),
      throwsA(isA<AccessDeniedException>()),
    );
    expect(collected.single.actorId, 5);
  });

  test('خطاف فارغ = وضع المكتبة الخالص بلا تسجيل ولا أعطال', () {
    RbacGuard.deniedSink = null;
    final s = cashierSession();
    expect(
      () => RbacGuard.require(s, Permission.viewProfits, operation: 'x'),
      throwsA(isA<AccessDeniedException>()),
    );
    expect(collected, isEmpty);
  });
}
