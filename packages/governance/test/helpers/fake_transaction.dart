import 'package:governance/src/audit/transaction.dart';

/// معاملة وهمية في الذاكرة للاختبار — تحاكي sqflite دون اعتماد Flutter.
///
/// تُسجّل كل جمل execute/query في قوائم قابلة للفحص. تدعم جدول audit_log
/// مبسّطاً لإرجاع معرّفات متزايدة.
class FakeTransaction implements Transaction {
  FakeTransaction();

  final List<ExecCall> executed = [];
  final List<QueryCall> queried = [];
  int _auditId = 0;
  final List<Map<String, Object?>> _auditRows = [];

  @override
  bool isOpen = true;

  @override
  Future<int> execute(String sql, [List<Object?> args = const []]) async {
    executed.add(ExecCall(sql, List.of(args)));
    final upper = sql.trimLeft().toUpperCase();
    if (upper.startsWith('INSERT INTO AUDIT_LOG')) {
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
      return 1;
    }
    return 1;
  }

  @override
  Future<List<Map<String, Object?>>> query(
    String sql, [
    List<Object?> args = const [],
  ]) async {
    queried.add(QueryCall(sql, List.of(args)));
    final upper = sql.trimLeft().toUpperCase();
    if (upper.contains('FROM AUDIT_LOG')) {
      return List.of(_auditRows.reversed);
    }
    return const [];
  }

  /// عدد سطور التدقيق المُسجَّلة.
  int get auditCount => _auditRows.length;

  /// آخر سطر تدقيق (أو null).
  Map<String, Object?>? get lastAuditRow =>
      _auditRows.isEmpty ? null : _auditRows.last;
}

class ExecCall {
  const ExecCall(this.sql, this.args);
  final String sql;
  final List<Object?> args;
}

class QueryCall {
  const QueryCall(this.sql, this.args);
  final String sql;
  final List<Object?> args;
}

/// مزوّد معاملات وهمي — يفتح معاملة وهمية ويسلّمها ثم يُغلقها.
class FakeTransactionProvider implements TransactionProvider {
  FakeTransactionProvider();

  @override
  Future<T> transaction<T>(
    Future<T> Function(Transaction txn) action,
  ) async {
    final txn = FakeTransaction()..isOpen = true;
    try {
      final result = await action(txn);
      txn.isOpen = false;
      return result;
    } catch (e) {
      txn.isOpen = false;
      rethrow;
    }
  }
}
