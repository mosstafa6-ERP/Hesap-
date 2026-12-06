// حارس سلامة مصفوفة الصلاحيات — نمط T6/T7 الموثق.
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  test('سطح الكاشير مقفول على أربع صلاحيات حرفاً بحرف (القرار د25)', () {
    final cashierPerms = Rbac.permissionsOf(Role.cashier);
    expect(
      cashierPerms,
      {
        Permission.sell,
        Permission.openOwnPosShift,
        Permission.closeOwnPosShift,
        Permission.refundSale,
      },
    );
    expect(cashierPerms.length, 4);
  });

  test('المحاسب وأمين المخزن محجوبان من وارديات POS بقوائم رفض صريحة', () {
    final sessionAcc = UserSession(userId: 'acc', role: Role.accountant, branchId: 1);
    final sessionWh = UserSession(userId: 'wh', role: Role.warehouseKeeper, branchId: 1);
    expect(Rbac.has(sessionAcc, Permission.openOwnPosShift), isFalse);
    expect(Rbac.has(sessionAcc, Permission.closeOwnPosShift), isFalse);
    expect(Rbac.has(sessionWh, Permission.openOwnPosShift), isFalse);
    expect(Rbac.has(sessionWh, Permission.closeOwnPosShift), isFalse);
  });

  test('T8: manageCustomers للمحاسب والمدير حصراً (نمط manageSuppliers)', () {
    expect(
      Rbac.matrix[Permission.manageCustomers],
      {Role.accountant, Role.manager},
    );
    final cashier = UserSession(userId: 'c', role: Role.cashier, branchId: 1);
    expect(Rbac.has(cashier, Permission.manageCustomers), isFalse);
  });

  test('T8: refundSale مربوطة بأدوار موثقة في وثيقة القرار', () {
    expect(
      Rbac.matrix[Permission.refundSale],
      {Role.cashier, Role.accountant, Role.manager},
    );
  });

  test('T8: voidInvoice للمدير حصراً', () {
    expect(Rbac.matrix[Permission.voidInvoice], {Role.manager});
  });

  test('اعتماد أمر الشراء للمدير حصراً (القرار د17)', () {
    expect(Rbac.matrix[Permission.approvePurchaseOrder], {Role.manager});
  });

  group('المدقق المركزي وخطاف تسجيل الرفض', () {
    test('رفض يمر عبر الخطاف ثم يرمي', () {
      final denials = <PermissionDeniedException>[];
      Rbac.addDenyHook(denials.add);
      final cashier = UserSession(userId: 'c-1', role: Role.cashier, branchId: 1);
      expect(
        () => Rbac.check(cashier, Permission.manageCustomers),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(denials.length, 1);
      expect(denials.first.permission, Permission.manageCustomers);
      expect(denials.first.role, Role.cashier);
    });

    test('السماح لا يرمي', () {
      final manager = UserSession(userId: 'm-1', role: Role.manager, branchId: 1);
      expect(() => Rbac.check(manager, Permission.manageCustomers), returnsNormally);
    });
  });
}
