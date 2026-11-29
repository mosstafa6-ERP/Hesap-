import 'package:governance/governance.dart';
import 'package:test/test.dart';

import 'helpers/fake_transaction.dart';

void main() {
  late FakeTransaction txn;

  setUp(() {
    txn = FakeTransaction()..isOpen = true;
  });

  group('AuditLog.record', () {
    test('يُدرج سطراً واحداً في audit_log', () async {
      await AuditLog.record(
        txn: txn,
        actorId: 5,
        deviceId: 'device-A1',
        operation: 'createInvoice',
        entityType: 'invoice',
        entityId: 101,
        afterState: '{"total":1500}',
      );
      expect(txn.auditCount, 1);
      final row = txn.lastAuditRow!;
      expect(row['actor_id'], 5);
      expect(row['device_id'], 'device-A1');
      expect(row['operation'], 'createInvoice');
      expect(row['entity_type'], 'invoice');
      expect(row['entity_id'], 101);
      expect(row['outcome'], 'success');
    });

    test('الطابع الزمني ISO-8601 بتوقيت UTC', () async {
      await AuditLog.record(
        txn: txn,
        actorId: 1,
        deviceId: 'd',
        operation: 'op',
        entityType: 'e',
        entityId: 1,
      );
      final ts = txn.lastAuditRow!['timestamp'] as String;
      expect(ts.endsWith('Z'), isTrue, reason: 'يجب أن ينتهي بـ Z (UTC)');
      // قابل للتحليل كتاريخ.
      expect(() => DateTime.parse(ts), returnsNormally);
    });

    test('beforeState/afterState يُسجَّلان كما هما', () async {
      await AuditLog.record(
        txn: txn,
        actorId: 1,
        deviceId: 'd',
        operation: 'updateProduct',
        entityType: 'product',
        entityId: 9,
        beforeState: '{"price":100}',
        afterState: '{"price":120}',
      );
      expect(txn.lastAuditRow!['before_state'], '{"price":100}');
      expect(txn.lastAuditRow!['after_state'], '{"price":120}');
    });
  });

  group('AuditLog.recordDenied', () {
    test('يسجّل محاولة اختراق مرفوضة بـ outcome=denied', () async {
      await AuditLog.recordDenied(
        txn: txn,
        actorId: 7,
        deviceId: 'd',
        operation: 'viewProfits',
        entityType: 'finance',
        reason: 'كاشير حاول عرض الأرباح',
      );
      expect(txn.auditCount, 1);
      expect(txn.lastAuditRow!['outcome'], 'denied');
      expect(txn.lastAuditRow!['reason'], 'كاشير حاول عرض الأرباح');
    });
  });

  group('AuditLog.recent', () {
    test('يقرأ آخر السجلات بترتيب تنازلي', () async {
      for (var i = 1; i <= 3; i++) {
        await AuditLog.record(
          txn: txn,
          actorId: i,
          deviceId: 'd',
          operation: 'op$i',
          entityType: 'e',
          entityId: i,
        );
      }
      final entries = await AuditLog.recent(txn: txn, limit: 10);
      expect(entries.length, 3);
      // الأحدث أولاً (DESC).
      expect(entries.first.operation, 'op3');
      expect(entries.last.operation, 'op1');
    });

    test('يُرشّح حسب الممثل', () async {
      await AuditLog.record(
          txn: txn, actorId: 1, deviceId: 'd', operation: 'a', entityType: 'e', entityId: 1);
      await AuditLog.record(
          txn: txn, actorId: 2, deviceId: 'd', operation: 'b', entityType: 'e', entityId: 2);
      await AuditLog.record(
          txn: txn, actorId: 1, deviceId: 'd', operation: 'c', entityType: 'e', entityId: 3);
      final byActor =
          await AuditLog.recent(txn: txn, limit: 10, actorId: 1);
      expect(byActor.length, 2);
      expect(byActor.every((e) => e.actorId == 1), isTrue);
    });
  });
}
