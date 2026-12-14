/// معاملة التطبيق — ذرّية كل عملية مالية (قاعدة بروتوكول العمل 4).
///
/// كل عملية تُنفذ داخل معاملة واحدة بلقطة/rollback: فشل أي خطوة يتراجع بكل
/// شيء ولا يترك سطر تدقيق (سلوك موثق في فحوص Block D). المصدر: `in_memory_db.run`.
library;

/// مقبض معاملة ذرّية — تُدار من [InMemoryDb.run] ولا تُستخدم مباشرة.
class AppTransaction {
  final String id;
  bool _committed = false;
  bool _rolledBack = false;

  AppTransaction(this.id);

  bool get isCommitted => _committed;
  bool get isRolledBack => _rolledBack;

  void commit() {
    if (_rolledBack) throw StateError('معاملة تم التراجع عنها لا تُلتزم ($id)');
    _committed = true;
  }

  void markRolledBack() => _rolledBack = true;
}

/// تُرمى عند استخدام معاملة بعد إغلاقها.
class TransactionClosedException implements Exception {
  final String id;
  TransactionClosedException(this.id);

  @override
  String toString() => 'TransactionClosedException: المعاملة «$id» مغلقة';
}
