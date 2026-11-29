/// الأدوار الوظيفية في حساب+ — ميثاق الحوكمة 2026.
///
/// كل دور يُقيَّد بمجموعة صلاحيات محددة في [RolePermissions]. التحقق
/// يتم مركزياً عبر [RbacGuard.requirePermission] في طبقة الخدمات، لا في
/// الواجهة (إخفاء الأزرار لا يُعدّ حماية).
enum Role {
  /// المدير — كل الصلاحيات بما فيها الإعدادات وقفل الفترات والاعتماد.
  manager,

  /// المحاسب — المال والتقارير، لا إعدادات الأجهزة/الورديات.
  accountant,

  /// الكاشير — بيع + وردية خاصة فقط، لا أرباح/تكلفة/إعدادات.
  cashier,

  /// أمين المخزن — كميات ومخزون، لا أسعار/فواتير مالية.
  storekeeper,
}

/// التسمية العربية للدور لعرضها في السجلات والواجهة.
String roleLabelAr(Role role) {
  switch (role) {
    case Role.manager:
      return 'مدير';
    case Role.accountant:
      return 'محاسب';
    case Role.cashier:
      return 'كاشير';
    case Role.storekeeper:
      return 'أمين مخزن';
  }
}
