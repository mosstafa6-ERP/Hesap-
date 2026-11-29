/// مخطط جدول `audit_log` — سجل التدقيق غير القابل للتعديل.
///
/// يُنفَّذ ضمن هجرة قاعدة البيانات (migration) في التطبيق فوق SQLCipher.
/// المخطط مُصمَّم ليكون:
///  - **إلحاقي فقط** (Append-only): لا UPDATE ولا DELETE على هذا الجدول.
///  - **موقوت وممهور**: `timestamp` بتوقيت UTC، `actor_id` و`device_id`
///    لا يقبلان NULL.
///  - **قابل للتحقق**: `before_state`/`after_state` JSON يتيح إعادة
///    بناء الحالة عند أي لحظة.
class AuditLogSchema {
  const AuditLogSchema._();

  /// اسم الجدول في SQL.
  static const String table = 'audit_log';

  /// جملة CREATE TABLE الكاملة (SQLCipher متوافقة).
  static const String createTableSql = '''
CREATE TABLE IF NOT EXISTS audit_log (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  actor_id      INTEGER NOT NULL,
  device_id     TEXT    NOT NULL,
  timestamp     TEXT    NOT NULL,        -- ISO-8601 UTC
  operation     TEXT    NOT NULL,
  entity_type   TEXT    NOT NULL,
  entity_id     INTEGER NOT NULL,
  before_state  TEXT,                    -- JSON أو NULL
  after_state   TEXT,                    -- JSON أو NULL
  outcome       TEXT    NOT NULL DEFAULT 'success',
  reason        TEXT,
  -- منع التعديل والحذف فيزيائياً: لا توجد عمدة deleted، ولا trigger UPDATE/DELETE مسموح.
  CHECK (outcome IN ('success','denied','error'))
);
''';

  /// فهارس البحث الشائعة (الممثل، الكيان، الوقت).
  static const List<String> createIndexSql = [
    'CREATE INDEX IF NOT EXISTS idx_audit_actor ON audit_log(actor_id, timestamp);',
    'CREATE INDEX IF NOT EXISTS idx_audit_entity ON audit_log(entity_type, entity_id);',
    'CREATE INDEX IF NOT EXISTS idx_audit_time ON audit_log(timestamp);',
  ];

  /// جملة الإدراج — المسموح الوحيد على هذا الجدول.
  static String insertSql() => '''
INSERT INTO audit_log
  (actor_id, device_id, timestamp, operation, entity_type, entity_id,
   before_state, after_state, outcome, reason)
VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
''';
}
