/// سجل تدقيق إلحاقي بسلسلة هاش — القاعدة 8 من الميثاق (تكميل T1).
///
/// كل صف يحسب هاشه داخل المعاملة نفسها اعتماداً على هاش الصف السابق،
/// والتحقق عبر [AuditHashChain.verifyRows]. أي تعديل على صف مرحَّل يكسر
/// السلسلة ويكشفه التحقق. المستند المرحَّل يُعكس بقيد عكسي ولا يُعدل.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// صف واحد في سجل التدقيق — غير قابل للتعديل بعد الإنشاء.
class AuditRow {
  final int seq;
  final DateTime at;
  final String actor;
  final String action;
  final String docType;
  final String docRef;
  final Map<String, Object?> payload;
  final String prevHash;
  final String rowHash;

  const AuditRow({
    required this.seq,
    required this.at,
    required this.actor,
    required this.action,
    required this.docType,
    required this.docRef,
    required this.payload,
    required this.prevHash,
    required this.rowHash,
  });
}

/// حساب وتحقق سلسلة الهاش الإلحاقية.
class AuditHashChain {
  static const String genesisHash = 'GENESIS';

  AuditHashChain._();

  /// الهاش الكانوني لصف: يُحسب من كل حقول الصف + هاش الصف السابق.
  static String rowHashOf({
    required int seq,
    required DateTime at,
    required String actor,
    required String action,
    required String docType,
    required String docRef,
    required Map<String, Object?> payload,
    required String prevHash,
  }) {
    final canonical = '$seq|${at.toIso8601String()}|$actor|$action|'
        '$docType|$docRef|${jsonEncode(payload)}|$prevHash';
    return sha256.convert(utf8.encode(canonical)).toString();
  }

  /// يتحقق من سلامة السلسلة كاملة: الترتيب، الربط بالسابق، وهاش كل صف.
  static bool verifyRows(List<AuditRow> rows) {
    var prev = genesisHash;
    var expectedSeq = 1;
    for (final r in rows) {
      if (r.seq != expectedSeq || r.prevHash != prev) {
        return false;
      }
      final expected = rowHashOf(
        seq: r.seq,
        at: r.at,
        actor: r.actor,
        action: r.action,
        docType: r.docType,
        docRef: r.docRef,
        payload: r.payload,
        prevHash: r.prevHash,
      );
      if (r.rowHash != expected) {
        return false;
      }
      prev = r.rowHash;
      expectedSeq++;
    }
    return true;
  }
}

/// سجل التدقيق — إلحاقي حصراً. تُستخدم داخل معاملات التطبيق بحيث يحسب
/// هاش كل صف داخل المعاملة، وفشل المعاملة يزيل صفوفها (لا سطر تدقيق
/// لعملية فشلت — سلوك موثق في فحوص Block D).
class AuditLog {
  final List<AuditRow> _rows = <AuditRow>[];

  List<AuditRow> get rows => List.unmodifiable(_rows);

  int get length => _rows.length;

  /// يلحق صفاً جديداً ويعيده. الهاش يُحسب هنا داخل المعاملة نفسها.
  AuditRow append({
    required String actor,
    required String action,
    required String docType,
    required String docRef,
    Map<String, Object?> payload = const {},
    DateTime? at,
  }) {
    final rowAt = at ?? DateTime.now().toUtc();
    final prev = _rows.isEmpty ? AuditHashChain.genesisHash : _rows.last.rowHash;
    final seq = _rows.length + 1;
    final hash = AuditHashChain.rowHashOf(
      seq: seq,
      at: rowAt,
      actor: actor,
      action: action,
      docType: docType,
      docRef: docRef,
      payload: payload,
      prevHash: prev,
    );
    final row = AuditRow(
      seq: seq,
      at: rowAt,
      actor: actor,
      action: action,
      docType: docType,
      docRef: docRef,
      payload: Map.unmodifiable(payload),
      prevHash: prev,
      rowHash: hash,
    );
    _rows.add(row);
    return row;
  }

  /// تتحقق من سلامة السلسلة كاملة.
  bool verify() => AuditHashChain.verifyRows(_rows);

  /// طول اللقطة لأجل استعادة rollback في معاملة فشلت — لا يُستخدم لحذف
  /// صفوف ملتزمة أبداً. ROLLBACK-RESTORE
  void truncateTo(int snapshotLength) {
    if (snapshotLength < 0 || snapshotLength > _rows.length) {
      throw ArgumentError('طول لقطة غير صالح');
    }
    if (snapshotLength == _rows.length) return;
    _rows.removeRange(snapshotLength, _rows.length); // ROLLBACK-RESTORE
  }
}
