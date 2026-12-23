/// حالة التطبيق — الجسر بين واجهة Flutter ونواة حساب+ الوظيفية.
///
/// كل عملية مالية تمر عبر [runOp] الذي ينفذها داخل معاملة ذرّية واحدة
/// (InMemoryDb.run): فشل أي خطوة يتراجع بكل شيء ولا يترك أثراً، ورسالة
/// الرفض تعود من طبقة الخدمة لا من الشاشة (البند 9 من Block D).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'core/auth/login_guard.dart';
import 'core/auth/session_store.dart';

/// المهلة القصوى لكل خطوة إقلاع — 6 ثوانٍ حرفياً كما يتطلب عقد الإقلاع:
/// أي خطوة (فتح المخزن/الجلسة/البذر) تتجاوزها تُرمى [TimeoutException]
/// فتنتقل الواجهة فوراً إلى شاشة الخطأ الحمراء بأزرارها بدل أي تجمّد.
const Duration kBootStepTimeout = Duration(seconds: 6);

/// مفتاح تفضيل الوضع الليلي في التخزين الآمن — قيمة نصية واحدة
/// ('system' | 'light' | 'dark') تُحفظ محلياً وتُستعاد في كل إقلاع.
const String kThemeModePrefKey = 'hesab.themeMode';

/// أقسام القائمة الجانبية الديناميكية — تتوسع بكل شاشة جديدة.
///
/// ترتيب القيم التاريخية (dashboard…aiAgent) ثابت حرفياً — الأقسام الجديدة
/// (بطاقات «العلوي») تُضاف بعده حصراً حتى لا يتعطل أي باحث اعتمد الترتيب.
enum AppSection {
  dashboard,
  pos,
  cashRegisters,
  purchases,
  transfers,
  aiAgent,
  items,
  customers,
  suppliers,
  accounts,
  reports,
  hr,
  fixedAssets,
  invoices,
  settings,
  governance;

  String get titleAr => switch (this) {
        AppSection.dashboard => 'لوحة القيادة 2026',
        AppSection.pos => 'نقطة البيع',
        AppSection.cashRegisters => 'الصناديق والعملات',
        AppSection.purchases => 'المشتريات والمخزون',
        AppSection.transfers => 'التحويلات والباركود',
        AppSection.aiAgent => 'الوكيل الذكي',
        AppSection.items => 'الأصناف والمخزون',
        AppSection.customers => 'العملاء',
        AppSection.suppliers => 'الموردون',
        AppSection.accounts => 'الحسابات وقيود اليومية',
        AppSection.reports => 'التقارير',
        AppSection.hr => 'الموارد البشرية',
        AppSection.fixedAssets => 'الأصول الثابتة',
        AppSection.invoices => 'الفواتير',
        AppSection.settings => 'الإعدادات',
        AppSection.governance => 'الحوكمة والنسخ',
      };

  String get iconChar => switch (this) {
        AppSection.dashboard => '◈',
        AppSection.pos => '▣',
        AppSection.cashRegisters => '₭',
        AppSection.purchases => '⇄',
        AppSection.transfers => '⇉',
        AppSection.aiAgent => '✦',
        AppSection.items => '▤',
        AppSection.customers => '☻',
        AppSection.suppliers => '⛟',
        AppSection.accounts => '∑',
        AppSection.reports => '▥',
        AppSection.hr => '⚽',
        AppSection.fixedAssets => '⌂',
        AppSection.invoices => '▦',
        AppSection.settings => '⚙',
        AppSection.governance => '⛨',
      };
}

/// مرحلة واجهة المصادقة — ماذا تظهر الشاشة قبل الوصول إلى اللوحة (7.0.0+74).
///
/// • [ownerSetup]: جدول المستخدمين فارغ — مسار «إنشاء حساب المالك».
/// • [login]: مستخدمون موجودون وبلا جلسة صالحة — شاشة الدخول.
/// • [shell]: جلسة حقيقية نشطة — اللوحة كاملة.
enum AuthUiPhase { ownerSetup, login, shell }

/// حالة التطبيق الواحدة — تُستمع إليها كل الشاشات.
///
/// دورة الحياة صريحة حصراً: المنشئ يربط الخدمات فقط ولا يرمي أبداً،
/// و[initialize] يُنتظر اكتماله (تهيئة الخدمات + البذرة) قبل رسم اللوحة.
/// ثلاث حالات ظاهرة على الشاشة لا إرجاع فارغ صامت أبداً:
/// (1) `!ready && bootError == null` → تحميل،
/// (2) `bootError != null` → رسالة عربية + زر إعادة محاولة،
/// (3) `ready` → اللوحة كاملة (وقاعدة فارغة تُعرض برسالة توضيحية).
class AppState extends ChangeNotifier {
  final InMemoryDb db = InMemoryDb();

  /// خدمة الدخول الحقيقية — فوق جدول users في قاعدة البيانات نفسها
  /// (AuditLog المشترك: كل عملية مستخدم تُسجل بسلسلة الهاش ذاتها).
  late final AuthService auth =
      AuthService(audit: db.audit, usersTable: db.users);

  /// مخزن القيم الآمن للجلسة — ذاكرة حصراً داخل إطار الاختبار.
  final SecureKv secureKv;

  /// حارس محاولات الدخول — عدّ وقفل أُسّي على نفس الجهاز.
  late final LoginAttemptGuard loginGuard =
      LoginAttemptGuard(persistence: secureKv);

  /// بوابة المصادقة الحقيقية (7.0.0+74): تُفعَّل من نقاط الإقلاع الحقيقية
  /// حصراً (HesabBootstrapApp) فتفتح شاشة الدخول/إنشاء المالك؛ وكل
  /// مسارات الاختبار القديمة تبقى بلا بوابة (سلوكها الموثق حرفياً —
  /// جلسة مدير محلية افتراضية) بينما للبوابة الجديدة اختباراتها الإلزامية.
  final bool authGateEnabled;

  late final CashRegisterService cash;
  late final InventoryService inventory;
  late final SalesService sales;
  late final PurchasesService purchases;
  late final DirectPurchaseService directPurchase;
  late final WarehouseTransferService transfers;
  late final AiAgentService agent;
  late final ProductCatalogService products;
  late final ProductAdvancedService productsAdvanced;
  late final CustomerService customersService;
  late final CustomerSupplierService customerSupplierService;
  late final HrService hrService;
  late final FixedAssetsService assetsService;
  late final ExpenseService expensesService;
  late final PeriodLockingService periods;
  late final SaleReturnService returnsService;

  /// خدمة العكس — واجهة 7.1.0: عكس المستند المرحّل بدل تعديله.
  late final ReversalService reversals;

