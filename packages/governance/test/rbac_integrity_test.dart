import 'package:governance/governance.dart';
import 'package:test/test.dart';

/// فحص سلامة مصفوفة الصلاحيات — يحرس جداول [RolePermissions] ضد
/// أي تعديل لاحق يخالف الميثاق: صلاحية يتيمة، أو رفض مُخترَق، أو
/// حجم جدول لا يطابق enum الصلاحيات.
void main() {
  group('فحص سلامة المصفوفة — القواعد العليا للميثاق', () {
    final violations = RolePermissions.validateIntegrity();

    test('المصفوفة مطابقة للميثاق — لا مخالفات', () {
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('المدير يملك كل صلاحية معرَّفة في النظام', () {
      for (final p in Permission.values) {
        expect(
          RolePermissions.has(Role.manager, p),
          isTrue,
          reason: 'المدير يجب أن يملك «${permissionLabelAr(p)}»',
        );
      }
    });

    test('حجم جدول المدير يطابق عدد الصلاحيات المعرَّفة', () {
      expect(
        RolePermissions.manager.length,
        Permission.values.length,
      );
    });

    test('الكاشير محجوب عن المال الحساس والإعدادات', () {
      const forbidden = {
        Permission.viewProfits,
        Permission.viewCosts,
        Permission.viewReports,
        Permission.manageDevices,
        Permission.manageShifts,
        Permission.manageSettings,
        Permission.manageFiscalPeriods,
        Permission.approvePurchase,
        Permission.createPurchase,
        Permission.adjustInventory,
        Permission.settlePayment,
        Permission.deleteProduct,
      };
      for (final p in forbidden) {
        expect(
          RolePermissions.has(Role.cashier, p),
          isFalse,
          reason: 'الكاشير يجب ألا يملك «${permissionLabelAr(p)}»',
        );
      }
    });

    test('أمين المخزن محجوب عن الأسعار والفواتير المالية', () {
      const forbidden = {
        Permission.viewProfits,
        Permission.viewCosts,
        Permission.viewSales,
        Permission.createSale,
        Permission.createPayment,
        Permission.settlePayment,
        Permission.refundSale,
        Permission.approvePurchase,
        Permission.manageSettings,
      };
      for (final p in forbidden) {
        expect(
          RolePermissions.has(Role.storekeeper, p),
          isFalse,
          reason: 'أمين المخزن يجب ألا يملك «${permissionLabelAr(p)}»',
        );
      }
    });

    test('المحاسب محجوب عن الإعدادات والاعتماد والمخزون', () {
      const forbidden = {
        Permission.manageDevices,
        Permission.manageShifts,
        Permission.manageSettings,
        Permission.manageFiscalPeriods,
        Permission.approvePurchase,
        Permission.postClosedPeriodSettlement,
        Permission.adjustInventory,
        Permission.deleteProduct,
      };
      for (final p in forbidden) {
        expect(
          RolePermissions.has(Role.accountant, p),
          isFalse,
          reason: 'المحاسب يجب ألا يملك «${permissionLabelAr(p)}»',
        );
      }
    });

    test('مسارات المنح المتوقعة تعمل — التأكد أن الفحص لا يجمّد الأخطاء', () {
      // الكاشير يبيع ويعرض مبيعاته فقط.
      expect(RolePermissions.has(Role.cashier, Permission.createSale), isTrue);
      expect(RolePermissions.has(Role.cashier, Permission.viewSales), isTrue);
      // أمين المخزن يضبط الكميات ويصنع Draft شراء.
      expect(
        RolePermissions.has(Role.storekeeper, Permission.adjustInventory),
        isTrue,
      );
      expect(
        RolePermissions.has(Role.storekeeper, Permission.createPurchase),
        isTrue,
      );
      // المحاسب مال وتقارير.
      expect(
        RolePermissions.has(Role.accountant, Permission.settlePayment),
        isTrue,
      );
      expect(
        RolePermissions.has(Role.accountant, Permission.viewReports),
        isTrue,
      );
    });
  });
}
