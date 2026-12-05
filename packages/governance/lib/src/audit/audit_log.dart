import 'audit_entry.dart';
import 'audit_log_schema.dart';
import 'transaction.dart';

/// **خدمة سجل التدقيق غير القابل للتعديل — ميثاق الحوكمة 2026.**
///
/// القاعدة العليا: كل عملية مالية (فاتورة، سداد، تسوية، تغيير إعدادات)
/// تُسجَّل في `audit_log` **داخل نفس الـ DB Transaction** التي عدّلت
/// البيانات. هذا يضمن أن سجل التدقيق والبيانات إما تلتزمان معاً أو
/// تُلغيان معاً — لا يمكن أن يُسجَّل تدقيق لعملية لم تحدث، ولا أن
/// تحدث عملية دون تدقيق.
///
/// **ممنوع الحذف الفيزيائي نهائياً** — الجدول إلحاقي فقط (Append-only).
/// الحذف المنطقي (Soft Delete) يُسجَّل كسطر جديد بـ `after_state=null`
/// و`reason` يوضّح السبب.
class AuditLog {
  const AuditLog._();

  /// يسجّل عملية **نجحت** (أو على وشك الالتزام) ضمن المعاملة الحالية.
  ///
  /// [txn]: المعاملة المفتوحة حالياً — يُستدعى داخل `provider.transaction(...)`.
  /// [actorId]: معرّف المستخدم المنفّذ.
  /// [deviceId]: بصمة الجهاز.
  /// [operation]: اسم العملية (مثل `createInvoice`).
  /// [entityType]/[entityId]: الكيان المتأثر.
  /// [beforeState]/[afterState]: JSON نصاً (الحالة قبل/بعد).
  ///
  /// يُرجع معرّف سطر التدقيق المُدرج.
  static Future<int> record({
    required Transaction txn,
    required int actorId,
    required String deviceId,
    required String operation,
    required String entityType,
    required int entityId,
    String? beforeState,
    String? afterState,
    AuditOutcome outcome = AuditOutcome.success,
    String? reason,
  }) async {
    final ts = DateTime.now().toUtc();
    final rows = await txn.execute(
      AuditLogSchema.insertSql(),
      [
        actorId,
        deviceId,
        ts.toIso8601String(),
        operation,
        entityType,
        entityId,
        beforeState,
        afterState,
        outcome.name,
        reason,
      ],
    );
    // sqflite.execute يُرجع affected rows؛ المعرّف يُجلب منخلال query لاحق.
    // نُرجع rows كإشارة أن السطر أُدرج (1 = نجاح).
    return rows;
  }

  /// يسجّل **محاولة اختراق رُفضت** — يُستدعى في catch block لـ
  /// [AccessDeniedException] أو [ClosedPeriodException] أو
  /// [NegativeAmountException] وغيرها. يُسجَّل الأثر بـ outcome=denied
  /// حتى يُراجَع لاحقاً في تقرير أمني.
  static Future<void> recordDenied({
    required Transaction txn,
    required int actorId,
    required String deviceId,
    required String operation,
    required String entityType,
    int entityId = 0,
    String? reason,
  }) async {
    await record(
      txn: txn,
      actorId: actorId,
      deviceId: deviceId,
      operation: operation,
      entityType: entityType,
      entityId: entityId,
      outcome: AuditOutcome.denied,
      reason: reason,
    );
  }

  /// يقرأ آخر N سجل تدقيق لمراجعة المدير. للقراءة فقط — لا يُعدّل.
  ///
  /// الترشيح حسب `actorId`/`entityType` يتم في Dart فوق النتائج، ليبقى
  /// التنفيذ خالصَ Dart وقابلاً للاختبار بلا محرك SQL حقيقي. في تطبيق
  /// sqflite قد يُمرَّر الترشيح إلى SQL لأداء أفضل — لكن النتيجة متطابقة.
  static Future<List<AuditEntry>> recent({
    required Transaction txn,
    int limit = 100,
    int? actorId,
    String? entityType,
  }) async {
    final rows = await txn.query(
      'SELECT * FROM audit_log ORDER BY id DESC;',
      const [],
    );
    var entries = rows.map(_rowToEntry).toList(growable: false);
    if (actorId != null) {
      entries = entries.where((e) => e.actorId == actorId).toList();
    }
    if (entityType != null) {
      entries = entries.where((e) => e.entityType == entityType).toList();
    }
    if (entries.length > limit) {
      entries = entries.sublist(0, limit);
    }
    return entries;
  }

  static AuditEntry _rowToEntry(Map<String, Object?> row) {
    return AuditEntry(
      id: row['id'] as int,
      actorId: row['actor_id'] as int,
      deviceId: row['device_id'] as String,
      timestamp: DateTime.parse(row['timestamp'] as String),
      operation: row['operation'] as String,
      entityType: row['entity_type'] as String,
      entityId: row['entity_id'] as int,
      beforeState: row['before_state'] as String?,
      afterState: row['after_state'] as String?,
      outcome: AuditOutcome.values.byName(row['outcome'] as String),
      reason: row['reason'] as String?,
    );
  }
}
