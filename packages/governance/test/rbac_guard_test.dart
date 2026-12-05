import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  group('RbacGuard.requirePermission', () {
    test('المدير يملك كل الصلاحيات', () {
      for (final p in Permission.values) {
        expect(
          () => RbacGuard.requirePermission(
            Role.manager,
            p,
            operation: 'test-$p',
          ),
          returnsNormally,
          reason: 'المدير يجب أن يملك $p',
        );
      }
    });

    test('الكاشير يملك createSale و viewSales فقط', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.cashier,
          Permission.createSale,
          operation: 'createSale',
        ),
        returnsNormally,
      );
      expect(
        () => RbacGuard.requirePermission(
          Role.cashier,
          Permission.viewSales,
          operation: 'viewSales',
        ),
        returnsNormally,
      );
    });

    test('الكاشير لا يملك viewProfits — يُرفض', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.cashier,
          Permission.viewProfits,
          actorId: 7,
          operation: 'viewProfits',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('الكاشير لا يملك manageSettings — يُرفض', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.cashier,
          Permission.manageSettings,
          operation: 'openSettings',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('الكاشير لا يملك approvePurchase — يُرفض', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.cashier,
          Permission.approvePurchase,
          operation: 'approvePurchase',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('المحاسب لا يملك manageDevices/manageShifts — يُرفض', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.accountant,
          Permission.manageDevices,
          operation: 'manageDevices',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
      expect(
        () => RbacGuard.requirePermission(
          Role.accountant,
          Permission.manageShifts,
          operation: 'manageShifts',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('المحاسب لا يملك manageFiscalPeriods — يُرفض', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.accountant,
          Permission.manageFiscalPeriods,
          operation: 'closePeriod',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('أمين المخزن لا يملك viewProfits ولا viewCosts — يُرفض', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.storekeeper,
          Permission.viewProfits,
          operation: 'viewProfits',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
      expect(
        () => RbacGuard.requirePermission(
          Role.storekeeper,
          Permission.viewCosts,
          operation: 'viewCosts',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('أمين المخزن لا يملك createSale — يُرفض', () {
      expect(
        () => RbacGuard.requirePermission(
          Role.storekeeper,
          Permission.createSale,
          operation: 'createSale',
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });
  });

  group('RbacGuard.can (لين، للواجهة فقط)', () {
    test('can يُرجع true/false دون رمي', () {
      expect(RbacGuard.can(Role.manager, Permission.viewProfits), isTrue);
      expect(RbacGuard.can(Role.cashier, Permission.viewProfits), isFalse);
      expect(RbacGuard.can(Role.storekeeper, Permission.adjustInventory),
          isTrue);
    });
  });

  group('RolePermissions.forRole', () {
    test('المدير = كل الصلاحيات', () {
      expect(RolePermissions.forRole(Role.manager),
          equals(RolePermissions.all));
    });

    test('الكاشير لا يتجاوز صلاحيتين', () {
      expect(RolePermissions.forRole(Role.cashier).length, lessThanOrEqualTo(2));
    });
  });
}
