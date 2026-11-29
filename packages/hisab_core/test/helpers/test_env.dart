import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

/// بذر بيئة اختبار كاملة: أصناف، فترات مالية، حد اعتماد، وخدمات جاهزة.

InMemoryDb seededDb() {
  final db = InMemoryDb();
  db.seedProduct(const Product(
    id: 1,
    name: 'قهوة',
    priceMinor: 1500, // 15.00
    costMinor: 900, // 9.00
    stockQty: 100,
  ));
  db.seedProduct(const Product(
    id: 2,
    name: 'شاي',
    priceMinor: 800, // 8.00
    costMinor: 400, // 4.00
    stockQty: 50,
  ));
  db.seedProduct(const Product(
    id: 3,
    name: 'سكر',
    priceMinor: 500,
    costMinor: 300,
    stockQty: 200,
  ));
  // فترة Q2-2026 مفتوحة.
  db.seedPeriod(FiscalPeriod(
    id: 1,
    name: 'Q2-2026',
    startDate: DateTime.utc(2026, 4, 1),
    endDate: DateTime.utc(2026, 7, 1),
    status: PeriodStatus.open,
  ));
  // حد اعتماد المشتريات: 1000.00 SAR.
  db.seedThreshold('SAR', 100000);
  return db;
}

// الجلسات — واحد لكل دور.
const UserSession managerSession = UserSession(
  userId: 1,
  role: Role.manager,
  deviceId: 'dev-mgr',
  shiftId: 1,
  branchId: 1,
);

const UserSession accountantSession = UserSession(
  userId: 4,
  role: Role.accountant,
  deviceId: 'dev-acc',
  shiftId: 1,
  branchId: 1,
);

const UserSession cashierSession = UserSession(
  userId: 8,
  role: Role.cashier,
  deviceId: 'dev-cash',
  shiftId: 3,
  branchId: 1,
);

const UserSession storekeeperSession = UserSession(
  userId: 12,
  role: Role.storekeeper,
  deviceId: 'dev-store',
  shiftId: 1,
  branchId: 1,
);

// الخدمات الجاهزة.
const SalesService sales = SalesService();
const PaymentsService payments = PaymentsService();
const PurchasesService purchases = PurchasesService();
const InventoryService inventory = InventoryService();
const FinanceService finance = FinanceService();
const SettingsService settings = SettingsService();

/// تاريخ داخل الفترة المفتوحة Q2-2026.
final DateTime openDate = DateTime.utc(2026, 5, 15);

/// تاريخ داخل فترة مقفلة (تُنشأ في الاختبارات عند الحاجة).
final DateTime january2026 = DateTime.utc(2026, 1, 15);
