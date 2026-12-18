/// عدة اختبارات مشتركة — قاعدة ذرّية + جلسات الأدوار الأربعة + بذور جاهزة.
///
/// ملف مساعد لا ينتهي بـ _test.dart فلا يُشغَّل مباشرة؛ يستورده كل ملف اختبار.
library;

import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

/// عدة الاختبارات المشتركة.
class Harness {
  final InMemoryDb db;
  final CashRegisterService cash;
  final InventoryService inventory;
  final SalesService sales;
  final WarehouseTransferService transfers;
  final ProductCatalogService products;
  final ProductAdvancedService advanced;
  final CustomerService customers;
  final CustomerSupplierService customerSupplier;
  final PurchasesService purchases;
  final HrService hr;
  final FixedAssetsService assets;
  final ExpenseService expenses;
  final AuthService auth;
  final AiAgentService agent;
  final AiAgentAdvancedService agent2;
  final AdvancedReportsService reports2;
  final BackupService backup;
  final ZatcaStatusService zatca;
  final SaasService saas;
  final PeriodLockingService periods;
  final FinancialCloseService close;
  final LoyaltyService loyalty;

  final UserSession manager;
  final UserSession accountant;
  final UserSession cashier;
  final UserSession warehouseKeeper;

  Harness._(
    this.db,
    this.cash,
    this.inventory,
    this.sales,
    this.transfers,
    this.products,
    this.advanced,
    this.customers,
    this.customerSupplier,
    this.purchases,
    this.hr,
    this.assets,
    this.expenses,
    this.auth,
    this.agent,
    this.agent2,
    this.reports2,
    this.backup,
    this.zatca,
    this.saas,
    this.periods,
    this.close,
    this.loyalty,
  )  : manager = const UserSession(userId: 'm-1', role: Role.manager, branchId: 1),
       accountant =
           const UserSession(userId: 'a-1', role: Role.accountant, branchId: 1),
       cashier = const UserSession(userId: 'c-1', role: Role.cashier, branchId: 1),
       warehouseKeeper = const UserSession(
           userId: 'w-1', role: Role.warehouseKeeper, branchId: 1);

  factory Harness() {
    final db = InMemoryDb();
    final cash = CashRegisterService(db);
    final inventory = InventoryService(db);
    final sales = SalesService(db, inventory, cash);
    final transfers = WarehouseTransferService(db, inventory);
    final products = ProductCatalogService(db, inventory);
    final advanced = ProductAdvancedService(db, products);
    final customers = CustomerService(db);
    final customerSupplier = CustomerSupplierService(db);
    final purchases = PurchasesService(db, inventory, cash);
    final hr = HrService(db, cash);
    final assets = FixedAssetsService(db, cash);
    final expenses = ExpenseService(db, cash);
    final auth = AuthService(audit: db.audit, salt: 'test-salt');
    final agent = AiAgentService(db, cash);
    final agent2 = AiAgentAdvancedService(db, cash);
    final reports2 = AdvancedReportsService(db);
    final backup = BackupService(db);
    final zatca = ZatcaStatusService(db);
    final saas = SaasService(db, cash);
    final periods = PeriodLockingService();
    final close = FinancialCloseService(db, periods);
    final loyalty = LoyaltyService(db);
    return Harness._(db, cash, inventory, sales, transfers, products, advanced,
        customers, customerSupplier, purchases, hr, assets, expenses, auth,
        agent, agent2, reports2, backup, zatca, saas, periods, close, loyalty);
  }

  /// توقيت ثابت للاختبارات — بلا ارتجال زمني.
  static final DateTime t = DateTime.utc(2026, 12, 14, 9, 0);

  /// بذور قياسية: صندوق ل.س (5,000,000 ل.س) وصندوق دولار (رصيد قابل
  /// للضبط) وسعر صرف 1$ = 14500 ل.س ومخزون IT-1 وباركود BC-100.
  void seedRegisters({int usdOpeningMinor = 200000}) {
    db.run('seed', (db) {
      cash.createRegister(
        session: manager,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 500000000,
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      cash.createRegister(
        session: manager,
        id: 'R-USD',
        name: 'صندوق الدولار',
        currencyCode: 'USD',
        openingBalanceMinor: usdOpeningMinor,
        branchId: 1,
        warehouseId: 1,
        at: Harness.t,
      );
      cash.setExchangeRate(
        session: manager,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 14500000000,
        at: Harness.t,
      );
      inventory.receive(
        itemId: 'IT-1',
        qty: 100,
        unitCostMinor: 900,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: warehouseKeeper.userId,
        at: Harness.t,
        docRef: 'seed-it1',
      );
      transfers.registerBarcode(
        session: warehouseKeeper,
        barcode: 'BC-100',
        itemId: 'IT-1',
        at: Harness.t,
      );
    });
  }
}
