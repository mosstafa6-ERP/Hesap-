/// الصلاحيات الدقيقة في حساب+ — ميثاق الحوكمة 2026.
///
/// كل صلاحية تمثّل إجراءً حساساً يتطلب [RbacGuard.requirePermission] قبل
/// التنفيذ. الأدوار تُمنح مجموعات منها عبر [RolePermissions].
enum Permission {
  // ── البيع ──
  /// إنشاء فاتورة بيع.
  createSale,

  /// عرض المبيعات (بلا أرباح/تكلفة).
  viewSales,

  /// إنشاء مرتجع بيع.
  refundSale,

  // ── الشراء ──
  /// إنشاء طلب شراء (Draft/Pending).
  createPurchase,

  /// اعتماد طلب شراء فوق الحد — مدير فقط.
  approvePurchase,

  /// عرض المشتريات.
  viewPurchases,

  // ── المدفوعات والقيود ──
  /// إنشاء سداد.
  createPayment,

  /// عرض المدفوعات.
  viewPayments,

  /// تسوية حساب.
  settlePayment,

  /// قيد تسوية في فترة مقفلة — مدير فقط.
  postClosedPeriodSettlement,

  // ── المخزون ──
  /// تعديل كمية مخزون (تسوية جرد).
  adjustInventory,

  /// عرض المخزون والكميات.
  viewInventory,

  /// حذف صنف (حذف منطقي Soft Delete فقط).
  deleteProduct,

  // ── المال الحساس ──
  /// عرض الأرباح — ممنوع على الكاشير وأمين المخزن.
  viewProfits,

  /// عرض التكاليف — ممنوع على الكاشير وأمين المخزن.
  viewCosts,

  /// عرض التقارير المالية.
  viewReports,

  // ── الإعدادات ──
  /// إدارة الأجهزة — مدير فقط.
  manageDevices,

  /// إدارة الورديات — مدير فقط.
  manageShifts,

  /// الإعدادات العامة — مدير فقط.
  manageSettings,

  /// إدارة الفترات المالية (قفل/فتح) — مدير فقط.
  manageFiscalPeriods,
}

/// التسمية العربية للصلاحية لعرضها في السجلات.
String permissionLabelAr(Permission p) {
  switch (p) {
    case Permission.createSale:
      return 'إنشاء بيع';
    case Permission.viewSales:
      return 'عرض المبيعات';
    case Permission.refundSale:
      return 'مرتجع بيع';
    case Permission.createPurchase:
      return 'إنشاء شراء';
    case Permission.approvePurchase:
      return 'اعتماد شراء';
    case Permission.viewPurchases:
      return 'عرض المشتريات';
    case Permission.createPayment:
      return 'إنشاء سداد';
    case Permission.viewPayments:
      return 'عرض المدفوعات';
    case Permission.settlePayment:
      return 'تسوية حساب';
    case Permission.postClosedPeriodSettlement:
      return 'قيد تسوية في فترة مقفلة';
    case Permission.adjustInventory:
      return 'تعديل مخزون';
    case Permission.viewInventory:
      return 'عرض مخزون';
    case Permission.deleteProduct:
      return 'حذف صنف';
    case Permission.viewProfits:
      return 'عرض الأرباح';
    case Permission.viewCosts:
      return 'عرض التكاليف';
    case Permission.viewReports:
      return 'عرض التقارير';
    case Permission.manageDevices:
      return 'إدارة الأجهزة';
    case Permission.manageShifts:
      return 'إدارة الورديات';
    case Permission.manageSettings:
      return 'الإعدادات العامة';
    case Permission.manageFiscalPeriods:
      return 'إدارة الفترات المالية';
  }
}