  /// خدمة التتبع الموحد — تايملاين المستندات ودورة P2P وسجل الموظف.
  late final DocumentTrackingService tracking;
  late final AiAgentAdvancedService agentAdvanced;
  late final AdvancedReportsService reportsAdvanced;
  late final SaasService saas;
  late final FinancialCloseService close;
  late final LoyaltyService loyalty;
  late final AgedPayablesService payables;
  late final AlertService alertService;
  late final ItemProfitabilityService profitability;
  late final ReconciliationService reconciliation;
  late final AgentBadgeService agentBadges;

  /// الجلسة الحالية — قابلة للتبديل من القائمة الجانبية (عرض أدوار RBAC).
  ///
  /// قد تبدأ فارغة تماماً (أول تشغيل بلا جلسة مخزّنة) — الوصول عبر [session]
  /// يضمن جلسة مدير افتراضية محلية فوراً، فلا يخفي أي حاجز محتوى اللوحة
  /// عند غياب الجلسة/الدور إطلاقاً.
  UserSession? _session;

  /// الجلسة المضمونة — تُنشأ مديراً محلياً عند غيابها ولا ترجع فارغة أبداً.
  UserSession get session {
    ensureSession();
    return _session!;
  }

  /// ضمان وجود جلسة صالحة — إنشاء دور مدير افتراضي محلي عند غيابها.
  ///
  /// هذا هو «إنشاء دور المدير الافتراضي عند أول تشغيل»: لا شاشة دخول على
  /// هذا المسار، وغياب الجلسة لا يخفي أي محتوى من اللوحة أبداً.
  void ensureSession() {
    if (_session != null) return;
    _session = const UserSession(
      userId: 'مالك-النظام',
      role: Role.manager,
      branchId: 1,
    );
  }

  AppSection selectedSection = AppSection.dashboard;

  /// اكتملت التهيئة (الخدمات + البذرة) ويمكن رسم اللوحة.
  bool ready = false;

  /// فشل التهيئة — يظهر كرسالة عربية وزر إعادة محاولة بدل شاشة فارغة.
  Object? bootError;

  /// أثر مكدس فشل التهيئة — يُعرض كاملاً في الشاشة الحمراء عند فشل الإقلاع.
  StackTrace? bootErrorStack;

  /// اسم الخطوة التي ينتظرها التطبيق الآن — يظهر في شريط التشخيص وسطر
  /// تشخيص أعلى اللوحة، فلا بقاء في مسار غير مرئي أبداً.
  String bootStep = 'لم تبدأ';

  /// حالة مخزن البيانات للعرض — محدثة أثناء خطوات الإقلاع.
  String get dbStateAr {
    if (bootError != null) return 'فشل التهيئة';
    if (!ready) return 'قيد التهيئة';
    return 'جاهزة';
  }

  /// أُنشئت الجلسة محلياً في هذا الإقلاع (أول تشغيل بلا جلسة).
  bool firstRunSessionCreated = false;

  /// زُرعت البيانات الأولية في هذا الإقلاع (أول تشغيل على متجر فارغ).
  bool firstRunSeedCreated = false;

  /// أغلق المستخدم بطاقة «أول تشغيل» يدوياً — تختفي حصراً ولا تعود
  /// في هذه الجلسة بعد الإغلاق (زر × على البطاقة نفسها).
  bool firstRunCardDismissed = false;

  /// إغلاق بطاقة «أول تشغيل» — نقطة التحكم الواحدة من زر ×.
  void dismissFirstRunCard() {
    firstRunCardDismissed = true;
    notifyListeners();
  }

  // ── التحديث الحي (7.2.0+76): Pull-to-refresh والهياكل العظمية ──

  /// التحديث الحي جارٍ الآن — تعرضه الشاشات Skeletons بدل فراغ صامت أو
  /// مؤشر دوّار بلا سياق، ويُرفع من [refresh] حصراً.
  bool refreshing = false;

  /// ختم كل دورة تحديث — عدّاد تصاعدي يثبت في الاختبارات أن السحب
  /// أطلق تحديداً فعلاً (يُستدعى initialize أو refresh كما تطلب البوابة).
  int refreshStamp = 0;

  /// تحديث البيانات الحي — المصدر الوحيد لعلم [refreshing].
  ///
  /// البيانات حية في الذاكرة فلا إعادة فتح قاعدة — الدورة ترفع العلم،
  /// وتنهض إطاراً مرئياً (300 مللي ثانية قابلة للقياس) فترى الشاشة
  /// الهياكل العظمية فعلاً لا وميضاً صامتاً، ثم تنخفض وتعلم الواجهة.
  /// آمنة للاستدعاء المتكرر: دورة جارية تُتخطى بلا تداخل أبداً.
  Future<void> refresh() async {
    if (refreshing || !ready) return;
    refreshing = true;
    refreshStamp++;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    refreshing = false;
    notifyListeners();
  }

  // ── الوضع الليلي (7.2.0+76): تفضيل الثيم المحفوظ محلياً ──

  /// تفضيل الوضع الليلي — نصي حصراً ('system' | 'light' | 'dark') كي
  /// تبقى هذه الحزمة فوق foundation وحدها بلا أي استيراد Material،
  /// والتحويل إلى [ThemeMode] يجري في main.dart المصدر الوحيد للثيم.
  String themeModePref = 'system';

  /// تحميل تفضيل الثيم المحفوظ من التخزين الآمن — يُستدعى بعد الإقلاع
  /// من الهيكل الجذري بلا أي لمس لخطوات الإقلاع نفسها (لا خطوة جديدة
  /// ولا تغيير ترتيبها)، وأي فشل يعيد التفضيل الافتراضي «حسب النظام»
  /// بصمت فلا يعلق الإقلاع أبداً.
  Future<void> loadThemeModePref() async {
    try {
      final saved = await secureKv.read(kThemeModePrefKey);
      if (saved == 'light' || saved == 'dark' || saved == 'system') {
        themeModePref = saved!;
        notifyListeners();
      }
    } catch (_) {
      // لا تخزين آمن متاح (منصات الاختبار) — الافتراضي «حسب النظام» باقٍ.
    }
  }

  /// ضبط تفضيل الوضع الليلي وحفظه محلياً — من بطاقة الإعدادات حصراً.
  Future<void> setThemeModePref(String value) async {
    if (value != 'system' && value != 'light' && value != 'dark') return;
    themeModePref = value;
    notifyListeners();
    try {
      await secureKv.write(kThemeModePrefKey, value);
    } catch (_) {
      // حفظ التفضيل لا يفشل العملية — التفضيل الحي باقٍ في الذاكرة.
    }
  }

  /// لحظة بدء الإقلاع — يحسب منها سطر التشخيص «وقت الانتظار» على الشاشة.
  DateTime? bootStartedAt;

  /// لحظة بدء الخطوة الحالية — لعرض زمن انتظار الخطوة نفسها في التشخيص.
  DateTime? bootStepStartedAt;

