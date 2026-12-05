import 'permission.dart';
import 'role.dart';

/// جدول منح الصلاحيات لكل دور — ميثاق الحوكمة 2026.
///
/// القواعد العليا (لا تُتجاوز):
///  - **مدير**: كل الصلاحيات بما فيها الإعدادات وقفل الفترات والاعتماد.
///  - **محاسب**: المال والتقارير، **لا** إعدادات الأجهزة/الورديات/الفترات.
///  - **كاشير**: بيع + وردية خاصة فقط، **لا** أرباح/تكلفة/إعدادات.
///  - **أمين مخزن**: كميات ومخزون، **لا** أسعار/فواتير مالية.
class RolePermissions {
  const RolePermissions._();

  /// كل الصلاحيات — يستخدمها المدير.
  static const Set<Permission> all = {
    Permission.createSale,
    Permission.viewSales,
    Permission.refundSale,
    Permission.createPurchase,
    Permission.approvePurchase,
    Permission.viewPurchases,
    Permission.createPayment,
    Permission.viewPayments,
    Permission.settlePayment,
    Permission.postClosedPeriodSettlement,
    Permission.adjustInventory,
    Permission.viewInventory,
    Permission.deleteProduct,
    Permission.viewProfits,
    Permission.viewCosts,
    Permission.viewReports,
    Permission.manageDevices,
    Permission.manageShifts,
    Permission.manageSettings,
    Permission.manageFiscalPeriods,
  };

  /// صلاحيات المدير — كل شيء.
  static const Set<Permission> manager = all;

  /// صلاحيات المحاسب — مال وتقارير، بلا إعدادات أجهزة/ورديات/فترات/اعتماد.
  static const Set<Permission> accountant = {
    Permission.viewSales,
    Permission.refundSale,
    Permission.createPurchase,
    Permission.viewPurchases,
    Permission.createPayment,
    Permission.viewPayments,
    Permission.settlePayment,
    Permission.viewProfits,
    Permission.viewCosts,
    Permission.viewReports,
  };

  /// صلاحيات الكاشير — بيع وعرض مبيعات فقط (وردية خاصة).
  /// ممنوع: الأرباح، التكاليف، التقارير، الإعدادات، الشراء، المخزون.
  static const Set<Permission> cashier = {
    Permission.createSale,
    Permission.viewSales,
  };

  /// صلاحيات أمين المخزون — كميات ومخزون فقط.
  /// ممنوع: الأسعار، الفواتير المالية، الأرباح، الإعدادات.
  static const Set<Permission> storekeeper = {
    Permission.adjustInventory,
    Permission.viewInventory,
    Permission.createPurchase, // طلب شراء Draft فقط — لا اعتماد
    Permission.viewPurchases,
  };

  /// يُرجع الصلاحيات الممنوحة للدور. يُرمى [ArgumentError] لدور غير معروف.
  static Set<Permission> forRole(Role role) {
    switch (role) {
      case Role.manager:
        return manager;
      case Role.accountant:
        return accountant;
      case Role.cashier:
        return cashier;
      case Role.storekeeper:
        return storekeeper;
    }
  }

  /// هل الدور يملك الصلاحية؟
  static bool has(Role role, Permission permission) =>
      forRole(role).contains(permission);
}
