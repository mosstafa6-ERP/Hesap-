/// الصلاحيات RBAC — خمسة أدوار (مدير، محاسب، كاشير، أمين مخزن، موارد بشرية)
/// ومدقق مركزي مع خطاف تسجيل رفض.
///
/// مصفوفة الصلاحيات مُتحقّق منها باختبار سلامة (guard test) يقفل سطح
/// الكاشير على أربع صلاحيات حرفاً بحرف، ويوثق دور كل صلاحية جديدة.
/// الرفض في طبقة الخدمة لا في الشاشة (البند 9 من Block D).
library;

enum Role {
  manager,
  accountant,
  cashier,
  warehouseKeeper,
  hr,
}

extension RoleLabel on Role {
  String get ar => switch (this) {
        Role.manager => 'مدير',
        Role.accountant => 'محاسب',
        Role.cashier => 'كاشير',
        Role.warehouseKeeper => 'أمين مخزن',
        Role.hr => 'موارد بشرية',
      };
}

enum Permission {
  sell,
  openOwnPosShift,
  closeOwnPosShift,
  closePosShift,
  manageSuppliers,
  manageCustomers,
  createPurchase,
  approvePurchaseOrder,
  createSupplierInvoice,
  settlePayment,
  createPayment,
  refundSale,
  voidInvoice,

  // واجهة 2026 — تنفيذ مباشر بقرار المالك:
  // إدارة الصناديق النقدية (إنشاء/تعطيل/تحويل بين صناديق) — المدير حصراً
  // (نمط voidInvoice الموثق).
  manageCashRegisters,
  // تحويل المخزون بين المستودعات وتسجيل الباركود — أمين المخزن والمدير.
  transferStock,
  // واجهة 2026 (بطاقة CI): إدارة المستخدمين والدخول (تسجيل حسابات/أدوار)
  // — المدير حصراً (نمط voidInvoice).
  manageUsers,
  // واجهة 2026 (بطاقة CI): إضافة المنتجات وتعيين سعر البيع الثابت مقابل
  // التكلفة المتغيرة — أمين المخزن والمدير (نمط transferStock).
  manageProducts,
  // بطاقة T15: الموارد البشرية (موظفون/حضور/إجازات/سلف/مسيوب أجور)
  // — المدير والمحاسب (نمط manageSuppliers).
  manageHr,
  // بطاقة T16: الأصول الثابتة والإهلاك وسندات المصروفات ومراكز التكلفة
  // — المدير والمحاسب (نمط manageHr).
  manageAssets,
  // بطاقة T20: المنصة كخدمة (خطط/اشتراكات/حدود استخدام/فوترة) —
  // المدير حصراً (نمط manageUsers الموثق).
  manageSaas,
  // بطاقة T21: الإقفال المالي وإعادة فتح الفترات — المدير حصراً.
  closePeriods,
  // 6.6.0 — فاتورة الشراء المباشر (تجاوز دورة P2P): المدير والمحاسب وأمين
  // المخزن (التاجر الصغير يشتري بنفسه)، والكاشير محجوب كلياً (حارس
  // المصفوفة يثبت سطح الكاشير حرفاً بحرف).
  createDirectPurchase,
}

/// جلسة مستخدم مرتبطة بدور وفرع (بُعد الفرع يُختم على كل كتابة).
class UserSession {
  final String userId;
  final Role role;
  final int branchId;

  const UserSession({
    required this.userId,
    required this.role,
    required this.branchId,
  });
}

class PermissionDeniedException implements Exception {
  final String userId;
  final Role role;
  final Permission permission;

  PermissionDeniedException(this.userId, this.role, this.permission);

  @override
  String toString() =>
      'PermissionDeniedException: المستخدم «$userId» بدور ${role.ar} لا يملك '
      'صلاحية ${permission.name} — الرفض في طبقة الخدمة';
}

