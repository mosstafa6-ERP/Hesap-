/// قاعدة البيانات الوهمية — جداول النظام بلقطات ذرّية مع rollback.
///
/// النمط الموثق من T5–T7: كل عملية مالية تمر عبر [run] فيتراجع كل شيء عند
/// الفشل (جداول، عدادات، وسجل التدقيق عبر truncateTo — ROLLBACK-RESTORE)،
/// ولا يُترك أثر لعملية فشلت. الجداول تتوسع لكل بطاقة.
library;

import 'package:governance/governance.dart';

import 'app_transaction.dart';
import 'batches.dart';
import 'cash_register.dart';
import 'customer.dart';
import 'direct_purchase.dart';
import 'document_reversal.dart';
import 'fixed_assets.dart';
import 'financial_close.dart';
import 'hr.dart';
import 'inventory_movement.dart';
import 'loyalty.dart';
import 'product_advanced.dart';
import 'product_catalog.dart';
import 'purchases.dart';
import 'saas.dart';
import 'sale_return.dart';
import 'sales_cash.dart';
import 'warehouse_transfer.dart';

/// حالة صنف مخزني — غير قابلة للتعديل، تُستبدل بنسخة جديدة عند كل تحديث.
///
/// حقول البطاقة التجارية (الوحدة، الأسعار الثلاثة، الحد الأدنى) اختيارية
/// بقيم افتراضية محايدة فلا تنكسر أي منشئ قائم، وتُحفظ عبر [withStock] و
/// [withDeletion] و[withMeta] عند استبدال النسخة.
class ItemState {
  final String id;
  final String name;
  final int qty;
  final int costMinor;
  final String currency;
  final SoftDeleteState deletion;

  /// وحدة البيع المعروضة (قطعة/كيلوغرام/غرام...) — افتراضياً «قطعة».
  final String unit;

  /// حد إعادة الطلب: تنبيه النفاد عندما qty < minQty (0 = بلا تنبيه).
  final int minQty;

  /// سعر المفرد (التجزئة) بالوحدة المصغرة — 0 = غير معيّن.
  final int retailPriceMinor;

  /// سعر الجملة بالوحدة المصغرة — 0 = غير معيّن.
  final int wholesalePriceMinor;

  /// سعر نصف الجملة بالوحدة المصغرة — 0 = غير معيّن.
  final int halfWholesalePriceMinor;

  // ── محرك التسعير الثابت مقابل التكلفة المتغيرة (واجهة 2026 — 6.6.0) ──

  /// هل سعر البيع ثابت بالعملة الأساسية؟ (لا يتحرك مع سعر الصرف).
  final bool isFixedPrice;

  /// سعر البيع الثابت بالعملة الأساسية بالوحدة المصغرة — 0 = غير معيّن.
  /// للوزن: سعر الكيلوغرام (POS يشتقه لسعر الغرام بنمط سعر المفرد نفسه).
  final int fixedSellingPriceMinor;

  /// عملة البيع الافتراضية — '' تعني العملة الأساسية للمتجر.
  final String sellingCurrencyCode;

  /// عملة التكلفة المرجحة WAC — '' تعني العملة الأساسية للمتجر.
  final String wacCurrencyCode;

  /// آخر تكلفة شراء أجنبية بالوحدة المصغرة لعملة الفاتورة (استرشادية) — 0 = لا شيء.
  final int lastPurchaseForeignCostMinor;

  /// سعر الصرف (بالميكرو) المستخدم في آخر شراء أجنبي — 0 = لا شيء.
  final int lastPurchaseRateMicro;

  const ItemState({
    required this.id,
    required this.name,
    required this.qty,
    required this.costMinor,
    required this.currency,
    this.deletion = const SoftDeleteState(),
    this.unit = 'قطعة',
    this.minQty = 0,
    this.retailPriceMinor = 0,
    this.wholesalePriceMinor = 0,
    this.halfWholesalePriceMinor = 0,
    this.isFixedPrice = false,
    this.fixedSellingPriceMinor = 0,
    this.sellingCurrencyCode = '',
    this.wacCurrencyCode = '',
    this.lastPurchaseForeignCostMinor = 0,
    this.lastPurchaseRateMicro = 0,
  });

  bool get isDeleted => deletion.isDeleted;

  // ── مستخلصات التسعير الثابت والهامش (6.6.0) ──

