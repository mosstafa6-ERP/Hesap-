/// الطبقة 2 — إنفاذ الصلاحيات في طبقة الخدمة (RBAC Enforcement).
///
/// لكل صلاحية في Rbac.matrix اختبار على الأقل بوجهيه: مستخدم بدور
/// مصرّح → العملية تمر، ومستخدم بدور غير مصرّح → PermissionDeniedException
/// بحقولها الثلاثة الصحيحة (userId/role/permission). وخطاف الرفض المركزي
/// Rbac.addDenyHook يُستدعى عند كل رفض ويُسجّل في سجل تدقيق محلي. الحالات
/// الخمس غير المرتبطة بمسار خدمة بعد (الورديات وcreatePayment وvoidInvoice)
/// تُثبَت على مستوى المصفوفة حصراً — وهو نقطة الإنفاذ الوحيدة المعمول بها
/// اليوم، موثقة حرفاً بحرف في حارس سلامة المصفوفة.
///
/// ملاحظة موثقة: تقارير الأرباح دوال نقية مشتقة من القيود بلا بوابة
/// خدمة RBAC — الحجب الفعلي للأرباح عن الكاشير يعيش في canSee (الواجهة)
/// ومصفوفة الصلاحيات، ويُثبَّت هنا كما هو بلا اختراع سلوك جديد.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'package:hesab_app/app_state.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/test_harness.dart';

/// حالة رفض مُعدّة: صلاحية واجبة الرفض لدور محدد.
class _DeniedCase {
  final String name;
  final Permission permission;
  final Role deniedRole;

  /// تحضير السيناريو (كتابات مسموحة سابقة) — قبل قياس «لا أثر».
  final void Function(TestHarness h)? prepare;

  /// المكالمة المرفوضة حصراً — لا شيء غيرها.
  final Object? Function(TestHarness h, UserSession session) deniedCall;

  const _DeniedCase({
    required this.name,
    required this.permission,
    required this.deniedRole,
    required this.deniedCall,
    this.prepare,
  });
}

/// حالة قبول مُعدة: دور مصرّح والمكالمة المسموحة.
class _AllowedCase {
  final String name;

  /// الدور المصرّح به فعلياً في المصفوفة — المكالمة تجري به حصراً.
  final Role authorizedRole;
  final Object? Function(TestHarness h, UserSession session) allowedCall;

  const _AllowedCase({
    required this.name,
    required this.allowedCall,
    this.authorizedRole = Role.manager,
  });
}

