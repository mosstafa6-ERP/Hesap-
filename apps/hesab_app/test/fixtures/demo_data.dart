/// بيانات تجريبية موحدة — الطبقة 3 من نظام الاختبارات المتكامل.
///
/// أرضية مشتركة تُستهلك من كل اختبارات الطبقات الثلاث حصراً: جلسة لكل
/// دور RBAC، وأصناف مميزة بأسعار وتكاليف وباركودات فريدة، وعميل وموظف
/// بلا سلف ولا إجازات. كل شيء يعمل فوق InMemoryDb المعزولة — لا قاعدة
/// بيانات حقيقية ولا تخزين دائم على الجهاز إطلاقاً (القاعدة 2).
///
/// الأرصدة الافتتاحية هي بذرة الإقلاع الموثقة نفسها: R-SYP =
/// 500000000 وحدة مصغرة (500,000.00 ل.س) وR-USD = 15000 وحدة مصغرة
/// (15.00 دولار) وسعر صرف 14500000000 ميكرو (14,500.00 ل.س/دولار) —
/// بذرة AppState.initialize لا تُكرر ولا تُستبدل (دلالة المتجر القديم).
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'package:hesab_app/app_state.dart';

/// معرّف المورد التجريبي الموحد — أوامر الشراء والفواتير عليه حصراً.
const String kDemoSupplierId = 'SUP-DEMO-1';

/// جلسة مدير تجريبية على الفرع 1.
UserSession demoManagerSession() => const UserSession(
      userId: 'تجريبي-مدير',
      role: Role.manager,
      branchId: 1,
    );

/// جلسة كاشير تجريبية على الفرع 1.
UserSession demoCashierSession() => const UserSession(
      userId: 'تجريبي-كاشير',
      role: Role.cashier,
      branchId: 1,
    );

/// جلسة محاسب تجريبية على الفرع 1.
UserSession demoAccountantSession() => const UserSession(
      userId: 'تجريبي-محاسب',
      role: Role.accountant,
      branchId: 1,
    );

/// جلسة أمين مخزن تجريبية على الفرع 1.
UserSession demoStorekeeperSession() => const UserSession(
      userId: 'تجريبي-أمين-مخزن',
      role: Role.warehouseKeeper,
      branchId: 1,
    );

/// جلسة موارد بشرية تجريبية على الفرع 1.
UserSession demoHrSession() => const UserSession(
      userId: 'تجريبي-موارد-بشرية',
      role: Role.hr,
      branchId: 1,
    );

/// خريطة جاهزة من كل دور إلى جلسته التجريبية — للاختبارات الجدولية.
final Map<Role, UserSession> kSessionsByRole = <Role, UserSession>{
  Role.manager: demoManagerSession(),
  Role.accountant: demoAccountantSession(),
  Role.cashier: demoCashierSession(),
  Role.warehouseKeeper: demoStorekeeperSession(),
  Role.hr: demoHrSession(),
};

/// جلسة الدور المطلوب من الخريطة الجاهزة.
UserSession sessionOf(Role role) => kSessionsByRole[role]!;

/// تاريخ تجريبي ثابت UTC — لا اعتماد على الوقت الحقيقي في أي سيناريو.
DateTime demoUtc(int year, int month, int day) => DateTime.utc(year, month, day);

/// يوم تجريبي ثابت داخل الفترة المفتوحة الافتراضية (يناير 2026).
DateTime get demoAt => demoUtc(2026, 1, 15);

/// أصناف تجريبية مميزة — IT-D1..IT-Dn بأسعار وتكاليف وباركودات فريدة
/// ومخزون افتتاحي موحد. تعيد قائمة المعرفات المُنشأة بالترتيب.
List<String> demoItems(
  AppState state, {
  int count = 3,
  UserSession? session,
  DateTime? at,
}) {
  final actor = session ?? demoManagerSession();
  final when = at ?? demoAt;
  final ids = <String>[];
  for (var i = 1; i <= count; i++) {
    final id = 'IT-D$i';
    state.inventory.defineItem(
      session: actor,
      itemId: id,
      name: 'صنف تجريبي $i',
      currency: 'SYP',
      branchId: 1,
      warehouseId: 1,
      at: when,
      unit: 'قطعة',
      minQty: 5,
      retailPriceMinor: 1000 * i,
      wholesalePriceMinor: 800 * i,
      halfWholesalePriceMinor: 900 * i,
      openingQty: 50,
      openingUnitCostMinor: 500 * i,
      docRef: 'demo-item-$i',
    );
    state.transfers.registerBarcode(
      session: actor,
      barcode: 'BC-D$i',
      itemId: id,
      at: when,
    );
    ids.add(id);
  }
  return ids;
}

/// عميل تجريبي بحد ائتماني واسع — يعيد الكيان المُنشأ.
Customer demoCustomer(
  AppState state, {
  UserSession? session,
  String? name,
  DateTime? at,
}) {
  final actor = session ?? demoManagerSession();
  return state.customersService.createCustomer(
    session: actor,
    actor: actor.userId,
    name: name ?? 'عميل تجريبي موحد',
    currency: 'SYP',
    creditLimitMinor: 100000000,
    phone: '0990000000',
  );
}

/// موظف تجريبي بلا سلف ولا إجازات — EMP بترقيم تلقائي متسلسل.
EmployeeState demoEmployee(
  AppState state, {
  UserSession? session,
  String? name,
  DateTime? at,
}) {
  final actor = session ?? demoManagerSession();
  return state.hrService.createEmployee(
    session: actor,
    name: name ?? 'موظف تجريبي موحد',
    position: 'أمين صندوق',
    baseSalaryMinor: 2000000,
    currency: 'SYP',
    department: 'المالية',
    at: at ?? demoAt,
  );
}

/// تشغيل كل المقبلات معاً — أرضية المتجر التجريبي الكاملة:
/// صناديق البذرة وسعر الصرف (من الإقلاع) + أصناف مميزة + عميل وموظف.
/// تُستدعى مرة واحدة في التهيئة من TestHarness حصراً.
void demoFullStore(AppState state, {DateTime? at}) {
  final when = at ?? demoAt;
  demoItems(state, count: 3, at: when);
  demoCustomer(state, at: when);
  demoEmployee(state, at: when);
}