  /// هل للصنف سعر بيع ثابت معتمد فعلاً؟ (المفتاح مفعّل والسعر أكبر من صفر).
  bool get hasFixedPrice => isFixedPrice && fixedSellingPriceMinor > 0;

  /// سعر البيع الفعلي المعروض بالعملة الأساسية: الثابت عند التفعيل وإلا سعر المفرد.
  int get effectiveSellingPriceMinor =>
      hasFixedPrice ? fixedSellingPriceMinor : retailPriceMinor;

  /// الهامش على الوحدة بالعملة الأساسية — قد يكون سالباً (لا يمنع البيع قراراً).
  int get unitMarginMinor => effectiveSellingPriceMinor - costMinor;

  /// هل الهامش سالب؟ (سعر البيع الفعلي أدنى من التكلفة المرجحة WAC).
  bool get isNegativeMargin =>
      effectiveSellingPriceMinor > 0 && unitMarginMinor < 0;

  ItemState withStock({required int qty, required int costMinor}) => ItemState(
        id: id,
        name: name,
        qty: qty,
        costMinor: costMinor,
        currency: currency,
        deletion: deletion,
        unit: unit,
        minQty: minQty,
        retailPriceMinor: retailPriceMinor,
        wholesalePriceMinor: wholesalePriceMinor,
        halfWholesalePriceMinor: halfWholesalePriceMinor,
        isFixedPrice: isFixedPrice,
        fixedSellingPriceMinor: fixedSellingPriceMinor,
        sellingCurrencyCode: sellingCurrencyCode,
        wacCurrencyCode: wacCurrencyCode,
        lastPurchaseForeignCostMinor: lastPurchaseForeignCostMinor,
        lastPurchaseRateMicro: lastPurchaseRateMicro,
      );

  /// ختم معلومات آخر شراء (أجنبي) — استرشادية للعرض لا للحساب.
  ItemState withLastPurchase({
    required int foreignCostMinor,
    required int rateMicro,
  }) =>
      ItemState(
        id: id,
        name: name,
        qty: qty,
        costMinor: costMinor,
        currency: currency,
        deletion: deletion,
        unit: unit,
        minQty: minQty,
        retailPriceMinor: retailPriceMinor,
        wholesalePriceMinor: wholesalePriceMinor,
        halfWholesalePriceMinor: halfWholesalePriceMinor,
        isFixedPrice: isFixedPrice,
        fixedSellingPriceMinor: fixedSellingPriceMinor,
        sellingCurrencyCode: sellingCurrencyCode,
        wacCurrencyCode: wacCurrencyCode,
        lastPurchaseForeignCostMinor: foreignCostMinor,
        lastPurchaseRateMicro: rateMicro,
      );

  ItemState withDeletion(SoftDeleteState deletion) => ItemState(
        id: id,
        name: name,
        qty: qty,
        costMinor: costMinor,
        currency: currency,
        deletion: deletion,
        unit: unit,
        minQty: minQty,
        retailPriceMinor: retailPriceMinor,
        wholesalePriceMinor: wholesalePriceMinor,
        halfWholesalePriceMinor: halfWholesalePriceMinor,
        isFixedPrice: isFixedPrice,
        fixedSellingPriceMinor: fixedSellingPriceMinor,
        sellingCurrencyCode: sellingCurrencyCode,
        wacCurrencyCode: wacCurrencyCode,
        lastPurchaseForeignCostMinor: lastPurchaseForeignCostMinor,
        lastPurchaseRateMicro: lastPurchaseRateMicro,
      );

  /// تحديث البيانات التجارية (الاسم/الوحدة/الأسعار/الحد الأدنى/التسعير الثابت)
  /// مع حفظ المخزون والتكلفة وحالة الحذف كما هي.
  ItemState withMeta({
    String? name,
    String? unit,
    int? minQty,
    int? retailPriceMinor,
    int? wholesalePriceMinor,
    int? halfWholesalePriceMinor,
    bool? isFixedPrice,
    int? fixedSellingPriceMinor,
    String? sellingCurrencyCode,
    String? wacCurrencyCode,
  }) =>
      ItemState(
        id: id,
        name: name ?? this.name,
        qty: qty,
        costMinor: costMinor,
        currency: currency,
        deletion: deletion,
        unit: unit ?? this.unit,
        minQty: minQty ?? this.minQty,
        retailPriceMinor: retailPriceMinor ?? this.retailPriceMinor,
        wholesalePriceMinor: wholesalePriceMinor ?? this.wholesalePriceMinor,
        halfWholesalePriceMinor:
            halfWholesalePriceMinor ?? this.halfWholesalePriceMinor,
        isFixedPrice: isFixedPrice ?? this.isFixedPrice,
        fixedSellingPriceMinor:
            fixedSellingPriceMinor ?? this.fixedSellingPriceMinor,
        sellingCurrencyCode: sellingCurrencyCode ?? this.sellingCurrencyCode,
        wacCurrencyCode: wacCurrencyCode ?? this.wacCurrencyCode,
      );
}

