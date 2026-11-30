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

  /// **فحص سلامة مصفوفة الصلاحيات** — يُرجع قائمة المخالفات الفارغة إن
  /// كانت المصفوفة مطابقة للميثاق تماماً.
  ///
  /// القواعد المتحقَّق منها:
  /// 1. كل قيمة في [Permission.values] ممنوحة للمدير — لا صلاحية يتيمة
  ///    ينساها مطوّر عند إضافة enum جديد.
  /// 2. قواعد الرفض الصريحة للميثاق: الكاشير بلا أرباح/تكاليف/تقارير/
  ///    إعدادات/شراء؛ أمين المخزن بلا أسعار/فواتير مالية/أرباح/إعدادات/
  ///    بيع؛ المحاسب بلا إعدادات أجهزة/ورديات/فترات/اعتماد/مخزون.
  /// 3. أي دور غير المدير لا يملك صلاحيات خارج قائمة صريحة — المصفوفة
  ///    **قائمة منح** لا قائمة منع.
  ///
  /// يُستدعى في اختبار سلامة دوري — أي تعديل لاحق على الجداول يفشل
  /// الاختبار إن خالف الميثاق.
  static List<String> validateIntegrity() {
    final violations = <String>[];

    // القاعدة 1: المدير يملك كل صلاحية معرَّفة في النظام.
    for (final p in Permission.values) {
      if (!manager.contains(p)) {
        violations.add(
          'المدير لا يملك «${permissionLabelAr(p)}» (${p.name}) — '
          'المدير يجب أن يملك كل الصلاحيات المعرَّفة.',
        );
      }
    }

    // القاعدة 2: قواعد الرفض الصريحة للميثاق.
    const cashierForbidden = {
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
    for (final p in cashierForbidden) {
      if (cashier.contains(p)) {
        violations.add(
          'الكاشير يملك «${permissionLabelAr(p)}» — ممنوع قطعاً '
          '(بيع + وردية فقط).',
        );
      }
    }

    const storekeeperForbidden = {
      Permission.viewProfits,
      Permission.viewCosts,
      Permission.viewSales,
      Permission.createSale,
      Permission.createPayment,
      Permission.settlePayment,
      Permission.refundSale,
      Permission.manageDevices,
      Permission.manageShifts,
      Permission.manageSettings,
      Permission.manageFiscalPeriods,
      Permission.approvePurchase,
      Permission.deleteProduct,
    };
    for (final p in storekeeperForbidden) {
      if (storekeeper.contains(p)) {
        violations.add(
          'أمين المخزن يملك «${permissionLabelAr(p)}» — ممنوع قطعاً '
          '(كميات ومخزون فقط، لا أسعار ولا فواتير مالية).',
        );
      }
    }

    const accountantForbidden = {
      Permission.manageDevices,
      Permission.manageShifts,
      Permission.manageSettings,
      Permission.manageFiscalPeriods,
      Permission.approvePurchase,
      Permission.postClosedPeriodSettlement,
      Permission.adjustInventory,
      Permission.deleteProduct,
    };
    for (final p in accountantForbidden) {
      if (accountant.contains(p)) {
        violations.add(
          'المحاسب يملك «${permissionLabelAr(p)}» — ممنوع قطعاً '
          '(مال وتقارير فقط، لا إعدادات أجهزة/ورديات/فترات ولا اعتماد).',
        );
      }
    }

    // القاعدة 3: لا دور يملك صلاحية خارج النطاق المعرَّف (دفاع ضد
    // إضافة enum جديد دون تحديث الجداول — يلتقطها فحص المدير أعلاه،
    // وهنا نتحقق أن الجداول لا تحوي تكراراً خفياً عبر مقارنة الأحجام).
    if (manager.length != Permission.values.length) {
      violations.add(
        'جدول المدير (${manager.length} صلاحية) لا يطابق عدد '
        'الصلاحيات المعرَّفة (${Permission.values.length}) — تكرار أو نقص.',
      );
    }

    return violations;
  }
}
