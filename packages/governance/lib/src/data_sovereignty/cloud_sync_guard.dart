import 'consent_registry.dart';
import 'data_class.dart';
import 'record_schema.dart';
import 'sovereignty_exceptions.dart';

/// **بوابة المزامنة السحابية وسيادة البيانات — ميثاق الحوكمة 2026.**
///
/// القواعد العليا من `AGENT.md` قسم «سيادة البيانات»:
///  1. SQLite مشفّرة SQLCipher (مفتاح من PIN المستخدم أو Keystore، لا في الكود).
///  2. المزامنة السحابية اختيارية Opt-in.
///  3. لا إرسال بيانات حساسة دون موافقة صريحة قابلة للإبطال.
///  4. البيانات المقيدة (restricted) لا تُصدَّر مهما كانت الموافقة.
///
/// هذه البوابة تُستدعى قبل كل عملية تصدير/مزامنة. **لا تثق بالواجهة** —
/// التحقق يتم في طبقة المزامنة مركزياً.
///
/// مثال الاستخدام:
/// ```dart
/// final guard = CloudSyncGuard(
///   schemas: {Invoice: invoiceSchema, Customer: customerSchema},
///   consent: consentRegistry,
/// );
/// guard.assertExportable(Invoice, record); // يمرّ أو يرمي
/// guard.assertEncryptedAtRest(keySource: EncryptionKeySource.keystore);
/// ```
class CloudSyncGuard {
  CloudSyncGuard({
    required Map<String, RecordSchema> schemas,
    required ConsentRegistry consent,
  })  : _schemas = schemas,
        _consent = consent;

  final Map<String, RecordSchema> _schemas;
  final ConsentRegistry _consent;

  /// **يتحقق أن سجلاً ما قابل للتصدير وفق الموافقات الحالية.**
  ///
  /// [recordType]: اسم النوع (مطابق لـ [RecordSchema.typeName]).
  /// [record]: خريطة أسماء الحقول → قيمها (يفحص الحقول الموجودة فقط).
  ///
  /// تُرفض العملية بقاطع في الحالات:
  ///  - السجل يحوي حقلاً من فئة `restricted` → [RestrictedDataExportBlockedException].
  ///  - السجل يحوي حقلاً من فئة `sensitive` أو `internal` دون موافقة →
  ///    [MissingConsentException].
  void assertExportable(String recordType, Map<String, Object?> record) {
    final schema = _schemas[recordType];
    if (schema == null) {
      // سجل غير مُسجَّل في المخطط — لا نسمح بتصديره عمياءً.
      throw MissingConsentException(
        dataClass: 'غير مُصنَّف',
        recordType: recordType,
        fieldName: '(المخطط غير مسجَّل)',
      );
    }
    for (final field in schema.fields) {
      // الحقل غير موجود في السجل → لا داعي لفحصه.
      if (!record.containsKey(field.name)) continue;
      final cls = field.dataClass;

      if (cls.exportBlocked) {
        throw RestrictedDataExportBlockedException(
          recordType: recordType,
          fieldName: field.name,
        );
      }
      if (cls.requiresExplicitConsent && !_consent.isGranted(cls)) {
        throw MissingConsentException(
          dataClass: cls.labelAr,
          recordType: recordType,
          fieldName: field.name,
        );
      }
    }
  }

  /// **يتحقق أن قاعدة البيانات مشفّرة في وضع الراحة كما يُلزم الميثاق.**
  ///
  /// [keySource]: مصدر مفتاح التشفير. يجب أن يكون PIN أو Keystore، لا
  /// مفتاحاً ثابتاً في الكود.
  void assertEncryptedAtRest({required EncryptionKeySource keySource}) {
    if (keySource == EncryptionKeySource.hardcodedInCode) {
      throw const UnencryptedAtRestException(
        'مفتاح التشفير ثابت في الكود — ممنوع. استخدم PIN المستخدم أو '
        'Keystore (flutter_secure_storage).',
      );
    }
    if (keySource == EncryptionKeySource.none) {
      throw const UnencryptedAtRestException(
        'لا مفتاح تشفير — قاعدة البيانات غير مشفّرة. الميثاق يُلزم '
        'SQLCipher بمفتاح من PIN أو Keystore.',
      );
    }
    // pin أو keystore — مقبول.
  }

  /// **فلترة سجل قبل التصدير** — تُرجع نسخة تحتوي فقط الحقول المسموحة.
  ///
  /// بديل لـ [assertExportable] حين تريد إزالة الحقول المحظورة بدل رفض
  /// السجل كله. الحقول `restricted` تُحذف دائماً؛ الحقول التي بلا موافقة
  /// تُحذف أيضاً. يُرجع السجل المُفلترَى ويُعدّل خريطة الأصل أم لا (لا).
  Map<String, Object?> filterExportable(
    String recordType,
    Map<String, Object?> record,
  ) {
    final schema = _schemas[recordType];
    if (schema == null) return const {};
    final out = <String, Object?>{};
    for (final field in schema.fields) {
      if (!record.containsKey(field.name)) continue;
      final cls = field.dataClass;
      if (cls.exportBlocked) continue; // احذف المقيد.
      if (cls.requiresExplicitConsent && !_consent.isGranted(cls)) continue;
      out[field.name] = record[field.name];
    }
    return out;
  }

  /// **هل السجل قابل للتصدير دون فلترة؟** (للعرض في الواجهة).
  bool canExportAsIs(String recordType, Map<String, Object?> record) {
    try {
      assertExportable(recordType, record);
      return true;
    } on RestrictedDataExportBlockedException {
      return false;
    } on MissingConsentException {
      return false;
    }
  }
}

/// مصدر مفتاح تشفير قاعدة البيانات.
enum EncryptionKeySource {
  /// لا تشفير — مرفوض.
  none,

  /// مفتاح ثابت في الكود — مرفوض.
  hardcodedInCode,

  /// مفتاح مشتقّ من PIN المستخدم — مقبول.
  pin,

  /// مفتاح من Keystore/Keychain — مقبول.
  keystore,
}