void main() {
  final h = TestHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  /// تجهيزات مشتركة لكل أزواج القبول/الرفض.
  PurchaseOrderState preparePurchaseFlow(UserSession creator) {
    final po = h.state.purchases.createPurchaseOrder(
      session: creator,
      supplierId: kDemoSupplierId,
      items: const [(itemId: 'IT-D1', qty: 2, unitCostMinor: 800)],
      currencyCode: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: demoAt,
    );
    h.state.purchases.approvePurchaseOrder(
        session: demoManagerSession(), poId: po.id, at: demoAt);
    h.state.purchases.receiveGoods(
        session: demoStorekeeperSession(), poId: po.id, at: demoAt);
    return po;
  }

  final allowedCases = <_AllowedCase>[
    _AllowedCase(
      name: 'البيع للكاشير — sellCash',
      authorizedRole: Role.cashier,
      allowedCall: (h, s) => h.state.sales.sellCash(
        session: s,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 100)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      ),
    ),
    _AllowedCase(
      name: 'إنشاء أمر الشراء لأمين المخزن — createPurchase',
      authorizedRole: Role.warehouseKeeper,
      allowedCall: (h, s) => h.state.purchases.createPurchaseOrder(
        session: s,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      ),
    ),
    _AllowedCase(
      name: 'اعتماد أمر الشراء للمدير — approvePurchaseOrder',
      allowedCall: (h, s) {
        final po = h.state.purchases.createPurchaseOrder(
          session: demoStorekeeperSession(),
          supplierId: kDemoSupplierId,
          items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
          currencyCode: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt,
        );
        return h.state.purchases.approvePurchaseOrder(
            session: s, poId: po.id, at: demoAt);
      },
    ),
    _AllowedCase(
      name: 'فاتورة المورد للمحاسب — createSupplierInvoice',
      authorizedRole: Role.accountant,
      allowedCall: (h, s) {
        final po = preparePurchaseFlow(demoStorekeeperSession());
        return h.state.purchases.createSupplierInvoice(
            session: s, poId: po.id, at: demoAt);
      },
    ),
    _AllowedCase(
      name: 'سداد فاتورة المورد للمحاسب — settlePayment',
      authorizedRole: Role.accountant,
      allowedCall: (h, s) {
        final po = preparePurchaseFlow(demoStorekeeperSession());
        final si = h.state.purchases.createSupplierInvoice(
            session: demoAccountantSession(), poId: po.id, at: demoAt);
        return h.state.purchases.paySupplierInvoice(
            session: s, invoiceId: si.id, registerId: 'R-SYP', at: demoAt);
      },
    ),
    _AllowedCase(
      name: 'اعتماد سعر الصرف للمدير — manageCashRegisters',
      allowedCall: (h, s) => h.state.cash.setExchangeRate(
          session: s,
          fromCurrency: 'EUR',
          toCurrency: 'SYP',
          rateMicro: 16000000000,
          at: demoAt),
    ),
    _AllowedCase(
      name: 'تحويل المخزون لأمين المخزن — transferStock',
      authorizedRole: Role.warehouseKeeper,
      allowedCall: (h, s) => h.state.transfers.transferStock(
          session: s,
          itemId: 'IT-D1',
          qty: 1,
          branchId: 1,
          fromWarehouseId: 1,
          toWarehouseId: 2,
          at: demoAt),
    ),
    _AllowedCase(
      name: 'تعريف صنف لأمين المخزن — manageProducts',
      authorizedRole: Role.warehouseKeeper,
      allowedCall: (h, s) => h.state.inventory.defineItem(
          session: s,
          itemId: 'IT-RBAC',
          name: 'صنف بوابة RBAC',
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt),
    ),
    _AllowedCase(
      name: 'إنشاء عميل للمحاسب — manageCustomers',
      authorizedRole: Role.accountant,
      allowedCall: (h, s) => h.state.customersService.createCustomer(
          session: s,
          actor: s.userId,
          name: 'عميل بوابة RBAC',
          currency: 'SYP'),
    ),
    _AllowedCase(
      name: 'تقييم الموردين للمحاسب — manageSuppliers',
      authorizedRole: Role.accountant,
      allowedCall: (h, s) => h.state.customerSupplierService
          .supplierEvaluations(session: s),
    ),
    _AllowedCase(
      name: 'تسجيل موظف لدور الموارد البشرية — manageHr',
      authorizedRole: Role.hr,
      allowedCall: (h, s) => h.state.hrService.createEmployee(
          session: s,
          name: 'موظف بوابة RBAC',
          position: 'أمين صندوق',
          baseSalaryMinor: 1000000,
          currency: 'SYP',
          at: demoAt),
    ),
    _AllowedCase(
      name: 'إنشاء أصل للمحاسب — manageAssets',
      authorizedRole: Role.accountant,
      allowedCall: (h, s) => h.state.assetsService.createAsset(
          session: s,
          name: 'أصل بوابة RBAC',
          category: 'general',
          costMinor: 1000000,
          usefulLifeMonths: 10,
          registerId: 'R-SYP',
          at: demoAt),
    ),
    _AllowedCase(
      name: 'إنشاء خطة SaaS للمدير — manageSaas',
      allowedCall: (h, s) => h.state.saas.createPlan(
          session: s,
          id: 'P-RBAC',
          name: 'خطة بوابة RBAC',
          monthlyFeeMinor: 100000,
          currency: 'SYP',
          maxUsers: 3,
          maxInvoicesPerMonth: 50,
          at: demoAt),
    ),
    _AllowedCase(
      name: 'إقفال فترة للمدير — closePeriods',
      allowedCall: (h, s) {
        h.state.sales.sellCash(
          session: demoCashierSession(),
          items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 100)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoUtc(2027, 1, 5),
        );
        return h.state.close.closePeriod(
            session: s, periodKey: '2027-01', at: demoUtc(2027, 2, 1));
      },
    ),
    _AllowedCase(
      name: 'شراء مباشر لأمين المخزن — createDirectPurchase',
      authorizedRole: Role.warehouseKeeper,
      allowedCall: (h, s) => h.state.directPurchase.createDirectPurchase(
        session: s,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
        currencyCode: 'SYP',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      ),
    ),
    _AllowedCase(
      name: 'تسجيل مستخدم للمدير — manageUsers',
      allowedCall: (h, s) {
        final auth = AuthService(audit: h.state.db.audit);
        return auth.registerUser(
            actor: s,
            userId: 'موظف-جديد',
            displayName: 'موظف بوابة RBAC',
            role: Role.cashier,
            password: 'كلمة-مرور-تجريبية');
      },
    ),
    _AllowedCase(
      name: 'مرتجع بيع للكاشير — refundSale',
      authorizedRole: Role.cashier,
      allowedCall: (h, s) {
        final invoice = h.state.sales.sellCash(
          session: demoManagerSession(),
          items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 100)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt,
        );
        return h.state.returnsService.createSaleReturn(
          session: s,
          actor: s.userId,
          invoiceId: invoice.id,
          lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
          reason: 'مرتجع بوابة RBAC للكاشير',
          at: demoAt,
          branchId: 1,
          warehouseId: 1,
        );
      },
    ),
  ];

  final deniedCases = <_DeniedCase>[
    _DeniedCase(
      name: 'البيع محجوب عن أمين المخزن',
      permission: Permission.sell,
      deniedRole: Role.warehouseKeeper,
      deniedCall: (h, s) => h.state.sales.sellCash(
        session: s,
        items: const [(itemId: 'IT-D1', qty: 1, unitPriceMinor: 100)],
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      ),
    ),
    _DeniedCase(
      name: 'إنشاء أمر الشراء محجوب عن المحاسب',
      permission: Permission.createPurchase,
      deniedRole: Role.accountant,
      deniedCall: (h, s) => h.state.purchases.createPurchaseOrder(
        session: s,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
        currencyCode: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      ),
    ),
    _DeniedCase(
      name: 'اعتماد أمر الشراء محجوب عن أمين المخزن',
      permission: Permission.approvePurchaseOrder,
      deniedRole: Role.warehouseKeeper,
      prepare: (h) {
        h.state.purchases.createPurchaseOrder(
          session: demoStorekeeperSession(),
          supplierId: kDemoSupplierId,
          items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
          currencyCode: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt,
        );
      },
      deniedCall: (h, s) {
        final po = h.state.purchaseOrders.last;
        return h.state.purchases.approvePurchaseOrder(
            session: s, poId: po.id, at: demoAt);
      },
    ),
    _DeniedCase(
      name: 'فاتورة المورد محجوبة عن الكاشير',
      permission: Permission.createSupplierInvoice,
      deniedRole: Role.cashier,
      prepare: (h) => preparePurchaseFlow(demoStorekeeperSession()),
      deniedCall: (h, s) {
        final po = h.state.purchaseOrders.last;
        return h.state.purchases.createSupplierInvoice(
            session: s, poId: po.id, at: demoAt);
      },
    ),
    _DeniedCase(
      name: 'تسجيل الدفعات محجوب عن أمين المخزن',
      permission: Permission.settlePayment,
      deniedRole: Role.warehouseKeeper,
      prepare: (h) {
        final po = preparePurchaseFlow(demoStorekeeperSession());
        h.state.purchases.createSupplierInvoice(
            session: demoAccountantSession(), poId: po.id, at: demoAt);
      },
      deniedCall: (h, s) {
        final si = h.state.supplierInvoices.last;
        return h.state.purchases.paySupplierInvoice(
            session: s, invoiceId: si.id, registerId: 'R-SYP', at: demoAt);
      },
    ),
    _DeniedCase(
      name: 'تعديل سعر الصرف محجوب عن الكاشير',
      permission: Permission.manageCashRegisters,
      deniedRole: Role.cashier,
      deniedCall: (h, s) => h.state.cash.setExchangeRate(
          session: s,
          fromCurrency: 'EUR',
          toCurrency: 'SYP',
          rateMicro: 16000000000,
          at: demoAt),
    ),
    _DeniedCase(
      name: 'تحويل المخزون محجوب عن المحاسب',
      permission: Permission.transferStock,
      deniedRole: Role.accountant,
      deniedCall: (h, s) => h.state.transfers.transferStock(
          session: s,
          itemId: 'IT-D1',
          qty: 1,
          branchId: 1,
          fromWarehouseId: 1,
          toWarehouseId: 2,
          at: demoAt),
    ),
    _DeniedCase(
      name: 'تعريف الأصناف محجوب عن الكاشير',
      permission: Permission.manageProducts,
      deniedRole: Role.cashier,
      deniedCall: (h, s) => h.state.inventory.defineItem(
          session: s,
          itemId: 'IT-RBAC-X',
          name: 'صنف مرفوض للكاشير',
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt),
    ),
    _DeniedCase(
      name: 'إدارة العملاء محجوبة عن الكاشير',
      permission: Permission.manageCustomers,
      deniedRole: Role.cashier,
      deniedCall: (h, s) => h.state.customersService.createCustomer(
          session: s, actor: s.userId, name: 'عميل مرفوض', currency: 'SYP'),
    ),
    _DeniedCase(
      name: 'إدارة الموردين محجوبة عن الكاشير',
      permission: Permission.manageSuppliers,
      deniedRole: Role.cashier,
      deniedCall: (h, s) =>
          h.state.customerSupplierService.supplierEvaluations(session: s),
    ),
    _DeniedCase(
      name: 'الموارد البشرية محجوبة عن الكاشير',
      permission: Permission.manageHr,
      deniedRole: Role.cashier,
      deniedCall: (h, s) => h.state.hrService.createEmployee(
          session: s,
          name: 'موظف مرفوض للكاشير',
          position: 'أي مسمى',
          baseSalaryMinor: 1000000,
          currency: 'SYP',
          at: demoAt),
    ),
    _DeniedCase(
      name: 'الأصول الثابتة محجوبة عن الكاشير',
      permission: Permission.manageAssets,
      deniedRole: Role.cashier,
      deniedCall: (h, s) => h.state.assetsService.createAsset(
          session: s,
          name: 'أصل مرفوض للكاشير',
          category: 'general',
          costMinor: 1000000,
          usefulLifeMonths: 10,
          registerId: 'R-SYP',
          at: demoAt),
    ),
    _DeniedCase(
      name: 'المنصة كخدمة محجوبة عن المحاسب',
      permission: Permission.manageSaas,
      deniedRole: Role.accountant,
      deniedCall: (h, s) => h.state.saas.createPlan(
          session: s,
          id: 'P-RBAC-X',
          name: 'خطة مرفوضة',
          monthlyFeeMinor: 100000,
          currency: 'SYP',
          maxUsers: 3,
          maxInvoicesPerMonth: 50,
          at: demoAt),
    ),
    _DeniedCase(
      name: 'إقفال الفترات محجوب عن المحاسب',
      permission: Permission.closePeriods,
      deniedRole: Role.accountant,
      deniedCall: (h, s) => h.state.close.closePeriod(
          session: s, periodKey: '2028-01', at: demoAt),
    ),
    _DeniedCase(
      name: 'الشراء المباشر محجوب عن الكاشير كلياً',
      permission: Permission.createDirectPurchase,
      deniedRole: Role.cashier,
      deniedCall: (h, s) => h.state.directPurchase.createDirectPurchase(
        session: s,
        supplierId: kDemoSupplierId,
        items: const [(itemId: 'IT-D1', qty: 1, unitCostMinor: 100)],
        currencyCode: 'SYP',
        paymentMode: DirectPurchasePaymentMode.credit,
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      ),
    ),
    _DeniedCase(
      name: 'تسجيل المستخدمين محجوب عن الكاشير',
      permission: Permission.manageUsers,
      deniedRole: Role.cashier,
      deniedCall: (h, s) {
        final auth = AuthService(audit: h.state.db.audit);
        return auth.registerUser(
            actor: s,
            userId: 'مرفوض',
            displayName: 'مرفوض للكاشير',
            role: Role.cashier,
            password: 'كلمة-مرور-تجريبية');
      },
    ),
    _DeniedCase(
      name: 'مرتجع البيع محجوب عن أمين المخزن',
      permission: Permission.refundSale,
      deniedRole: Role.warehouseKeeper,
      prepare: (h) {
        h.state.sales.sellCash(
          session: demoManagerSession(),
          items: const [(itemId: 'IT-D1', qty: 2, unitPriceMinor: 100)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: demoAt,
        );
      },
      deniedCall: (h, s) {
        final invoice = h.state.db.salesInvoices.values.last;
        return h.state.returnsService.createSaleReturn(
          session: s,
          actor: s.userId,
          invoiceId: invoice.id,
          lines: const [SaleReturnLineInput(lineIndex: 0, qty: 1)],
          reason: 'مرتجع مرفوض لأمين المخزن',
          at: demoAt,
          branchId: 1,
          warehouseId: 1,
        );
      },
    ),
  ];

  group('كل صلاحية بدور مصرّح — العملية تمر بلا رفض وبسلسلة تدقيق سليمة', () {
    for (final c in allowedCases) {
      test(c.name, () {
        expect(
          () => c.allowedCall(h, sessionOf(c.authorizedRole)),
          returnsNormally,
          reason: 'الدور المصرّح يمرّ من بوابة الخدمة بلا رفض',
        );
        h.expectAuditVerified();
      });
    }
  });

  group('كل صلاحية بدور غير مصرّح — رفض بحقول صحيحة وبلا أي كتابة', () {
    for (final c in deniedCases) {
      test(c.name, () {
        // التحضير (كتابات مسموحة سابقة) قبل قياس «لا أثر» حصراً.
        c.prepare?.call(h);
        final session = sessionOf(c.deniedRole);
        final auditBefore = h.state.db.audit.length;
        expect(
          () => c.deniedCall(h, session),
          throwsA(isA<PermissionDeniedException>()
              .having((e) => e.permission, 'permission', c.permission)
              .having((e) => e.role, 'role', c.deniedRole)
              .having((e) => e.userId, 'userId', session.userId)
              .having((e) => e.toString(), 'message',
                  contains(session.userId))),
        );
        // الرفض في طبقة الخدمة: لا سطر تدقيق مكتوب من العملية المرفوضة.
        expect(h.state.db.audit.length, auditBefore,
            reason: 'الرفض قبل أي كتابة — لا أثر إطلاقاً');
      });
    }
  });

  group('الحالات الموثقة على مستوى المصفوفة — بلا مسار خدمة بعد', () {
    test('voidInvoice للمدير حصراً — الكاشير لا يستطيع إلغاء فاتورة', () {
      expect(Rbac.matrix[Permission.voidInvoice], {Role.manager});
      expect(
        () => Rbac.check(demoCashierSession(), Permission.voidInvoice),
        throwsA(isA<PermissionDeniedException>()
            .having((e) => e.permission, 'permission', Permission.voidInvoice)
            .having((e) => e.role, 'role', Role.cashier)),
      );
      expect(
        Rbac.has(demoManagerSession(), Permission.voidInvoice),
        isTrue,
      );
    });

    test('ورديات نقطة البيع مرتبطة بالمصفوفة حصراً كما هي', () {
      expect(Rbac.matrix[Permission.openOwnPosShift], {Role.cashier});
      expect(Rbac.matrix[Permission.closeOwnPosShift], {Role.cashier});
      expect(Rbac.matrix[Permission.closePosShift], {Role.manager});
      expect(
        () => Rbac.check(
            demoManagerSession(), Permission.openOwnPosShift),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(
        () => Rbac.check(
            demoAccountantSession(), Permission.closeOwnPosShift),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('createPayment للمحاسب والمدير حصراً كما في المصفوفة', () {
      expect(
          Rbac.matrix[Permission.createPayment],
          {Role.accountant, Role.manager});
      expect(
        () => Rbac.check(demoCashierSession(), Permission.createPayment),
        throwsA(isA<PermissionDeniedException>()),
      );
    });

    test('permissionsOf يستخرج صلاحيات الدور الكاملة من المصفوفة', () {
      final cashierPermissions = Rbac.permissionsOf(Role.cashier);
      expect(cashierPermissions, contains(Permission.sell));
      expect(cashierPermissions, isNot(contains(Permission.voidInvoice)));
      expect(cashierPermissions, isNot(contains(Permission.manageHr)));
    });
  });

  group('خطاف الرفض المركزي — يُستدعى عند كل رفض ويُسجّل في التدقيق', () {
    test('addDenyHook يلتقط الرفض ويسجله بسلسلة هاش سليمة', () {
      final localAudit = AuditLog();
      final captured = <PermissionDeniedException>[];
      Rbac.addDenyHook((e) {
        captured.add(e);
        localAudit.append(
          actor: e.userId,
          action: 'rbac-denied',
          docType: 'permission',
          docRef: e.permission.name,
          payload: {'role': e.role.name},
        );
      });
      try {
        // رفض فعلي من مسار خدمة حقيقي: الكاشير يحاول تسجيل موظف.
        expect(
          () => h.state.hrService.createEmployee(
              session: demoCashierSession(),
              name: 'موظف مرفوض عبر الخطاف',
              position: 'أي مسمى',
              baseSalaryMinor: 1000000,
              currency: 'SYP',
              at: demoAt),
          throwsA(isA<PermissionDeniedException>()),
        );
      } finally {
        // العزل: الخطافات ثابتة عالمياً — تُنظّف بعد كل اختبار حصراً.
        Rbac.clearDenyHooks();
      }
      expect(captured.length, 1);
      expect(captured.first.permission, Permission.manageHr);
      expect(localAudit.verify(), isTrue);
      expect(localAudit.rows.single.action, 'rbac-denied');
      // تنظيف نهائي دفاعي — لا خطاف متروك للاختبارات الأخرى.
      Rbac.clearDenyHooks();
    });
  });

  group('حجب الأرباح عن الكاشير — بوابة canSee كما هي موثقة', () {
    test('الكاشير لا يرى التقارير ولا يرى أرباح اللوحة', () {
      final state = h.state;
      state.switchRole(Role.cashier);
      expect(state.canSee(AppSection.reports), isFalse,
          reason: 'شاشة التقارير (الأرباح) محجوبة عن الكاشير في الواجهة');
      expect(state.canSee(AppSection.pos), isTrue);
      expect(state.canSee(AppSection.accounts), isFalse);
      expect(state.canSee(AppSection.governance), isFalse);
      // ملاحظة موثقة: IncomeStatement/BalanceSheet دوال نقية من القيود
      // بلا بوابة خدمة RBAC — نقطة الحجب الفعلية canSee والمصفوفة،
      // والسلوك يُثبَّت كما هو بلا اختراع.
    });

    test('رسالة الرفض تصل الواجهة عربية بلا أي نص تقني', () {
      final result = h.state.runOp('rbac-runop-for-test', () {
        h.state.customerSupplierService
            .supplierEvaluations(session: demoCashierSession());
        return 'لا يجب أن يصل هنا';
      });
      expect(result.ok, isFalse);
      expect(result.message, 'ليست لديك صلاحية لهذا الإجراء');
      expect(result.message.contains('PermissionDeniedException'), isFalse);
      expect(result.message.contains('manageSuppliers'), isFalse);
    });
  });
}
