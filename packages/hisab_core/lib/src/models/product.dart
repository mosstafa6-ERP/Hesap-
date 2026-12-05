import 'package:governance/governance.dart';

/// صنف في المخزون — الحذف منطقي فقط ([SoftDeletable]).
///
/// [priceMinor]: سعر البيع بوحدات صغرى صحيحة (ممنوع double).
/// [costMinor]: التكلفة بوحدات صغرى — تُستخدم في حساب الأرباح ولا تُعرض
/// لأمين المخزن أو الكاشير.
class Product implements SoftDeletable {
  const Product({
    required this.id,
    required this.name,
    required this.priceMinor,
    required this.costMinor,
    required this.stockQty,
    this.deleted = false,
    this.deleteReason,
  });

  final int id;
  final String name;
  final int priceMinor;
  final int costMinor;

  /// الكمية المتاحة في المخزون.
  final int stockQty;

  @override
  final bool deleted;

  @override
  final String? deleteReason;

  /// نسخة محذوفة منطقياً — لا حذف فيزيائي أبداً.
  @override
  Product markDeleted(String reason) => Product(
        id: id,
        name: name,
        priceMinor: priceMinor,
        costMinor: costMinor,
        stockQty: stockQty,
        deleted: true,
        deleteReason: reason,
      );

  /// نسخة بكمية مخزون جديدة (بعد البيع أو الجرد).
  Product withStock(int newQty) => Product(
        id: id,
        name: name,
        priceMinor: priceMinor,
        costMinor: costMinor,
        stockQty: newQty,
        deleted: deleted,
        deleteReason: deleteReason,
      );

  /// نسخة بتكلفة وحدة جديدة — بعد ترحيل شراء وفق سياسة المتوسط المرجح
  /// المتحرك ([CostPolicy] — قرار T5 الموثق).
  Product withCost(int newCost) => Product(
        id: id,
        name: name,
        priceMinor: priceMinor,
        costMinor: newCost,
        stockQty: stockQty,
        deleted: deleted,
        deleteReason: deleteReason,
      );

  /// نسخة بكمية وتكلفة معاً — ترحيل الشراء يُحدّثهما ذرياً في نفس
  /// المعاملة (قرار T5: الكمية والتكلفة تتغيّران معاً ولا بينهما فجوة).
  Product withStockAndCost(int newQty, int newCost) => Product(
        id: id,
        name: name,
        priceMinor: priceMinor,
        costMinor: newCost,
        stockQty: newQty,
        deleted: deleted,
        deleteReason: deleteReason,
      );

  @override
  String toString() =>
      'Product#$id $name price=$priceMinor cost=$costMinor stock=$stockQty'
      '${deleted ? " [محذوف: $deleteReason]" : ""}';
}