/// قاعدة البيانات الوهمية — المصدر الوحيد للحالة داخل النواة الوظيفية.
class InMemoryDb {
  /// سجل التدقيق الإلحاقي بسلسلة الهاش (القاعدة 8).
  final AuditLog audit = AuditLog();

  /// جدول الأصناف: itemId → حالة.
  final Map<String, ItemState> items = {};

  /// جدول حركات المخزون (إلحاقي).
  final List<InventoryMovement> movements = [];

  /// جدول فئات المنتجات (سعر بيع ثابت + تكلفة متغيرة) — واجهة 2026.
  final Map<String, ProductState> products = {};

  /// جدول قيود اليومية (إلحاقي) — المصدر الواحد للحقيقة المالية (د10).
  final List<JournalEntry> journalEntries = [];

  /// العدادات الذرّية (الترقيم القانوني، أرقام المستندات...).
  final Map<String, int> sequences = {};

  // ── جداول T8 (المبيعات والعملاء O2C) — مندمجة من فرع c08-sales-customers-loyalty ──
  /// جدول العملاء: customerId → كيان (حذف منطقي — يبقى في الجدول دائماً).
  final Map<String, Customer> customers = {};

  /// جدول مرتجعات البيع (إلحاقي).
  final List<SaleReturn> saleReturns = [];

  // ── جداول واجهة 2026 (تنفيذ مباشر بقرار المالك) ──
  /// الصناديق النقدية متعددة العملات: registerId → حالة.
  final Map<String, CashRegisterState> cashRegisters = {};

  /// فواتير البيع بحقول currencyCode و exchangeRateMicro.
  final Map<String, SalesInvoiceState> salesInvoices = {};

  /// الدفعات المرتبطة بالصناديق (داخل/خارج) — إلحاقي.
  final List<PaymentState> payments = [];

  /// أوامر الشراء.
  final Map<String, PurchaseOrderState> purchaseOrders = {};

  /// سندات الاستلام.
  final Map<String, GoodsReceiptState> goodsReceipts = {};

  /// فواتير الموردين.
  final Map<String, SupplierInvoiceState> supplierInvoices = {};

  /// فواتير الشراء المباشر (تجاوز دورة P2P) — واجهة 2026 (6.6.0).
  final Map<String, DirectPurchaseInvoiceState> directPurchaseInvoices = {};

  /// العملة الأساسية للمتجر لعملة الإبلاغ (الليرة افتراضياً).
  String baseCurrencyCode = 'SYP';

  /// تحويلات المستودعات — إلحاقي.
  final List<WarehouseTransferState> warehouseTransfers = [];

  /// سجل الباركود: barcode → itemId.
  final Map<String, String> itemBarcodes = {};

  /// جدول الدفعات بتواريخ الصلاحية FEFO — بطاقة T10.
  final Map<String, BatchState> batches = {};

  /// جدول تصنيفات المنتجات (القسم بهامشه) — بطاقة T13.
  final Map<String, ProductCategory> categories = {};

  // ── جداول الموارد البشرية — بطاقة T15 ──
  /// جدول الموظفين: employeeId → كيان (حذف منطقي).
  final Map<String, EmployeeState> employees = {};

  /// سجلات الحضور (إلحاقي).
  final List<AttendanceRecord> attendance = [];

  /// الإجازات المعتمدة (إلحاقي).
  final List<LeaveState> leaves = [];

  /// السلف النقدية من الصناديق (إلحاقي).
  final List<AdvanceState> advances = [];

  /// الغيابات المسجّلة بيوم وسبب (إلحاقي) — الملخص الشهري.
  final List<AbsenceRecord> absences = [];

  /// المسيوبات الصادرة: 'empId:YYYY-MM' → نتيجة (منع التكرار).
  final Map<String, PayrollResult> payrollRuns = {};

  /// سجل المسيورات الكاملة للشهر — قائمة المسيورات السابقة للعرض.
  final List<PayrollBatchState> payrollBatches = [];

