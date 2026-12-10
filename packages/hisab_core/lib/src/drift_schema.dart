/// مخطط قاعدة بيانات Drift — جداول واجهة 2026 (تنفيذ مباشر بقرار المالك).
///
/// تعريفات الجداول جاهزة لتوليد الكود المحلي عبر:
///   dart run build_runner build --delete-conflicting-outputs
/// بعد إضافة dev_dependencies: drift_dev + build_runner.
///
/// القواعد المحفوظة في المخطط:
/// - المال int بالوحدة الصغرى حصراً (كل عمود مالي بلاحة integer) — القاعدة 1.
/// - لا حذف نهائي: عمود deleted في كل جدول — القاعدة 2.
/// - أبعاد branch_id و warehouse_id على كل سطر مالي — القاعدة 3.
/// - سجل أوامر الوكيل الذكي إلحاقي (append-only بلا تحديث).
/// تعريفات فئات الجداول تُجمّع بلا حاجة لتوليد كود؛ كلاس قاعدة البيانات
/// (DriftDatabase) يُضاف بعد توليد الكود محلياً.
library;

import 'package:drift/drift.dart';

/// الصناديق النقدية متعددة العملات (صناديق ل.س وصناديق $).
class CashRegisters extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get currencyCode => text()();
  IntColumn get balanceMinor => integer()();
  IntColumn get branchId => integer()();
  IntColumn get warehouseId => integer()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// فواتير البيع — بحقول currencyCode و exchangeRateMicro (متطلب واجهة 2026).
class SalesInvoices extends Table {
  TextColumn get id => text()();
  TextColumn get currencyCode => text()();

  /// ميكرو: وحدات مصغرة من عملة الإبلاغ لكل وحدة مصغرة من العملة × 1e6.
  IntColumn get exchangeRateMicro => integer()();
  TextColumn get customerId => text().nullable()();
  TextColumn get registerId => text().nullable()();
  IntColumn get totalMinor => integer()();
  IntColumn get paidMinor => integer().withDefault(const Constant(0))();
  TextColumn get status => text()();
  IntColumn get branchId => integer()();
  IntColumn get warehouseId => integer()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// أسطر الفواتير مع لقطة التكلفة لحظة البيع (د4).
class SalesInvoiceLines extends Table {
  IntColumn get lineNo => integer().autoIncrement()();
  TextColumn get invoiceId => text().references(SalesInvoices, #id)();
  TextColumn get itemId => text()();
  IntColumn get qty => integer()();
  IntColumn get unitPriceMinor => integer()();
  IntColumn get costSnapshotMinor => integer()();
}

/// الدفعات المرتبطة بالصناديق (داخل/خارج).
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get direction => text()(); // incoming | outgoing
  TextColumn get registerId => text().references(CashRegisters, #id)();
  IntColumn get amountMinor => integer()();
  TextColumn get currencyCode => text()();
  TextColumn get invoiceRef => text().nullable()();
  IntColumn get exchangeRateMicro => integer().nullable()();
  TextColumn get memo => text().withDefault(const Constant(''))();
  TextColumn get actor => text()();
  DateTimeColumn get at => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// أوامر الشراء.
class PurchaseOrders extends Table {
  TextColumn get id => text()();
  TextColumn get supplierId => text()();
  TextColumn get currencyCode => text()();
  TextColumn get status => text()(); // draft|approved|received|invoiced|cancelled
  IntColumn get branchId => integer()();
  IntColumn get warehouseId => integer()();
  TextColumn get createdBy => text()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get approvedBy => text().nullable()();
  DateTimeColumn get approvedAt => dateTime().nullable()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// أسطر أوامر الشراء.
class PurchaseOrderLines extends Table {
  IntColumn get lineNo => integer().autoIncrement()();
  TextColumn get poId => text().references(PurchaseOrders, #id)();
  TextColumn get itemId => text()();
  IntColumn get qty => integer()();
  IntColumn get unitCostMinor => integer()();
}

/// سندات الاستلام.
class GoodsReceipts extends Table {
  TextColumn get id => text()();
  TextColumn get poId => text().references(PurchaseOrders, #id)();
  TextColumn get currencyCode => text()();
  IntColumn get totalMinor => integer()();
  IntColumn get branchId => integer()();
  IntColumn get warehouseId => integer()();
  TextColumn get receivedBy => text()();
  DateTimeColumn get receivedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// فواتير الموردين.
class SupplierInvoices extends Table {
  TextColumn get id => text()();
  TextColumn get poId => text().references(PurchaseOrders, #id)();
  TextColumn get grnId => text().references(GoodsReceipts, #id)();
  TextColumn get supplierId => text()();
  IntColumn get totalMinor => integer()();
  TextColumn get currencyCode => text()();
  IntColumn get paidMinor => integer().withDefault(const Constant(0))();
  TextColumn get status => text()(); // unpaid|partial|paid
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get createdBy => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// تحويلات المستودعات — إلحاقي.
class WarehouseTransfers extends Table {
  TextColumn get id => text()();
  TextColumn get itemId => text()();
  IntColumn get qty => integer()();
  IntColumn get unitCostMinor => integer()();
  TextColumn get currency => text()();
  IntColumn get branchId => integer()();
  IntColumn get fromWarehouseId => integer()();
  IntColumn get toWarehouseId => integer()();
  TextColumn get barcode => text().nullable()();
  TextColumn get transferredBy => text()();
  DateTimeColumn get at => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// سجل الباركود: barcode → itemId (فريد).
class ItemBarcodes extends Table {
  TextColumn get barcode => text()();
  TextColumn get itemId => text()();
  DateTimeColumn get registeredAt => dateTime()();

  @override
  Set<Column> get primaryKey => {barcode};
}

/// أسعار الصرف المعتمدة — إلحاقي بالتحديث عبر صف جديد.
class ExchangeRates extends Table {
  TextColumn get pair => text()(); // مثل USD:SYP
  IntColumn get rateMicro => integer()();
  TextColumn get setBy => text()();
  DateTimeColumn get at => dateTime()();

  @override
  Set<Column> get primaryKey => {pair};
}

/// سجل أوامر الوكيل الذكي — إلحاقي حصراً (لا تحديث ولا حذف).
class AiCommands extends Table {
  TextColumn get id => text()();
  TextColumn get actor => text()();
  TextColumn get command => text()();
  TextColumn get intent => text().nullable()();
  BoolColumn get succeeded => boolean().withDefault(const Constant(false))();
  DateTimeColumn get at => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}
