/// قاعدة البيانات الوهمية — جداول النظام بلقطات ذرّية مع rollback.
///
/// النمط الموثق من T5–T7: كل عملية مالية تمر عبر [run] فيتراجع كل شيء عند
/// الفشل (جداول، عدادات، وسجل التدقيق عبر truncateTo — ROLLBACK-RESTORE)،
/// ولا يُترك أثر لعملية فشلت. الجداول تتوسع لكل بطاقة.
library;

import 'package:governance/governance.dart';

import 'app_transaction.dart';
import 'inventory_movement.dart';
import 'models/customer.dart';
import 'models/invoice.dart';
import 'models/sale_return.dart';

/// حالة صنف مخزني — غير قابلة للتعديل، تُستبدل بنسخة جديدة عند كل تحديث.
class ItemState {
  final String id;
  final String name;
  final int qty;
  final int costMinor;
  final String currency;
  final SoftDeleteState deletion;

  const ItemState({
    required this.id,
    required this.name,
    required this.qty,
    required this.costMinor,
    required this.currency,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  ItemState withStock({required int qty, required int costMinor}) => ItemState(
        id: id,
        name: name,
        qty: qty,
        costMinor: costMinor,
        currency: currency,
        deletion: deletion,
      );

  ItemState withDeletion(SoftDeleteState deletion) => ItemState(
        id: id,
        name: name,
        qty: qty,
        costMinor: costMinor,
        currency: currency,
        deletion: deletion,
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

  /// جدول قيود اليومية (إلحاقي) — المصدر الواحد للحقيقة المالية (د10).
  final List<JournalEntry> journalEntries = [];

  /// العدادات الذرّية (الترقيم القانوني، أرقام المستندات...).
  final Map<String, int> sequences = {};

  // ── جداول T8 (المبيعات والعملاء O2C) ──

  /// جدول العملاء: customerId → كيان (حذف منطقي — يبقى في الجدول دائماً).
  final Map<String, Customer> customers = {};

  /// جدول الفواتير (إلحاقي — الإلغاء المنطقي يبقي المستند ورقمه).
  final List<Invoice> invoices = [];

  /// جدول مرتجعات البيع (إلحاقي).
  final List<SaleReturn> saleReturns = [];

  int _txnCounter = 0;

  /// تنفيذ ذرّي: لقطة كاملة عند البدء وتراجع كامل عند الفشل —
  /// بلا جداول جزئية ولا سطر تدقيق متروك (سلوك Block D الموثق).
  T run<T>(String id, T Function(InMemoryDb db) body) {
    final itemsSnap = Map<String, ItemState>.of(items);
    final movementsSnap = List<InventoryMovement>.of(movements);
    final journalSnap = List<JournalEntry>.of(journalEntries);
    final seqSnap = Map<String, int>.of(sequences);
    final customersSnap = Map<String, Customer>.of(customers);
    final invoicesSnap = List<Invoice>.of(invoices);
    final returnsSnap = List<SaleReturn>.of(saleReturns);
    final auditLen = audit.length;
    final tx = AppTransaction('txn-${++_txnCounter}:$id');

    try {
      final result = body(this);
      tx.commit();
      return result;
    } catch (e) {
      // التراجع الكامل: سجل التدقيق أولاً ثم الجداول — لا أثر إطلاقاً.
      audit.truncateTo(auditLen);
      items
        ..clear()
        ..addAll(itemsSnap);
      movements
        ..clear()
        ..addAll(movementsSnap);
      journalEntries
        ..clear()
        ..addAll(journalSnap);
      sequences
        ..clear()
        ..addAll(seqSnap);
      customers
        ..clear()
        ..addAll(customersSnap);
      invoices
        ..clear()
        ..addAll(invoicesSnap);
      saleReturns
        ..clear()
        ..addAll(returnsSnap);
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