  // ── جدول العكسات — واجهة 7.1.0 (عكس المستند بدل التعديل — القاعدة 8) ──
  /// المستندات العكسية: reversalDocId → كيان [ReversalDocState] مرتبط
  /// بالأصل (reversalOf). إلحاقي حصراً — لا حذف ولا تعديل على صفوفه،
  /// والأصل يبقى في جدوله معلّماً معكوساً بوجود هذا الصف.
  final Map<String, ReversalDocState> reversalDocs = {};

  // ── جداول الأصول الثابتة والمصروفات — بطاقة T16 ──
  /// جدول الأصول الثابتة: assetId → كيان (حذف منطقي).
  final Map<String, FixedAssetState> fixedAssets = {};

  /// دفعات الإهلاك المُرحّلة: 'assetId:YYYY-MM' → سجل (منع التكرار).
  final Map<String, DepreciationRecord> depreciationRuns = {};

  /// مراكز التكلفة: costCenterId → كيان (حذف منطقي).
  final Map<String, CostCenterState> costCenters = {};

  /// سندات المصروفات (إلحاقي).
  final List<ExpenseVoucher> expenseVouchers = [];

  /// أسعار الصرف المعتمدة: 'USD:SYP' → rateMicro.
  final Map<String, int> fxRates = {};

  // ── جدول المستخدمين — النظام الحقيقي للمستخدمين داخل الجهاز (7.0.0+74) ──
  /// جدول users: userId (= اسم المستخدم username) → حساب [UserAccount]
  /// من حزمة الحوكمة (الهاش حصراً — النص الأصلي لا يُخزَّن إطلاقاً).
  /// الحذف منطقي حصراً (isActive/deleted) ولا يُحذف صف إطلاقاً،
  /// والمخطط: id/username/displayName/role/branchId/passwordHash/salt/
  /// isActive/createdAtMs/updatedAtMs/deleted (+ pinHash/lastUsedAtMs).
  final Map<String, UserAccount> users = {};

  // ── جداول المنصة SaaS — بطاقة T20 ──
  /// خطط الاشتراك: planId → كيان (حذف منطقي).
  final Map<String, SaasPlanState> saasPlans = {};

  /// اشتراكات المستأجرين: tenantId → كيان.
  final Map<String, SaasTenantState> saasTenants = {};

  /// فواتير الاشتراك الشهرية (إلحاقي).
  final List<SaasInvoiceState> saasInvoices = [];

  /// سندات سداد فواتير الاشتراك (إلحاقي).
  final List<SaasPaymentState> saasPayments = [];

  /// عدّادات الاستخدام: 'tenantId:periodKey:key' → المجموع.
  final Map<String, int> saasUsage = {};

  /// فهرس فاتورة كل دورة اشتراك: 'tenantId:periodKey' → invoiceId (منع التكرار).
  final Map<String, String> saasInvoiceIndex = {};

  // ── جداول الإقفال المالي — بطاقة T21 ──
  /// سجلات الإقفال (إلحاقي — كل إعادة فتح وإقفال تُضيف سجلاً).
  final List<ClosingRunState> closingRuns = [];

  // ── جداول الولاء — بطاقة T21 ──
  /// حسابات الولاء: customerId → كيان.
  final Map<String, LoyaltyAccountState> loyaltyAccounts = {};

  /// سجل حركات الولاء (إلحاقي).
  final List<LoyaltyLedgerEntry> loyaltyLedger = [];

  /// قواعد الاكتساب: currency → قاعدة.
  final Map<String, LoyaltyRuleState> loyaltyRules = {};

  /// العروض الموسمية: offerId → كيان.
  final Map<String, LoyaltyOfferState> loyaltyOffers = {};

  int _txnCounter = 0;

  /// هل توجد معاملة حية الآن؟ — مفتاح انضمام المعاملات المتداخلة.
  bool _inTransaction = false;