class Rbac {
  static const Map<Permission, Set<Role>> matrix = {
    // البيع: الكاشير على نقطة البيع، والمحاسب/المدير لفواتير البيع الآجل
    // (وارديات POS تبقى محجوبة عن المحاسب — انظر أسفل).
    Permission.sell: {Role.cashier, Role.accountant, Role.manager},
    Permission.openOwnPosShift: {Role.cashier},
    Permission.closeOwnPosShift: {Role.cashier},
    Permission.closePosShift: {Role.manager},
    Permission.manageSuppliers: {Role.accountant, Role.manager},
    // T8: إدارة العملاء — محاسب/مدير (نمط manageSuppliers).
    Permission.manageCustomers: {Role.accountant, Role.manager},
    Permission.createPurchase: {Role.warehouseKeeper},
    // 6.6.0: فاتورة الشراء المباشر — المدير والمحاسب وأمين المخزن.
    Permission.createDirectPurchase: {
      Role.manager,
      Role.accountant,
      Role.warehouseKeeper,
    },
    Permission.approvePurchaseOrder: {Role.manager},
    Permission.createSupplierInvoice: {Role.accountant, Role.manager},
    Permission.settlePayment: {Role.accountant, Role.manager},
    Permission.createPayment: {Role.accountant, Role.manager},
    // T8: مرتجع البيع — ربط الصلاحية المعرّفة أصلاً بلا كود خدمة.
    Permission.refundSale: {Role.cashier, Role.accountant, Role.manager},
    // T8: إلغاء فاتورة (حذف منطقي) — المدير حصراً (قرار وثيقة T8).
    Permission.voidInvoice: {Role.manager},
    // واجهة 2026: إدارة الصناديق النقدية — المدير حصراً.
    Permission.manageCashRegisters: {Role.manager},
    // واجهة 2026: تحويل المخزون والباركود — أمين المخزن والمدير.
    Permission.transferStock: {Role.warehouseKeeper, Role.manager},
    // واجهة 2026 (بطاقة CI): إدارة المستخدمين — المدير حصراً؛ سطح الكاشير
    // يبقى مقفولاً على صلاحياته الأربع كما هو (حارس المصفوفة).
    Permission.manageUsers: {Role.manager},
    // واجهة 2026 (بطاقة CI): إضافة المنتجات والأسعار — أمين المخزن والمدير.
    Permission.manageProducts: {Role.warehouseKeeper, Role.manager},
    // بطاقة T15: الموارد البشرية — المدير والمحاسب ودور الموارد البشرية
    // المخصص (نمط manageSuppliers).
    Permission.manageHr: {Role.manager, Role.accountant, Role.hr},
    // بطاقة T16: الأصول الثابتة والمصروفات — المدير والمحاسب (نمط manageHr).
    Permission.manageAssets: {Role.manager, Role.accountant},
    // بطاقة T20: إدارة المنصة كخدمة — المدير حصراً (نمط manageUsers).
    Permission.manageSaas: {Role.manager},
    // بطاقة T21: الإقفال المالي — المدير حصراً (نمط closePosShift).
    Permission.closePeriods: {Role.manager},
  };

  static final List<void Function(PermissionDeniedException)> _denyHooks =
      <void Function(PermissionDeniedException)>[];

  /// خطاف تسجيل الرفض المركزي (يستعمله سجل التدقيق).
  static void addDenyHook(void Function(PermissionDeniedException) hook) {
    _denyHooks.add(hook);
  }

  static void clearDenyHooks() => _denyHooks.clear();

  static bool has(UserSession session, Permission permission) =>
      matrix[permission]!.contains(session.role);

  /// المدقق المركزي — يرفض ويسجل الرفض عبر الخطافات ثم يرمي.
  static void check(UserSession session, Permission permission) {
    if (!has(session, permission)) {
      final ex = PermissionDeniedException(
        session.userId,
        session.role,
        permission,
      );
      for (final hook in _denyHooks) {
        hook(ex);
      }
      throw ex;
    }
  }

  /// صلاحيات دور محدد — يستعمله حارس سلامة المصفوفة.
  static Set<Permission> permissionsOf(Role role) =>
      matrix.entries.where((e) => e.value.contains(role)).map((e) => e.key).toSet();
}
