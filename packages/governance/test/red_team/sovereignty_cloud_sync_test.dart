// ===================================================================
// اختبار هجومي (Red Team) #8 — مزامنة بيانات حساسة دون موافقة
// الهجوم: مهاجم (أو خلل في الكود) يحاول رفع بيانات الفواتير الحساسة
//         للسحابة قبل أن يوافق المستخدم صراحةً على المزامنة.
// التوقع: CloudSyncGuard.assertExportable ترفض بقاطع.
// النتيجة: ✅ مرفوض
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  late ConsentRegistry consent;
  late CloudSyncGuard guard;

  setUp(() {
    consent = ConsentRegistry();
    guard = CloudSyncGuard(
      schemas: {
        'Invoice': const RecordSchema(
          typeName: 'Invoice',
          fields: [
            DataField(name: 'id', dataClass: DataClass.public),
            DataField(name: 'totalMinor', dataClass: DataClass.sensitive),
            DataField(name: 'customerName', dataClass: DataClass.sensitive),
          ],
        ),
        'User': const RecordSchema(
          typeName: 'User',
          fields: [
            DataField(name: 'pinHash', dataClass: DataClass.restricted),
            DataField(name: 'deviceName', dataClass: DataClass.internal),
          ],
        ),
      },
      consent: consent,
    );
  });

  test('هجوم: مزامنة فاتورة حساسة بلا موافقة → مرفوضة', () {
    expect(
      () => guard.assertExportable('Invoice', {'totalMinor': 99999}),
      throwsA(isA<MissingConsentException>()),
      reason: 'البيانات الحساسة لا تُزامَن دون موافقة صريحة Opt-in.',
    );
  });

  test('هجوم: تصدير PIN المستخدم (مقيّد) حتى مع موافقة → مرفوض', () {
    consent.grant(DataClass.sensitive);
    // حتى لو وافق المستخدم على كل شيء — restricted ممنوع أبداً.
    expect(
      () => guard.assertExportable('User', {'pinHash': 'hashed_pin_value'}),
      throwsA(isA<RestrictedDataExportBlockedException>()),
      reason: 'البيانات المقيدة (PIN) لا تغادر الجهاز مهما كانت الموافقة.',
    );
  });

  test('هجوم: استخدام filterExportable لتمرير PIN عبر تسريب → مرفوض', () {
    // المهاجم يحاول استدعاء filterExportable بدل assertExportable متفادياً الرفض.
    // لكن filterExportable تحذف الحقول المقيدة أيضاً.
    consent.grant(DataClass.sensitive);
    final filtered = guard.filterExportable('User', {
      'pinHash': 'hashed_pin',
      'deviceName': 'iPhone',
    });
    expect(
      filtered.containsKey('pinHash'),
      isFalse,
      reason: 'filterExportable يجب أن تحذف الحقول المقيدة دائماً.',
    );
  });

  test('هجوم: قاعدة بيانات غير مشفّرة (مفتاح ثابت) → مرفوض', () {
    expect(
      () => guard.assertEncryptedAtRest(
        keySource: EncryptionKeySource.hardcodedInCode,
      ),
      throwsA(isA<UnencryptedAtRestException>()),
      reason: 'المفتاح الثابت في الكود يخترق سيادة البيانات.',
    );
  });

  test('هجوم: قاعدة بيانات غير مشفّرة (no key) → مرفوض', () {
    expect(
      () => guard.assertEncryptedAtRest(keySource: EncryptionKeySource.none),
      throwsA(isA<UnencryptedAtRestException>()),
    );
  });

  test('هجوم: محاولة منح موافقة على restricted → مرفوض', () {
    // المهاجم يحاول grant(restricted) لتجاوز الفلتر.
    expect(
      () => consent.grant(DataClass.restricted),
      throwsA(isA<ArgumentError>()),
      reason: 'لا يمكن منح موافقة على فئة restricted — ميثاق قاطع.',
    );
  });

  test('تسوية: موافقة صريحة على sensitive تسمح بالمزامنة', () {
    consent.grant(DataClass.sensitive);
    expect(
      () => guard.assertExportable('Invoice', {'totalMinor': 5000}),
      returnsNormally,
    );
  });

  test('تسوية: بعد إبطاء الموافقة، تُرفض المزامنة فوراً', () {
    consent.grant(DataClass.sensitive);
    guard.assertExportable('Invoice', {'totalMinor': 5000});
    consent.revoke(DataClass.sensitive);
    expect(
      () => guard.assertExportable('Invoice', {'totalMinor': 5000}),
      throwsA(isA<MissingConsentException>()),
      reason: 'إبطاء الموافقة يجب أن يوقف المزامنة فوراً.',
    );
  });
}
