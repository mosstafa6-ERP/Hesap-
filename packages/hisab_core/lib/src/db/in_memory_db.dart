import 'package:governance/governance.dart';

import '../models/inventory_movement.dart';
import '../models/invoice.dart';
import '../models/payment.dart';
import '../models/product.dart';
import '../models/stocktake.dart';
import 'app_transaction.dart';

/// قاعدة بيانات في الذاكرة للاختبارات — تحاكي العقد الذرّي:
/// إن رُمي استثناء داخل المعاملة تُستعاد لقطة الحالة (rollback) فلا
/// تبقى كتابة جزئية، ولا سطر تدقيق لعملية فاشلة.
class InMemoryDb implements AppTransactionProvider {
  final Map<int, Product> _products = {};
  final Map<int, Invoice> _invoices = {};
  final List<Payment> _payments = [];
  final List<FiscalPeriod> _periods = [];
  final Map<String, int> _thresholds = {};
  final Map<String, PendingApproval> _approvals = {};
  // حركات المخزون وقيود الجرد — إلحاقية حصراً (قرار T5).
  final List<InventoryMovement> _movements = [];
  final List<StocktakeEntry> _stocktakeEntries = [];
  final List<Map<String, Object?>> _auditRows = [];

  int _invoiceSeq = 0;
  int _paymentSeq = 0;
  int _movementSeq = 0;
  int _auditId = 0;

  /// بذر بيانات قبل الاختبار.
  void seedProduct(Product p) => _products[p.id] = p;
  void seedPeriod(FiscalPeriod p) => _periods.add(p);
  void seedThreshold(String currency, int minor) =>
      _thresholds[currency] = minor;

  /// عدد سطور التدقيق الكلي — للتحقق من التسجيل.
  int get auditCount => _auditRows.length;

  @override
  Future<T> transaction<T>(
    Future<T> Function(AppTransaction txn) action,
  ) async {
    // لقطة الحالة للاستعادة عند الفشل (rollback ذرّي).
    final productsSnapshot = Map<int, Product>.of(_products);
    final invoicesSnapshot = Map<int, Invoice>.of(_invoices);
    final paymentsSnapshot = List<Payment>.of(_payments);
    final periodsSnapshot = List<FiscalPeriod>.of(_periods);
    final thresholdsSnapshot = Map<String, int>.of(_thresholds);
    final approvalsSnapshot = Map<String, PendingApproval>.of(_approvals);
    final movementsSnapshot = List<InventoryMovement>.of(_movements);
    final stocktakeEntriesSnapshot =
        List<StocktakeEntry>.of(_stocktakeEntries);
    final auditCountSnapshot = _auditRows.length;
    final auditIdSnapshot = _auditId;
    final invoiceSeqSnapshot = _invoiceSeq;
    final paymentSeqSnapshot = _paymentSeq;
    final movementSeqSnapshot = _movementSeq;

    final txn = _InMemoryTxn(this);
    try {
      final result = await action(txn);
      return result;
    } catch (_) {
      // استعادة الحالة — لا كتابة جزئية ولا تدقيق لعملية فاشلة.
      _products
        ..clear()
        ..addAll(productsSnapshot);
      _invoices
        ..clear()
        ..addAll(invoicesSnapshot);
      _payments
        ..clear()
        ..addAll(paymentsSnapshot);
      _periods
        ..clear()
        ..addAll(periodsSnapshot);
      _thresholds
        ..clear()
        ..addAll(thresholdsSnapshot);
      _approvals
        ..clear()
        ..addAll(approvalsSnapshot);
      _movements
        ..clear()
        ..addAll(movementsSnapshot);
      _stocktakeEntries
        ..clear()
        ..addAll(stocktakeEntriesSnapshot);
      if (_auditRows.length > auditCountSnapshot) {
        _auditRows.removeRange(auditCountSnapshot, _auditRows.length);
      }
      _auditId = auditIdSnapshot;
      _invoiceSeq = invoiceSeqSnapshot;
      _paymentSeq = paymentSeqSnapshot;
      _movementSeq = movementSeqSnapshot;
      rethrow;
    }
  }

  /// إدراج سطر تدقيق (يُستدعى من [AuditLog] عبر execute).
  void insertAuditRow(List<Object?> args) {
    _auditId += 1;
    _auditRows.add({
      'id': _auditId,
      'actor_id': args[0],
      'device_id': args[1],
      'timestamp': args[2],
      'operation': args[3],
      'entity_type': args[4],
      'entity_id': args[5],
      'before_state': args[6],
      'after_state': args[7],
      'outcome': args[8],
      'reason': args[9],
    });
  }

