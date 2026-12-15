/// حالة التطبيق — الجسر بين واجهة Flutter ونواة حساب+ الوظيفية.
///
/// كل عملية مالية تمر عبر [runOp] الذي ينفذها داخل معاملة ذرّية واحدة
/// (InMemoryDb.run): فشل أي خطوة يتراجع بكل شيء ولا يترك أثراً، ورسالة
/// الرفض تعود من طبقة الخدمة لا من الشاشة (البند 9 من Block D).
library;

import 'package:flutter/foundation.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

/// أقسام القائمة الجانبية الديناميكية — تتوسع بكل شاشة جديدة.
enum AppSection {
  dashboard,
  pos,
  cashRegisters,
  purchases,
  transfers,
  aiAgent;

  String get titleAr => switch (this) {
        AppSection.dashboard => 'لوحة القيادة 2026',
        AppSection.pos => 'نقطة البيع',
        AppSection.cashRegisters => 'الصناديق والعملات',
        AppSection.purchases => 'المشتريات والمخزون',
        AppSection.transfers => 'التحويلات والباركود',
        AppSection.aiAgent => 'الوكيل الذكي',
      };

  String get iconChar => switch (this) {
        AppSection.dashboard => '◈',
        AppSection.pos => '▣',
        AppSection.cashRegisters => '₭',
        AppSection.purchases => '⇄',
        AppSection.transfers => '⇉',
        AppSection.aiAgent => '✦',
      };
}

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

  late final CashRegisterService cash;
  late final InventoryService inventory;
  late final SalesService sales;
  late final PurchasesService purchases;
  late final WarehouseTransferService transfers;
  late final AiAgentService agent;

  /// الجلسة الحالية — قابلة للتبديل من القائمة الجانبية (عرض أدوار RBAC).
  ///
  /// الافتراضي «مدير» منذ لحظة الإنشاء — لا يمنع RbacGuard عرض اللوحة أبداً:
  /// الحواجز تُقيّم العمليات المالية فقط من طبقة الخدمة، والتنقل مفتوح.
  UserSession session;

  AppSection selectedSection = AppSection.dashboard;

  /// اكتملت التهيئة (الخدمات + البذرة) ويمكن رسم اللوحة.
  bool ready = false;

  /// فشل التهيئة — يظهر كرسالة عربية وزر إعادة محاولة بدل شاشة فارغة.
  Object? bootError;

  /// تتبع الجلسة داخل البذرة قبل اكتمالها — للسجل والتدقيق فقط.
  bool _initializing = false;

  AppState({Role initialRole = Role.manager})
      : session = UserSession(
          userId: 'مالك-النظام',
          role: initialRole,
          branchId: 1,
        ) {
    cash = CashRegisterService(db);
    inventory = InventoryService(db);
    sales = SalesService(db, inventory, cash);
    purchases = PurchasesService(db, inventory, cash);
    transfers = WarehouseTransferService(db, inventory);
    agent = AiAgentService(db, cash);
  }

  /// تهيئة التطبيق: بذرة البيانات الأولية داخل معاملة ذرّية.
  ///
  /// لا تُلقي أبداً: أي فشل يُسجّل في [bootError] وتظل الواجهة قادرة على
  /// الرسم (رسالة خطأ + إعادة محاولة). آمنة للاستدعاء المتكرر: التهيئة
  /// الناجحة تُتخطى، والفاشلة يعاد محاولتها عبر [retryBoot].
  Future<void> initialize() async {
    if (ready || _initializing) return;
    _initializing = true;
    bootError = null;
    notifyListeners();
    // إطارة غير متزامنة صغيرة تسمح برسم حالة التحميل قبل العمل الثقيل.
    await Future<void>.delayed(Duration.zero);
    try {
      _seedDemo();
      ready = true;
    } catch (error) {
      bootError = error;
    } finally {
      _initializing = false;
      notifyListeners();
    }
  }

  /// إعادة المحاولة بعد فشل تهيئة — يُظهر زرها شاشة الخطأ.
  Future<void> retryBoot() async {
    ready = false;
    bootError = null;
    notifyListeners();
    await initialize();
  }

  void selectSection(AppSection section) {
    selectedSection = section;
    notifyListeners();
  }

  void switchRole(Role role) {
    session = UserSession(
      userId: 'مالك-النظام',
      role: role,
      branchId: 1,
    );
    notifyListeners();
  }

  /// تنفيذ عملية داخل معاملة ذرّية — الفشل يعود رسالة دون أي أثر.
  ({bool ok, String message}) runOp(String name, String Function() body) {
    try {
      final message = db.run(name, (_) => body());
      notifyListeners();
      return (ok: true, message: message);
    } on PermissionDeniedException catch (e) {
      return (ok: false, message: e.toString());
    } on InsufficientCashException catch (e) {
      return (ok: false, message: e.toString());
    } on InsufficientStockException catch (e) {
      return (ok: false, message: e.toString());
    } on DoubleMoneyForbiddenException catch (e) {
      return (ok: false, message: e.toString());
    } on DeletedEntityException catch (e) {
      return (ok: false, message: e.toString());
    } on StateError catch (e) {
      return (ok: false, message: e.message);
    } on ArgumentError catch (e) {
      return (ok: false, message: e.message?.toString() ?? 'وسائط غير صالحة');
    }
  }

  /// أرصدة الصناديق النشطة — للوحة الرئيسية.
  List<CashRegisterState> get registers => cash.activeRegisters(branchId: 1);

  /// فواتير البيع للفرع.
  List<SalesInvoiceState> get invoices => sales.invoicesOfBranch(1);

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

  /// سندات الاستلام — للمطابقة الثلاثية على الشاشة (بطاقة T9).
  List<GoodsReceiptState> get goodsReceipts {
    final list = db.goodsReceipts.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// تحويلات المستودعات.
  List<WarehouseTransferState> get transferLog =>
      List.unmodifiable(db.warehouseTransfers.reversed);

  /// أصناف الفرع النشطة.
  List<ItemState> get items {
    final list = db.items.values.where((i) => !i.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// بيانات تجريبية أولية — تُعطى مرة واحدة عند الإقلاع داخل [initialize].
  ///
  /// أي فشل هنا لا يقتل التطبيق: يلتقطه [initialize] ويعرضه على الشاشة.
  void _seedDemo() {
    db.run('seed-demo', (db) {
      final at = DateTime.now().toUtc();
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
      cash.setExchangeRate(
        session: session,
        fromCurrency: 'USD',
        toCurrency: 'SYP',
        rateMicro: 14500000000,
        at: at,
      );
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
      transfers.registerBarcode(
        session: session,
        barcode: 'BC-100',
        itemId: 'IT-1',
        at: at,
      );
    });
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