  /// الوضع الآمن: تهيئة بلا أي عمل ثقيل — بلا فحص مخزن وبلا بذرة، جلسة
  /// مدير محلية + مخزن فارغ مبسّط حصراً. يفتحه زر «الدخول بوضع آمن
  /// (Safe Mode)» من شاشة الخطأ لضمان عدم بقاء المستخدم عالقاً أبداً.
  final bool safeMode;

  /// تأخير اختياري يُحقن داخل كل خطوة إقلاع للاختبارات — لمحاكاة خطوة
  /// علّاقة فعلياً والتأكد من إطلاق مهلة الـ 6 ثوانٍ الحرفية.
  @visibleForTesting
  final Duration? bootStepDelayForTest;

  /// عدد الثواني المنتظرة منذ بدء الإقلاع — يظهر في شاشة الإقلاع الحية.
  int get bootWaitSeconds {
    final started = bootStartedAt;
    if (started == null) return 0;
    final seconds = DateTime.now().difference(started).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  /// عدّاد نسخ البيانات — يزيد مع كل [notifyListeners] فتُبطَل صلاحية
  /// اللقطات المخزنة تلقائياً بعد أي عملية (حتى الكتابة المباشرة عبر
  /// الخدمات تتبعها إشعارة في كل المسارات الحية).
  int _dataVersion = 0;

  @override
  void notifyListeners() {
    // لقطة اللقطات: أي إشعار يُبطِل اللقطات المخزنة — الحصول داخل build
    // يقرأ القيمة المخزنة حصراً ولا يفرز ولا يعيد بناء قوائم إطلاقاً.
    _dataVersion++;
    super.notifyListeners();
  }

  /// لقطة الصناديق النشطة — تُبنى مرة واحدة بين إشارتين حصراً.
  List<CashRegisterState>? _registersSnapshot;
  int? _registersSnapshotStamp;

  /// لقطة الأصناف النشطة — تُبنى مرة واحدة بين إشارتين حصراً.
  List<ItemState>? _itemsSnapshot;
  int? _itemsSnapshotStamp;

  /// لقطة فواتير البيع — تُبنى مرة واحدة بين إشارتين حصراً.
  List<SalesInvoiceState>? _invoicesSnapshot;
  int? _invoicesSnapshotStamp;

  /// لقطة التنبيهات الذكية — تُبنى مرة واحدة بين إشارتين حصراً.
  List<AlertItem>? _alertsSnapshot;
  int? _alertsSnapshotStamp;

  /// لقطة شعارات الوكيل الذكي — تُبنى مرة واحدة بين إشارتين حصراً.
  AgentBadgeSummary? _badgesSnapshot;
  int? _badgesSnapshotStamp;

  /// لقطة مخزنة لقائمة واحد — بصمة الصلاحية تجمع عدّاد الإشعارات وأطوال
  /// الجداول ذات العلاقة: أي كتابة عبر runOp (إشعار) أو أي تغيّر طول
  /// (إضافة/حذف) تُبطِل اللقطة، والتحديث في المكان نفسه يتبعه إشعار
  /// في كل مسارات الواجهة الحية. الحصول المتكرر داخل build يقرأ القيمة
  /// المخزنة حصراً — لا فرز ولا نسخ ولا إشعارات أثناء الرسم أبداً.
  T _snapshot<T>(int Function() stamp, T? current, int? currentStamp,
      T Function() build, void Function(T value, int stamp) store) {
    final s = stamp();
    if (currentStamp == s) return current as T;
    final value = build();
    store(value, s);
    return value;
  }

  /// خطوة يُعطل فيها الإقلاع عمداً للاختبارات — حقن عطل حقيقي داخل مسار
  /// الإقلاع نفسه (لا محاكاة خارجية): يمر عبر نفس try/catch الذي يعرض
  /// شاشة الخطأ على الجهاز الحقيقي.
  @visibleForTesting
  final String? bootFaultForTest;

  /// بدء الإقلاع بلا جلسة مخزّنة (أول تشغيل بلا جلسة) — الإقلاع يضمن
  /// جلسة مدير محلية عبر خطوة `session` فلا تُخفى اللوحة أبداً.
  @visibleForTesting
  final bool startWithoutSession;

  /// تتبع الجلسة داخل البذرة قبل اكتمالها — للسجل والتدقيق فقط.
  bool _initializing = false;

  AppState({
    Role initialRole = Role.manager,
    this.bootFaultForTest,
    this.startWithoutSession = false,
    this.safeMode = false,
    this.bootStepDelayForTest,
    this.authGateEnabled = false,
    SecureKv? secureKvForTest,
  }) : secureKv = secureKvForTest ?? defaultSecureKv() {
    // المسار المؤهّل (البوابة الجديدة): لا جلسة افتراضية «مالك-النظام»
    // إطلاقاً — الجلسة تأتي من شاشة الدخول أو إنشاء المالك حصراً.
    if (!startWithoutSession && !authGateEnabled) {
      _session = UserSession(
        userId: 'مالك-النظام',
        role: initialRole,
        branchId: 1,
      );
    }
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    // مُقفِل الفترات يُنشأ أولاً (7.3.0+77) — البيع يشاركه الآن مع بقية
    // الخدمات: بيع أو تحصيل على فترة مقفلة يرفض PeriodClosedException.
    periods = PeriodLockingService();
    sales = SalesService(db, inventory, cash, periods: periods);
    purchases = PurchasesService(db, inventory, cash);
    transfers = WarehouseTransferService(db, inventory);
    agent = AiAgentService(db, cash);
    products = ProductCatalogService(db, inventory);
    productsAdvanced = ProductAdvancedService(db, products);
    customersService = CustomerService(db);
    customerSupplierService = CustomerSupplierService(db);
    // الشراء المباشر (6.6.0) — يشارك مُقفِل الفترات نفسه مع بقية الخدمات.
    directPurchase = DirectPurchaseService(db, inventory, cash, periods: periods);
    hrService = HrService(db, cash, periods: periods);
    assetsService = FixedAssetsService(db, cash);
    expensesService = ExpenseService(db, cash);
    returnsService = SaleReturnService(db, periods, inventory);
    // العكس والتتبع الموحد (7.1.0) — فوق النواة نفسها بلا أي مسار خارجي.
    reversals = ReversalService(db, inventory, cash);
    tracking = DocumentTrackingService(db);
    agentAdvanced = AiAgentAdvancedService(db, cash);
    reportsAdvanced = AdvancedReportsService(db);
    saas = SaasService(db, cash);
    close = FinancialCloseService(db, periods);
    loyalty = LoyaltyService(db);
    payables = AgedPayablesService(db);
    alertService = AlertService(db);
    profitability = ItemProfitabilityService(db);
    reconciliation = ReconciliationService(db);
    agentBadges = AgentBadgeService(db, alertService);
  }

  /// تهيئة التطبيق — خطوات إقلاع مسمّاة ينتظرها التطبيق فعلياً.
  ///
  /// الخطوات بالترتيب (كل اسم يظهر على الشاشة أثناء انتظارها):
  /// 1. `db-open`: فحص مخزن البيانات الحقيقي وقراءة الجداول.
  /// 2. `session`: ضمان جلسة مدير محلية (تُنشأ افتراضياً عند غيابها —
  ///    غياب الجلسة لا يمنع رسم اللوحة أبداً).
  /// 3. `seed`: بذر أول تشغيل على متجر فارغ (الفرع الرئيسي + صناديق
  ///    العملة الأساسية + أصناف البذرة) — ولا يكرر متجراً قديماً أبداً.
  ///
  /// لا تُلقي أبداً: أي فشل أو تجاوز مهلة يُسجّل في [bootError] مع اسم
  /// الخطوة الفاشلة وتظل الواجهة قادرة على الرسم (شاشة حمراء بأزرار
  /// إعادة المحاولة والوضع الآمن). آمنة للاستدعاء المتكرر: الناجحة تُتخطى،
  /// والفاشلة يعاد محاولتها عبر [retryBoot]، والمتزامنة مع إقلاع آخر
  /// تُتخطى [_initializing].
  Future<void> initialize() async {
    if (ready || _initializing) return;
    _initializing = true;
    bootError = null;
    bootErrorStack = null;
    bootStartedAt ??= DateTime.now();
    bootStep = safeMode ? 'الوضع الآمن (بذرة مبسطة)' : 'تهيئة مسار الإقلاع';
    notifyListeners();
    // إطارة غير متزامنة صغيرة تسمح برسم حالة التحميل قبل العمل الثقيل.
    await Future<void>.delayed(Duration.zero);
    try {
      if (safeMode) {
        // الوضع الآمن حصراً: لا فحص مخزن ولا بذرة — أي عمل ثقيل محظور
        // هنا، فقط جلسة مدير محلية ثم الجاهزية الفورية للوحة.
        if (_session == null) {
          firstRunSessionCreated = true;
          ensureSession();
        }
        bootStep = 'اكتمل التهيئة';
        ready = true;
      } else {
        await _bootStep('db-open', () async {
          // فحص فتح مخزن البيانات الحقيقي: قراءة فعّالة للجداول الأساسية —
          // أي فشل وصول هنا يظهر على الشاشة باسم هذه الخطوة تحديداً.
          db.run('boot-open-db', (db) {
            final tableCounts = <String, int>{
              'registers': db.cashRegisters.length,
              'items': db.items.length,
              'audit': db.audit.length,
            };
            assert(tableCounts.isNotEmpty);
          });
        });

        await _bootStep('session', () async {
          if (authGateEnabled) {
            // المسار المؤهّل: استعادة الجلسة المحفوظة إن وُجدت ومستخدمها
            // نشط — وإلا تبقى الجلسة فارغة وتفتح بوابة الدخول/إنشاء المالك.
            await restoreSavedSession();
          } else if (_session == null) {
            firstRunSessionCreated = true;
            ensureSession();
          }
        });

        await _bootStep('seed', () async {
          // المسار المؤهّل: البذرة بعد وجود جلسة حقيقية حصراً — بلا جلسة
          // لا تُكتب صفوف تدقيق «مالك-النظام» إطلاقاً، والبذرة تؤجَّل
          // إلى لحظة إنشاء المالك أو الدخول (idempotent حرفياً).
          if (!authGateEnabled || _session != null) _seedFirstRun();
        });

        bootStep = 'اكتمل التهيئة';
        ready = true;
      }
    } catch (error, stackTrace) {
      bootError = error;
      bootErrorStack = stackTrace;
    } finally {
      _initializing = false;
      notifyListeners();
    }
  }

  /// تشغيل خطوة إقلاع واحدة مسمّاة — تحديث العرض قبل الانتظار، وحقن العطل
  /// الاختباري داخل مسار الإقلاع الحقيقي نفسه (نفس الالتقاط الذي يعرض
  /// شاشة الخطأ على الجهاز)، و**مهلة قصوى 6 ثوانٍ لكل خطوة**: التجاوز
  /// يرمي [TimeoutException] بنص عربي يسمّي الخطوة فتنتقل الواجهة فوراً
  /// إلى شاشة الخطأ بدل أي تجمّد أبدي.
  Future<void> _bootStep(String key, Future<void> Function() body) async {
    bootStep = _bootStepNameAr(key);
    bootStepStartedAt = DateTime.now();
    notifyListeners();
    if (bootFaultForTest == key) {
      // العطل الاختباري يمر عبر نفس مسار الخطوات الفعلي ويظهر بنفس الشاشة.
      await Future<void>.delayed(Duration.zero);
      throw StateError('عطل مقصود للاختبار داخل خطوة "${_bootStepNameAr(key)}"');
    }
    final Duration injectedDelay = bootStepDelayForTest ?? Duration.zero;
    try {
      // مهلة 6 ثوانٍ حرفياً على جسم الخطوة نفسه (والتأخير المحقون داخله
      // فتُطلق المهلة فعلاً في الاختبارات): لا خطوة تعلّق الواجهة أبداً.
      await Future<void>(() async {
        await Future<void>.delayed(injectedDelay);
        await body();
      }).timeout(
        kBootStepTimeout,
        onTimeout: () => throw TimeoutException(
          'انتهت المهلة القصوى (${kBootStepTimeout.inSeconds} ثوانٍ) '
          'أثناء خطوة "${_bootStepNameAr(key)}"',
        ),
      );
    } on TimeoutException {
      rethrow; // يلتقطها initialize وتعرضه شاشة الخطأ باسم الخطوة.
    }
  }

  /// الاسم العربي المعروض لكل خطوة إقلاع — يظهر في التشخيص على الجهاز.
  static String _bootStepNameAr(String key) => switch (key) {
        'db-open' => 'فتح مخزن البيانات والتحقق من الجداول',
        'session' => 'ضمان جلسة المدير المحلية',
        'seed' => 'بذر البيانات الأولية للفرع الرئيسي',
        _ => key,
      };

  /// إعادة المحاولة بعد فشل تهيئة — يُظهر زرها شاشة الخطأ.
  Future<void> retryBoot() async {
    ready = false;
    bootError = null;
    bootErrorStack = null;
    notifyListeners();
    await initialize();
  }

  void selectSection(AppSection section) {
    // بوابة RBAC في الانتقال نفسه (المسار المؤهّل): قسم محجوب عن الدور
    // لا يُفتح — سطر تدقيق رفض صريح بمعرف المستخدم الحقيقي ولا انتقال.
    if (authGateEnabled && !canSee(section)) {
      db.audit.append(
        actor: session.userId,
        action: 'section-denied',
        docType: 'section',
        docRef: section.name,
        payload: {'role': session.role.name},
      );
      notifyListeners();
      return;
    }
    selectedSection = section;
    notifyListeners();
  }

  void switchRole(Role role) {
    _session = UserSession(
      userId: 'مالك-النظام',
      role: role,
      branchId: 1,
    );
    notifyListeners();
  }

  // ═══════════════════════════════════════════════════════════════════════
  // المستخدمون والجلسة الحقيقية — 7.0.0+74 (دخول/مستخدمون داخل الجهاز)
  // ═══════════════════════════════════════════════════════════════════════

  /// مرحلة واجهة المصادقة الحالية — نقطة التوجيه الوحيدة لجذر الهيكل:
  /// جدول users فارغ → إنشاء المالك؛ بلا جلسة صالحة → الدخول؛ وإلا اللوحة.
  /// (بدون البوابة المؤهَّلة تعود [AuthUiPhase.shell] دائماً — سلوك المسارات
  /// القديمة الموثق حرفياً.)
  AuthUiPhase get authPhase {
    if (!authGateEnabled) return AuthUiPhase.shell;
    if (db.users.isEmpty) return AuthUiPhase.ownerSetup;
    final s = _session;
    if (s == null) return AuthUiPhase.login;
    final row = db.users[s.userId];
    if (row == null || row.deleted || !row.isActive) {
      // جلسة مستخدم لم يعد نشطاً — الوصول إلى الدخول حصراً.
      return AuthUiPhase.login;
    }
    return AuthUiPhase.shell;
  }

  /// استعادة الجلسة المحفوظة من التخزين الآمن — خطوة إقلاع للمسار المؤهَّل:
  /// مستخدم موجود ونشط ⇒ جلسة كاملة؛ غير موجود أو معطل ⇒ مسح الجلسة
  /// المحفوظة حصراً فتفتح شاشة الدخول (المعطل لا يعود بحفظ قديم أبداً).
  Future<void> restoreSavedSession() async {
    await loginGuard.restore();
    final saved = await SessionStore.loadUserId(secureKv);
    if (saved == null) return;
    final row = db.users[saved];
    if (row == null || row.deleted || !row.isActive) {
      await SessionStore.clear(secureKv);
      return;
    }
    _session = UserSession(
      userId: row.userId,
      role: row.role,
      branchId: row.branchId,
    );
  }

  /// إنشاء حساب المالك — أول تشغيل حصراً (جدول users فارغ): ينشئ المستخدم
  /// بدور مدير وفرع 1 عبر [AuthService.bootstrapAdmin] داخل معاملة ذرّية،
  /// ثم يعيّن الجلسة ويشغّل البذرة المؤجلة (onboarding الموجود) ويحفظ
  /// الجلسة في التخزين الآمن.
  Future<({bool ok, String message})> createOwnerAccount({
    required String displayName,
    required String username,
    required String password,
    String? pin,
  }) async {
    final result = runOp('owner-create', () {
      if (db.users.isNotEmpty) {
        throw StateError(
            'يوجد مستخدمون بالفعل — إنشاء المالك لمرة واحدة حصراً');
      }
      PasswordPolicy.validateCredential(role: Role.manager, secret: password);
      final trimmedPin = (pin ?? '').trim();
      if (trimmedPin.isNotEmpty) PasswordPolicy.validatePin(trimmedPin);
      final trimmedId = username.trim();
      auth.bootstrapAdmin(
        userId: trimmedId,
        displayName: displayName.trim(),
        password: password,
        branchId: 1,
        pin: trimmedPin.isEmpty ? null : trimmedPin,
      );
      return 'أُنشئ حساب المالك «${displayName.trim()}»';
    });
    if (!result.ok) return result;
    firstRunSessionCreated = true;
    _session = UserSession(
      userId: username.trim(),
      role: Role.manager,
      branchId: 1,
    );
    // البذرة المؤجلة — الجلسة حقيقية الآن فلا صف تدقيق «مالك-النظام».
    _seedFirstRun();
    await loginGuard.reset();
    await SessionStore.saveUserId(secureKv, username.trim());
    notifyListeners();
    return result;
  }

  /// تسجيل الدخول ببيانات حقيقية — عبر [AuthService.login] مع العدّ
  /// والقفل الأُسّي عند 5 أخطاء متتالية على نفس الجهاز: النجاح يصفّر
  /// العدّ ويحفظ الجلسة في التخزين الآمن، والفشل يسجل سطر تدقيق
  /// login-failed (من الخدمة) ويزيد العدّ برسالة عربية واضحة.
  Future<({bool ok, String message})> loginWithCredentials({
    required String username,
    required String secret,
  }) async {
    await loginGuard.restore();
    if (loginGuard.isLocked) {
      final seconds = loginGuard.remainingLockSeconds;
      return (
        ok: false,
        message:
            'المحاولات كثيرة — الدخول مقفل مؤقتاً، أعد المحاولة بعد $seconds ثانية',
      );
    }
    try {
      final session = auth.login(userId: username.trim(), password: secret);
      _session = session;
      await loginGuard.reset();
      // البذرة الآمنة فوق متجر قديم — idempotent فلا تكرار أبداً.
      _seedFirstRun();
      await SessionStore.saveUserId(secureKv, session.userId);
      notifyListeners();
      return (
        ok: true,
        message: 'تم الدخول — مرحباً ${displayNameFor(session.userId) ?? session.userId}',
      );
    } on AuthFailedException catch (e) {
      await loginGuard.recordFailure();
      final remaining = loginGuard.remainingBeforeLock;
      final note = loginGuard.isLocked
          ? ' — الدخول مقفل مؤقتاً الآن'
          : (remaining <= 2 && remaining > 0
              ? ' — باقي $remaining محاولات قبل القفل المؤقت'
              : '');
      return (ok: false, message: '${e.reason}$note');
    }
  }

  /// تسجيل الخروج — يمسح الجلسة المحفوظة ويعيد شاشة الدخول (وهو نفسه
  /// «تبديل المستخدم»: الخروج ثم اختيار مستخدم آخر من شاشة الدخول).
  Future<void> logout() async {
    _session = null;
    selectedSection = AppSection.dashboard;
    await SessionStore.clear(secureKv);
    notifyListeners();
  }

  /// إضافة موظف بدور محدد — المدير حصراً (Rbac.check manageUsers من
  /// الخدمة) داخل معاملة ذرّية، مع سياسة الدخول حسب الدور.
  ({bool ok, String message}) registerEmployee({
    required String displayName,
    required String username,
    required Role role,
    required String secret,
    String? pin,
    int branchId = 1,
  }) {
    return runOp('user-register', () {
      PasswordPolicy.validateCredential(role: role, secret: secret);
      final trimmedPin = (pin ?? '').trim();
      if (trimmedPin.isNotEmpty) PasswordPolicy.validatePin(trimmedPin);
      auth.registerUser(
        actor: session,
        userId: username.trim(),
        displayName: displayName.trim(),
        role: role,
        password: secret,
        branchId: branchId,
        pin: trimmedPin.isEmpty ? null : trimmedPin,
      );
      return 'أُضيف الموظف «${displayName.trim()}» — ${role.ar}';
    });
  }

  /// تعطيل/تفعيل مستخدم (حذف منطقي حصراً) — المدير حصراً؛ رسالة رفض
  /// آخر مدير النشط تعود من الخدمة برسالة عربية عبر [runOp].
  ({bool ok, String message}) setUserActive({
    required String username,
    required bool active,
  }) {
    return runOp(active ? 'user-enable' : 'user-disable', () {
      auth.setUserActive(actor: session, userId: username, active: active);
      return active
          ? 'أُعيد تفعيل المستخدم «$username»'
          : 'عُطّل المستخدم «$username» — لن يدخل بعدها';
    });
  }

  /// تعديل ملف مستخدم (الاسم/الدور/الفرع) — المدير حصراً.
  ({bool ok, String message}) updateUserProfile({
    required String username,
    String? displayName,
    Role? role,
    int? branchId,
  }) {
    return runOp('user-update', () {
      auth.updateUser(
        actor: session,
        userId: username,
        displayName: displayName,
        role: role,
        branchId: branchId,
      );
      return 'حُدّث المستخدم «$username»';
    });
  }

  /// إعادة تعيين بيانات الدخول (كلمة مرور و/أو PIN) — المدير حصراً
  /// وسياسة الدخول تُطبَّق حسب دور المستخدم الهدف.
  ({bool ok, String message}) resetUserCredential({
    required String username,
    String? newPassword,
    String? newPin,
  }) {
    return runOp('user-reset-credential', () {
      final target = db.users[username];
      if (target == null) {
        throw StateError('المستخدم غير موجود ($username)');
      }
      final trimmedPin = (newPin ?? '').trim();
      if (newPassword != null && newPassword.isNotEmpty) {
        PasswordPolicy.validateCredential(
            role: target.role, secret: newPassword);
      }
      if (trimmedPin.isNotEmpty) PasswordPolicy.validatePin(trimmedPin);
      auth.resetCredential(
        actor: session,
        userId: username,
        newPassword: newPassword,
        newPin: trimmedPin.isEmpty ? null : trimmedPin,
      );
      return 'حُدّثت بيانات الدخول للمستخدم «$username»';
    });
  }

  /// كل المستخدمين — النشطون أولاً ثم بحسب المعرّف (للإدارة وشاشة الدخول).
  List<UserAccount> get usersList {
    final list = db.users.values.toList()
      ..sort((a, b) {
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        return a.userId.compareTo(b.userId);
      });
    return List.unmodifiable(list);
  }

  /// اسم المستخدم المعروض بمعرفه — null إن لم يوجد.
  String? displayNameFor(String userId) => db.users[userId]?.displayName;

  /// هل الجلسة الحالية تملك إدارة المستخدمين؟ — المدير حصراً.
  bool get canManageUsers => Rbac.has(session, Permission.manageUsers);

  /// تنفيذ عملية داخل معاملة ذرّية — الفشل يعود رسالة دون أي أثر.
  ///
  /// كل استثناءات الخدمات المعرّفة برسائل عربية تُلتقط صراحةً هنا وتُعرض
  /// رسالة رفضها على الشاشة، وشبكة أمان أخيرة تلتقط أي استثناء متبقٍّ
  /// فلا يُسقط أي زر الواجهة أبداً (لا شاشة حمراء من نقرة زر).
  ({bool ok, String message}) runOp(String name, String Function() body) {
    try {
      final message = db.run(name, (_) => body());
      notifyListeners();
      return (ok: true, message: message);
    } on PermissionDeniedException catch (e) {
      // منذ 6.4.1: رسالة عربية قصيرة مفهومة — بلا اسم الاستثناء ولا
      // اسم الصلاحية الإنجليزي ولا أي مصطلح تقني على الشاشة.
      return (ok: false, message: _permissionMessageAr(e));
    } on InsufficientCashException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on InsufficientStockException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on DoubleMoneyForbiddenException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on DeletedEntityException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on SelfApprovalException catch (e) {
      // بوابة Maker-Checker — المُقرِّر لا يساوي الصانع.
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on PeriodClosedException catch (e) {
      // إقفال الفترة المحاسبية — الرفض من الخدمة.
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on CreditLimitExceededException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on OverpaymentException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on CustomerHasOutstandingBalanceException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on CustomerNotFoundException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on ContractCurrencyMismatchException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on InvoiceNotFoundException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on ReturnQuantityExceededException catch (e) {
      return (ok: false, message: _friendlyMessage(e.toString()));
    } on StateError catch (e) {
      return (ok: false, message: e.message);
    } on ArgumentError catch (e) {
      return (
        ok: false,
        message:
            _friendlyMessage(e.message?.toString() ?? 'وسائط غير صالحة'),
      );
    } on Exception catch (e) {
      // شبكة الأمان الأخيرة — أي استثناء متبقٍّ يعود رسالة رفض ولا يُسقط
      // الواجهة أبداً (رسائل الخدمات كلها عربية أصلاً).
      return (ok: false, message: _friendlyMessage(e.toString()));
    }
  }

  /// رسالة عربية قصيرة مفهومة لرفض صلاحية — بلا اسم الاستثناء ولا اسم
  /// الصلاحية الإنجليزي ولا أي مصطلح تقني:
  /// • صلاحية المدير حصراً → «هذا الإجراء متاح للمدير فقط».
  /// • غير ذلك → «ليست لديك صلاحية لهذا الإجراء».
  static String _permissionMessageAr(PermissionDeniedException e) {
    final roles = Rbac.matrix[e.permission] ?? const <Role>{};
    final managerOnly = roles.length == 1 && roles.contains(Role.manager);
    return managerOnly
        ? 'هذا الإجراء متاح للمدير فقط'
        : 'ليست لديك صلاحية لهذا الإجراء';
  }

  /// تنزيل البادئة التقنية عن رسالة الاستثناء — نمط «ClassName: النص»
  /// يعود بالنص العربي بعد النقطتين حصراً؛ والرسائل العربية الصرفة
  /// تعود كما هي بلا أي تغيير — فلا يصل اسم استثناء إنجليزي إلى الشاشة.
  static String _friendlyMessage(String raw) {
    final m = raw.trim();
    final match =
        RegExp(r'^[A-Za-z_][A-Za-z0-9_]*:\s*([\s\S]+)$').firstMatch(m);
    return match?.group(1)?.trim() ?? m;
  }

  /// أرصدة الصناديق النشطة — للوحة الرئيسية (لقطة مخزنة بين إشارتين).
  List<CashRegisterState> get registers => _snapshot(
        () => Object.hash(_dataVersion, db.cashRegisters.length, db.audit.length),
        _registersSnapshot,
        _registersSnapshotStamp,
        () => cash.activeRegisters(branchId: 1),
        (value, stamp) {
          _registersSnapshot = value;
          _registersSnapshotStamp = stamp;
        },
      );

  /// فواتير البيع للفرع (لقطة مخزنة بين إشارتين).
  List<SalesInvoiceState> get invoices => _snapshot(
        () => Object.hash(_dataVersion, db.salesInvoices.length, db.audit.length),
        _invoicesSnapshot,
        _invoicesSnapshotStamp,
        () => sales.invoicesOfBranch(1),
        (value, stamp) {
          _invoicesSnapshot = value;
          _invoicesSnapshotStamp = stamp;
        },
      );

  /// التنبيهات الذكية (لقطة مخزنة) — بصمة تجمع عدّاد البيانات ووعاء
  /// الوقت بخمس دقائق: فحوص الصلاحية والاشتراكات والرواتب لا تتغير
  /// أسرع من ذلك، وكل عملية مالية عبر runOp تبطل اللقطة فوراً.
  List<AlertItem> get activeAlerts => _snapshot(
        () => Object.hash(_dataVersion,
            DateTime.now().toUtc().millisecondsSinceEpoch ~/ 300000),
        _alertsSnapshot,
        _alertsSnapshotStamp,
        () => alertService.collect(asOf: DateTime.now().toUtc()),
        (value, stamp) {
          _alertsSnapshot = value;
          _alertsSnapshotStamp = stamp;
        },
      );

  /// شعارات الوكيل الذكي بالتنبيهات — لقطة مخزنة كالتنبيهات حصراً:
  /// القراءة داخل build تقرأ القيمة المخزنة ولا تعيد التجميع أبداً.
  AgentBadgeSummary get activeBadges => _snapshot(
        () => Object.hash(_dataVersion,
            DateTime.now().toUtc().millisecondsSinceEpoch ~/ 300000),
        _badgesSnapshot,
        _badgesSnapshotStamp,
        () => agentBadges.badges(asOf: DateTime.now().toUtc()),
        (value, stamp) {
          _badgesSnapshot = value;
          _badgesSnapshotStamp = stamp;
        },
      );

  /// أوامر الشراء مرتبة بالأحدث.
  List<PurchaseOrderState> get purchaseOrders {
    final list = db.purchaseOrders.values.toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    return List.unmodifiable(list);
  }

  /// فواتير الموردين.
  List<SupplierInvoiceState> get supplierInvoices {
    final list = db.supplierInvoices.values.toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    return List.unmodifiable(list);
  }

  /// فواتير الشراء المباشر (6.6.0) — مرتبة بالأحدث.
  List<DirectPurchaseInvoiceState> get directPurchaseInvoices {
    final list = db.directPurchaseInvoices.values.toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    return List.unmodifiable(list);
  }

  /// سندات الاستلام — للمطابقة الثلاثية على الشاشة (بطاقة T9).
  List<GoodsReceiptState> get goodsReceipts {
    final list = db.goodsReceipts.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// تحويلات المستودعات.
  List<WarehouseTransferState> get transferLog =>
      List.unmodifiable(db.warehouseTransfers.reversed);

  /// أصناف الفرع النشطة (لقطة مخزنة بين إشارتين).
  List<ItemState> get items => _snapshot(
        () => Object.hash(_dataVersion, db.items.length, db.audit.length),
        _itemsSnapshot,
        _itemsSnapshotStamp,
        () {
          final list = db.items.values.where((i) => !i.isDeleted).toList()
            ..sort((a, b) => a.id.compareTo(b.id));
          return List.unmodifiable(list);
        },
        (value, stamp) {
          _itemsSnapshot = value;
          _itemsSnapshotStamp = stamp;
        },
      );

  /// العملاء النشطون (حذف منطقي مستبعد).
  List<Customer> get customers {
    final list = db.customers.values.where((c) => !c.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// قيود اليومية — الأحدث أولاً (شاشة الحسابات).
  List<JournalEntry> get journalEntries =>
      List.unmodifiable(db.journalEntries.reversed);

  /// الموظفون النشطون.
  List<EmployeeState> get employees {
    final list = db.employees.values.where((e) => !e.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// كل الموظفون بما فيهم المعطلون — لقائمة «المعطلين» في الموارد البشرية.
  List<EmployeeState> get employeesAll {
    final list = db.employees.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// سجلات الحضور — الأحدث أولاً (لشاشة الموارد البشرية).
  List<AttendanceRecord> get attendance =>
      List.unmodifiable(db.attendance.reversed);

  /// الإجازات المعتمدة — الأحدث أولاً.
  List<LeaveState> get leaves => List.unmodifiable(db.leaves.reversed);

  /// السلف النقدية — الأحدث أولاً.
  List<AdvanceState> get advances => List.unmodifiable(db.advances.reversed);

  /// سجل المسيورات الكاملة — الأحدث أولاً.
  List<PayrollBatchState> get payrollBatches =>
      List.unmodifiable(db.payrollBatches.reversed);

  /// الأصول الثابتة النشطة.
  List<FixedAssetState> get fixedAssets {
    final list = db.fixedAssets.values.where((a) => !a.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// سعر الصرف المعتمد دولار→ليرة بالميكرو (0 إن غاب).
  int get fxRateUsdToSypMicro => db.fxRates['USD:SYP'] ?? 0;

  /// تحويل مبلغ بالوحدة المصغرة إلى عملة الإبلاغ الأساسية (ل.س):
  /// الليرة 1:1 والدولار بسعر الصرف المعتمد (حساب int حصراً).
  int _toBaseSyp(int amountMinor, String currency) {
    if (currency == 'SYP' || currency == 'SYR') return amountMinor;
    final rate = fxRateUsdToSypMicro;
    if (rate <= 0) return amountMinor;
    return amountMinor * rate ~/ 1000000;
  }

  /// مؤشرات اللوحة (KPIs) — لقطة آمنة محمية بtry/catch لا تُسقط اللوحة:
  /// مبيعات اليوم والأرباح وعدد الفواتير وأصناف تحت حد الطلب.
  ({int salesMinor, int profitMinor, int invoicesCount, int lowStockCount})
      get dashboardKpis {
    try {
      final today = DateTime.now().toUtc();
      var salesMinor = 0;
      var profitMinor = 0;
      var invoicesCount = 0;
      for (final inv in invoices) {
        if (inv.status == SalesInvoiceStatus.voided) continue;
        final d = inv.createdAt.toUtc();
        if (d.year != today.year || d.month != today.month || d.day != today.day) {
          continue;
        }
        invoicesCount++;
        for (final line in inv.lines) {
          final lineBase = _toBaseSyp(line.lineTotalMinor, inv.currencyCode);
          final costBase =
              _toBaseSyp(line.costSnapshotMinor * line.qty, inv.currencyCode);
          salesMinor += lineBase;
          profitMinor += lineBase - costBase;
        }
      }
      final lowStockCount =
          items.where((i) => i.minQty > 0 && i.qty < i.minQty).length;
      return (
        salesMinor: salesMinor,
        profitMinor: profitMinor,
        invoicesCount: invoicesCount,
        lowStockCount: lowStockCount,
      );
    } catch (_) {
      return (salesMinor: 0, profitMinor: 0, invoicesCount: 0, lowStockCount: 0);
    }
  }

  /// هل يرى الدور الحالي هذا القسم في الواجهة؟ — حجب البطاقات والشاشات
  /// وفق مصفوفة RBAC في governance (والرفض النهائي في طبقة الخدمة دائماً):
  /// المدير والمحاسب يروان كل شيء، والكاشير سطح بيع حصراً، وأمين المخزن
  /// مخزون ومشتريات حصراً، ودور الموارد البشرية شاشته وتقارير فقط.
  bool canSee(AppSection section) => switch (session.role) {
        Role.manager => true,
        Role.accountant => true,
        Role.cashier => switch (section) {
            // سطح الكاشير الحقيقي: الرئيسية + نقطة البيع + الفواتير حصراً —
            // لا إعدادات ولا حوكمة ولا موارد بشرية ولا تقارير مالية.
            AppSection.dashboard ||
            AppSection.pos ||
            AppSection.invoices => true,
            _ => false,
          },
        Role.warehouseKeeper => switch (section) {
            AppSection.dashboard ||
            AppSection.purchases ||
            AppSection.transfers ||
            AppSection.items ||
            AppSection.settings => true,
            _ => false,
          },
        Role.hr => switch (section) {
            AppSection.dashboard ||
            AppSection.hr ||
            AppSection.reports ||
            AppSection.invoices ||
            AppSection.settings => true,
            _ => false,
          },
      };

  /// بذر أول تشغيل — على متجر فارغ حصراً، ولا يكرر متجراً قديماً أبداً.
  ///
  /// **بلا غلاف db.run خارجي** (علاج التعليق): الخدمات داخل البذرة
  /// (cash.createRegister / inventory.receive / transfers.registerBarcode)
  /// تفتح معاملاتها الذرّية الخاصة عبر db.run داخلياً — والغلاف الخارجي
  /// كان يصنع معاملة متداخلة تتراكم لقطاتها الكاملة وتُثقل مسار الإقلاع.
  /// البذر هنا ينادي الخدمات مباشرة فكل عملية معاملة واحدة مستقلة كاملة.
  ///
  /// دلالة «الترحيل من متجر سابق»: متجر يحمل بيانات سابقة (صناديق/أصناف/
  /// باركود/سعر صرف) يُترك كما هو حرفياً — لا استبدال ولا تكرار ولا كتابة
  /// فوق قيمه، فتحفظ أرصدته القديمة كما قُيّدت. الفحص لكل عنصر على حدة
  /// مع كشف ما أُنشئ فعلاً في [firstRunSeedCreated] لبطاقة أول تشغيل.
  void _seedFirstRun() {
    final at = DateTime.now().toUtc();
    var created = false;
    final store = db;

    // الفرع الرئيسي (branchId: 1) وصندوقا العملة الأساسية: ل.س والدولار.
    if (!store.cashRegisters.containsKey('R-SYP')) {
      cash.createRegister(
        session: session,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 500000000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      created = true;
    }
    if (!store.cashRegisters.containsKey('R-USD')) {
      cash.createRegister(
        session: session,
        id: 'R-USD',
        name: 'صندوق الدولار',
        currencyCode: 'USD',
        openingBalanceMinor: 15000,
        branchId: 1,
        warehouseId: 1,
        at: at,
      );
      created = true;
    }
    // سعر صرف افتراضي فقط إن غاب عن المتجر القديم — لا كتابة فوقه.
    if (!store.fxRates.containsKey('USD:SYP')) {
      cash.setExchangeRate(
        session: session,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 14500000000,
        at: at,
      );
      created = true;
    }
    // أصناف البذرة — لا تُلمس إن وُجدت في المتجر القديم.
    if (!store.items.containsKey('IT-1')) {
      inventory.receive(
        itemId: 'IT-1',
        qty: 100,
        unitCostMinor: 900,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: session.userId,
        at: at,
        docRef: 'seed-1',
      );
      created = true;
    }
    if (!store.items.containsKey('IT-2')) {
      inventory.receive(
        itemId: 'IT-2',
        qty: 80,
        unitCostMinor: 500,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: session.userId,
        at: at,
        docRef: 'seed-2',
      );
      created = true;
    }
    if (!store.itemBarcodes.containsKey('BC-100')) {
      transfers.registerBarcode(
        session: session,
        barcode: 'BC-100',
        itemId: 'IT-1',
        at: at,
      );
      created = true;
    }

    firstRunSeedCreated = created;
  }
}

/// تحليل المبالغ من حقول الإدخال — نص بحت إلى وحدة مصغرة، بلا double إطلاقاً.
class MoneyInput {
  MoneyInput._();

  /// «150» → 15000، «150.5» → 15050، «150.25» → 15025.
  /// يعيد null للنص الفارغ ويرمي ArgumentError لدقة تتجاوز منزلتين.
  static int? parseToMinor(String text) {
    final t = text.trim().replaceAll(',', '').replaceAll('٫', '.');
    if (t.isEmpty) return null;
    final dot = t.indexOf('.');
    if (dot == -1) {
      if (!_isDigits(t)) throw ArgumentError('مبلغ غير صالح («$t») — أرقام فقط');
      return int.parse(t) * 100;
    }
    final whole = t.substring(0, dot);
    final frac = t.substring(dot + 1);
    if (frac.length > 2) {
      throw ArgumentError('أقصى دقة منزلتان عشريتان («$t») — القاعدة 1');
    }
    if (!_isDigits(whole) || !_isDigits(frac)) {
      throw ArgumentError('مبلغ غير صالح («$t») — أرقام فقط');
    }
    return int.parse(whole.isEmpty ? '0' : whole) * 100 + int.parse(frac.padRight(2, '0'));
  }

  /// تنسيق للعرض: 15025 → «150.25».
  static String format(int minor) =>
      '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}';

  static bool _isDigits(String s) => s.isNotEmpty && RegExp(r'^\d+$').hasMatch(s);
}
