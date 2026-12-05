import 'package:governance/governance.dart';

import '../models/inventory_movement.dart';
import '../models/invoice.dart';
import '../models/payment.dart';
import '../models/product.dart';
import '../models/stocktake.dart';

/// معاملة تطبيقية — تجمع عمليات البيانات المدوّنة + واجهة SQL الموروثة
/// من [Transaction] (للكتابة إلى audit_log عبر [AuditLog] داخل نفس
/// المعاملة).
///
/// **العقد**: كل عمليات هذه المعاملة تلتزم معاً أو تُلغى معاً — لذلك
/// الخدمات تُجري كل الفحوصات أولاً ثم الكتابات ثم [AuditLog.record]،
/// وإن رُمي استثناء في أي نقطة تُلغى المعاملة كلها (لا كتابة جزئية).
///
/// **إلحاقية المخزون (قرار T5)**: واجهات حركات المخزون وقيود الجرد
/// إلحاقية حصراً — لا توجد أصلاً واجهة تحديث أو حذف، فالتصحيح دائماً
/// بسجل جديد موثق بمستند.
abstract class AppTransaction implements Transaction {
  // ── الأصناف ──
  Future<Product?> getProduct(int productId);
  Future<void> saveProduct(Product product);
  Future<List<Product>> listProducts();

  // ── الفواتير ──
  Future<int> nextInvoiceId();
  Future<Invoice?> getInvoice(int invoiceId);
  Future<void> saveInvoice(Invoice invoice);
  Future<List<Invoice>> listInvoices();

  // ── السدادات ──
  Future<int> nextPaymentId();
  Future<void> savePayment(Payment payment);
  Future<List<Payment>> paymentsFor(int invoiceId);

  // ── الفترات المالية ──
  Future<List<FiscalPeriod>> fiscalPeriods();
  Future<void> saveFiscalPeriod(FiscalPeriod period);

  // ── الإعدادات ──
  Future<int?> approvalThresholdMinor(String currencyCode);
  Future<void> saveApprovalThreshold(String currencyCode, int thresholdMinor);

  // ── مستندات الاعتماد (Maker-Checker) ──
  Future<void> saveApprovalDoc(PendingApproval doc);
  Future<PendingApproval?> approvalDoc(String id);
  Future<List<PendingApproval>> pendingApprovals();

  // ── حركات المخزون — إلحاقية حصراً (قرار T5) ──
  /// يصدر تسلسلاً إلحاقياً جديداً للحركة التالية.
  Future<int> nextMovementSeq();

  /// يُلحق حركة مخزون جديدة — لا تحديث ولا حذف أبداً.
  Future<void> appendInventoryMovement(InventoryMovement movement);

  /// حركات صنف معين (للتدقيق والتسويات).
  Future<List<InventoryMovement>> movementsForProduct(int productId);

  // ── قيود الجرد — إلحاقية حصراً (قرار T5) ──
  /// يُلحق قيد جرد متوازناً (الزيادات أو النقص) — لا تحديث ولا حذف.
  Future<void> appendStocktakeEntry(StocktakeEntry entry);

  /// كل قيود الجرد المُلحقة (للتقارير والتسويات).
  Future<List<StocktakeEntry>> listStocktakeEntries();
}

/// مزوّد معاملات تطبيقية — التنفيذ الفعلي فوق sqflite/SQLCipher في التطبيق،
/// وتنفيذ في الذاكرة للاختبار ([InMemoryDb]).
abstract class AppTransactionProvider {
  Future<T> transaction<T>(Future<T> Function(AppTransaction txn) action);
}
