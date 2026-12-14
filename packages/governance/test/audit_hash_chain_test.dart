// سجل التدقيق بسلسلة الهاش — القاعدة 8 (تكميل T1).
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  AuditRow row(AuditLog log, String action, String docRef,
          {Map<String, Object?> payload = const {}}) =>
      log.append(
        actor: 'agent',
        action: action,
        docType: 'test',
        docRef: docRef,
        payload: payload,
        at: DateTime.utc(2026, 12, 6, 10),
      );

  test('سلسلة سليمة تتحقق', () {
    final log = AuditLog();
    row(log, 'shift-1-open', 'shift-1');
    row(log, 'inv-1-pos', 'inv-1');
    row(log, 'shift-1-z', 'shift-1');
    expect(log.length, 3);
    expect(log.verify(), isTrue);
    expect(AuditHashChain.verifyRows(log.rows), isTrue);
  });

  test('تعديل أي صف يكسر السلسلة ويكشفه التحقق (هجوم موثق)', () {
    final log = AuditLog();
    row(log, 'op-1', 'doc-1');
    row(log, 'op-2', 'doc-2');
    expect(log.verify(), isTrue);

    // تعديل عدائي على payload صف مرحَّل — الهاش المحفوظ لن يطابق بعد الآن.
    final rows = log.rows.toList();
    final tampered = AuditRow(
      seq: rows[1].seq,
      at: rows[1].at,
      actor: rows[1].actor,
      action: rows[1].action,
      docType: rows[1].docType,
      docRef: rows[1].docRef,
      payload: {...rows[1].payload, 'amountMinor': 999999},
      prevHash: rows[1].prevHash,
      rowHash: rows[1].rowHash,
    );
    expect(AuditHashChain.verifyRows([rows[0], tampered]), isFalse);
  });

  test('قطع الربط بالسابق يكشف', () {
    final log = AuditLog();
    row(log, 'op-1', 'doc-1');
    row(log, 'op-2', 'doc-2');
    final rows = log.rows.toList();
    final broken = AuditRow(
      seq: 2,
      at: rows[1].at,
      actor: rows[1].actor,
      action: rows[1].action,
      docType: rows[1].docType,
      docRef: rows[1].docRef,
      payload: rows[1].payload,
      prevHash: ' forged',
      rowHash: rows[1].rowHash,
    );
    expect(AuditHashChain.verifyRows([rows[0], broken]), isFalse);
  });

  test('الترتيب غير المتسلسل يكشف', () {
    final log = AuditLog();
    row(log, 'op-1', 'doc-1');
    row(log, 'op-2', 'doc-2');
    final rows = log.rows.toList();
    expect(AuditHashChain.verifyRows([rows[1]]), isFalse); // يبدأ بـ seq=2
  });
}