  /// تنفيذ ذرّي: لقطة كاملة عند البدء وتراجع كامل عند الفشل —
  /// بلا جداول جزئية ولا سطر تدقيق متروك (سلوك Block D الموثق).
  ///
  /// **انضمام المعاملات المتداخلة:** حين يكون الغلاف حياً (نمط runOp في
  /// الواجهة الذي يلفّ نداءات خدمات تفتح معاملاتها الذرّية داخلياً) لا
  /// تُؤخذ لقطة ثانية ولا يُبنى تراجع داخلي — فشل الداخل ينتشر للغلاف
  /// فيتراجع هو عن كل شيء، ونجاح الداخل يبقى مغطى بتراجع الغلاف إن فشل
  /// ما بعده. دلالة الذرّية واحدة كاملة، والأثر: لقطة واحدة لكل نقرة
  /// بدل اثنتين — وهي نفس آلية التثقيل التي جمّدت الإقلاع (بذر داخل
  /// غلاف) فتُمنع هنا في كل مسارات الواجهة من جذورها.
  T run<T>(String id, T Function(InMemoryDb db) body) {
    if (_inTransaction) {
      // انضمام للمعاملة الجارية: الجسم نفسه بلا لقطة جديدة.
      return body(this);
    }
    _inTransaction = true;
    try {
      return _runExclusive(id, body);
    } finally {
      _inTransaction = false;
    }
  }