  /// آخر سطر تدقيق (أو null).
  Map<String, Object?>? get lastAuditRow =>
      _auditRows.isEmpty ? null : _auditRows.last;

  /// كل حركات المخزون (قراءة فقط) — للتدقيق في الاختبارات.
  List<InventoryMovement> get movements => List.unmodifiable(_movements);

  /// كل قيود الجرد (قراءة فقط) — للتدقيق في الاختبارات.
  List<StocktakeEntry> get stocktakeEntries =>
      List.unmodifiable(_stocktakeEntries);
}

class _InMemoryTxn implements AppTransaction {
  _InMemoryTxn(this._db);

  final InMemoryDb _db;

  // ── واجهة Transaction (SQL) — لتدقيق فقط عملياً ──

  @override
  bool get isOpen => true;

  @override
  Future<int> execute(String sql, [List<Object?> args = const []]) async {
    final upper = sql.trimLeft().toUpperCase();
    if (upper.startsWith('INSERT INTO AUDIT_LOG')) {
      _db.insertAuditRow(args);
      return 1;
    }
    return 1;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String sql, [
    List<Object?> args = const [],
  ]) async {
    final upper = sql.trimLeft().toUpperCase();
    if (upper.contains('FROM AUDIT_LOG')) {
      return List.of(_db._auditRows.reversed);
    }
    return const [];
  }

  // ── الأصناف ──

  @override
  Future<Product?> getProduct(int productId) async => _db._products[productId];

  @override
  Future<void> saveProduct(Product product) async {
    _db._products[product.id] = product;
  }

  @override
  Future<List<Product>> listProducts() async =>
      List.of(_db._products.values);

  // ── الفواتير ──

  @override
  Future<int> nextInvoiceId() async => ++_db._invoiceSeq;

  @override
  Future<Invoice?> getInvoice(int invoiceId) async => _db._invoices[invoiceId];

  @override
  Future<void> saveInvoice(Invoice invoice) async {
    _db._invoices[invoice.id] = invoice;
  }

  @override
  Future<List<Invoice>> listInvoices() async => List.of(_db._invoices.values);

  // ── السدادات ──

  @override
  Future<int> nextPaymentId() async => ++_db._paymentSeq;

  @override
  Future<void> savePayment(Payment payment) async {
    _db._payments.add(payment);
  }

  @override
  Future<List<Payment>> paymentsFor(int invoiceId) async => _db._payments
      .where((p) => p.invoiceId == invoiceId)
      .toList(growable: false);

  // ── الفترات ──

  @override
  Future<List<FiscalPeriod>> fiscalPeriods() async =>
      List.of(_db._periods);

  @override
  Future<void> saveFiscalPeriod(FiscalPeriod period) async {
    _db._periods.add(period);
  }

  // ── الإعدادات ──

  @override
  Future<int?> approvalThresholdMinor(String currencyCode) async =>
      _db._thresholds[currencyCode];

  @override
  Future<void> saveApprovalThreshold(String currencyCode, int threshold) async {
    _db._thresholds[currencyCode] = threshold;
  }

  // ── مستندات الاعتماد ──

  @override
  Future<void> saveApprovalDoc(PendingApproval doc) async {
    _db._approvals[doc.id] = doc;
  }

  @override
  Future<PendingApproval?> approvalDoc(String id) async => _db._approvals[id];

  @override
  Future<List<PendingApproval>> pendingApprovals() async => _db._approvals.values
      .where((d) => d.isPending)
      .toList(growable: false);

  // ── حركات المخزون — إلحاقية حصراً (قرار T5) ──

  @override
  Future<int> nextMovementSeq() async => ++_db._movementSeq;

  @override
  Future<void> appendInventoryMovement(InventoryMovement movement) async {
    _db._movements.add(movement);
  }

  @override
  Future<List<InventoryMovement>> movementsForProduct(int productId) async =>
      _db._movements.where((m) => m.productId == productId).toList();

  // ── قيود الجرد — إلحاقية حصراً (قرار T5) ──

  @override
  Future<void> appendStocktakeEntry(StocktakeEntry entry) async {
    _db._stocktakeEntries.add(entry);
  }

  @override
  Future<List<StocktakeEntry>> listStocktakeEntries() async =>
      List.unmodifiable(_db._stocktakeEntries);
}