  /// المسار الحصري للمعاملة القائمة — لقطة كاملة وتراجع كامل.
  T _runExclusive<T>(String id, T Function(InMemoryDb db) body) {
    final itemsSnap = Map<String, ItemState>.of(items);
    final movementsSnap = List<InventoryMovement>.of(movements);
    final productsSnap = Map<String, ProductState>.of(products);
    final journalSnap = List<JournalEntry>.of(journalEntries);
    final seqSnap = Map<String, int>.of(sequences);
    final customersSnap = Map<String, Customer>.of(customers);
    final returnsSnap = List<SaleReturn>.of(saleReturns);
    final registersSnap = Map<String, CashRegisterState>.of(cashRegisters);
    final salesSnap = Map<String, SalesInvoiceState>.of(salesInvoices);
    final paymentsSnap = List<PaymentState>.of(payments);
    final poSnap = Map<String, PurchaseOrderState>.of(purchaseOrders);
    final grnSnap = Map<String, GoodsReceiptState>.of(goodsReceipts);
    final siSnap = Map<String, SupplierInvoiceState>.of(supplierInvoices);
    final directSnap = Map<String, DirectPurchaseInvoiceState>.of(directPurchaseInvoices);
    final baseCurrencySnap = baseCurrencyCode;
    final transfersSnap = List<WarehouseTransferState>.of(warehouseTransfers);
    final barcodesSnap = Map<String, String>.of(itemBarcodes);
    final batchesSnap = Map<String, BatchState>.of(batches);
    final categoriesSnap = Map<String, ProductCategory>.of(categories);
    final employeesSnap = Map<String, EmployeeState>.of(employees);
    final attendanceSnap = List<AttendanceRecord>.of(attendance);
    final leavesSnap = List<LeaveState>.of(leaves);
    final advancesSnap = List<AdvanceState>.of(advances);
    final absencesSnap = List<AbsenceRecord>.of(absences);
    final payrollSnap = Map<String, PayrollResult>.of(payrollRuns);
    final payrollBatchesSnap = List<PayrollBatchState>.of(payrollBatches);
    final reversalDocsSnap = Map<String, ReversalDocState>.of(reversalDocs);
    final fixedAssetsSnap = Map<String, FixedAssetState>.of(fixedAssets);
    final depreciationSnap = Map<String, DepreciationRecord>.of(depreciationRuns);
    final costCentersSnap = Map<String, CostCenterState>.of(costCenters);
    final expenseVouchersSnap = List<ExpenseVoucher>.of(expenseVouchers);
    final fxSnap = Map<String, int>.of(fxRates);
    final usersSnap = Map<String, UserAccount>.of(users);
    final saasPlansSnap = Map<String, SaasPlanState>.of(saasPlans);
    final saasTenantsSnap = Map<String, SaasTenantState>.of(saasTenants);
    final saasInvoicesSnap = List<SaasInvoiceState>.of(saasInvoices);
    final saasPaymentsSnap = List<SaasPaymentState>.of(saasPayments);
    final saasUsageSnap = Map<String, int>.of(saasUsage);
    final saasInvoiceIndexSnap = Map<String, String>.of(saasInvoiceIndex);
    final closingRunsSnap = List<ClosingRunState>.of(closingRuns);
    final loyaltyAccountsSnap = Map<String, LoyaltyAccountState>.of(loyaltyAccounts);
    final loyaltyLedgerSnap = List<LoyaltyLedgerEntry>.of(loyaltyLedger);
    final loyaltyRulesSnap = Map<String, LoyaltyRuleState>.of(loyaltyRules);
    final loyaltyOffersSnap = Map<String, LoyaltyOfferState>.of(loyaltyOffers);
    final auditLen = audit.length;
    final tx = AppTransaction('txn-${++_txnCounter}:$id');

    try {
      final result = body(this);
      tx.commit();
      return result;
    } catch (e) {
      // التراجع الكامل: سجل التدقيق أولاً ثم الجداول — لا أثر إطلاقاً.
      // الدفاعية: جسم المعاملة قد يقلّص سجل التدقيق نفسه (استعادة نسخة
      // تعيد بناء السلسلة) — فلا يُقنّع خطأ الجسم الأصلي بفشل التراجع.
      try {
        audit.truncateTo(auditLen);
      } catch (_) {}
      items
        ..clear()
        ..addAll(itemsSnap);
      movements
        ..clear()
        ..addAll(movementsSnap);
      products
        ..clear()
        ..addAll(productsSnap);
      journalEntries
        ..clear()
        ..addAll(journalSnap);
      sequences
        ..clear()
        ..addAll(seqSnap);
      customers
        ..clear()
        ..addAll(customersSnap);
      saleReturns
        ..clear()
        ..addAll(returnsSnap);
      cashRegisters
        ..clear()
        ..addAll(registersSnap);
      salesInvoices
        ..clear()
        ..addAll(salesSnap);
      payments
        ..clear()
        ..addAll(paymentsSnap);
      purchaseOrders
        ..clear()
        ..addAll(poSnap);
      goodsReceipts
        ..clear()
        ..addAll(grnSnap);
      supplierInvoices
        ..clear()
        ..addAll(siSnap);
      directPurchaseInvoices
        ..clear()
        ..addAll(directSnap);
      baseCurrencyCode = baseCurrencySnap;
      warehouseTransfers
        ..clear()
        ..addAll(transfersSnap);
      itemBarcodes
        ..clear()
        ..addAll(barcodesSnap);
      batches
        ..clear()
        ..addAll(batchesSnap);
      categories
        ..clear()
        ..addAll(categoriesSnap);
      employees
        ..clear()
        ..addAll(employeesSnap);
      attendance
        ..clear()
        ..addAll(attendanceSnap);
      leaves
        ..clear()
        ..addAll(leavesSnap);
      advances
        ..clear()
        ..addAll(advancesSnap);
      absences
        ..clear()
        ..addAll(absencesSnap);
      payrollRuns
        ..clear()
        ..addAll(payrollSnap);
      payrollBatches
        ..clear()
        ..addAll(payrollBatchesSnap);
      reversalDocs
        ..clear()
        ..addAll(reversalDocsSnap);
      fixedAssets
        ..clear()
        ..addAll(fixedAssetsSnap);
      depreciationRuns
        ..clear()
        ..addAll(depreciationSnap);
      costCenters
        ..clear()
        ..addAll(costCentersSnap);
      expenseVouchers
        ..clear()
        ..addAll(expenseVouchersSnap);
      fxRates
        ..clear()
        ..addAll(fxSnap);
      users
        ..clear()
        ..addAll(usersSnap);
      saasPlans
        ..clear()
        ..addAll(saasPlansSnap);
      saasTenants
        ..clear()
        ..addAll(saasTenantsSnap);
      saasInvoices
        ..clear()
        ..addAll(saasInvoicesSnap);
      saasPayments
        ..clear()
        ..addAll(saasPaymentsSnap);
      saasUsage
        ..clear()
        ..addAll(saasUsageSnap);
      saasInvoiceIndex
        ..clear()
        ..addAll(saasInvoiceIndexSnap);
      closingRuns
        ..clear()
        ..addAll(closingRunsSnap);
      loyaltyAccounts
        ..clear()
        ..addAll(loyaltyAccountsSnap);
      loyaltyLedger
        ..clear()
        ..addAll(loyaltyLedgerSnap);
      loyaltyRules
        ..clear()
        ..addAll(loyaltyRulesSnap);
      loyaltyOffers
        ..clear()
        ..addAll(loyaltyOffersSnap);
      tx.markRolledBack();
      rethrow;
    }
  }

  /// يستهلك الرقم التالي من عداد مسمى — التراجع الذري يستعيد العداد
  /// («لا استهلاك دون حاجة» — قاعدة بروتوكول العمل 6).
  int nextSequence(String key) {
    final next = (sequences[key] ?? 0) + 1;
    sequences[key] = next;
    return next;
  }

  /// القيمة الحالية لعداد (للقراءة لا للاستهلاك).
  int peekSequence(String key) => sequences[key] ?? 0;
}
