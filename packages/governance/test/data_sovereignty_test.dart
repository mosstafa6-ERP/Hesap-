import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  group('DataClass', () {
    test('syncableByDefault صحيح فقط لـ public', () {
      expect(DataClass.public.syncableByDefault, isTrue);
      expect(DataClass.internal.syncableByDefault, isFalse);
      expect(DataClass.sensitive.syncableByDefault, isFalse);
      expect(DataClass.restricted.syncableByDefault, isFalse);
    });

    test('requiresExplicitConsent لـ internal و sensitive', () {
      expect(DataClass.public.requiresExplicitConsent, isFalse);
      expect(DataClass.internal.requiresExplicitConsent, isTrue);
      expect(DataClass.sensitive.requiresExplicitConsent, isTrue);
      expect(DataClass.restricted.requiresExplicitConsent, isFalse);
    });

    test('exportBlocked صحيح فقط لـ restricted', () {
      expect(DataClass.restricted.exportBlocked, isTrue);
      expect(DataClass.sensitive.exportBlocked, isFalse);
    });

    test('labelAr يعيد تسميات عربية', () {
      expect(DataClass.public.labelAr, 'عامة');
      expect(DataClass.restricted.labelAr, 'مقيّدة');
    });
  });

  group('ConsentRegistry', () {
    test('grant على sensitive تُسجَّل وتُرجع توقيتاً', () {
      final reg = ConsentRegistry();
      final at = reg.grant(DataClass.sensitive);
      expect(at, isA<DateTime>());
      expect(reg.isGranted(DataClass.sensitive), isTrue);
    });

    test('grant على restricted يرمي ArgumentError', () {
      final reg = ConsentRegistry();
      expect(
        () => reg.grant(DataClass.restricted),
        throwsA(isA<ArgumentError>()),
        reason: 'لا موافقة على المقيد — ميثاق.',
      );
    });

    test('revoke على غير ممنوحة يرمي ConsentNotGrantedException', () {
      final reg = ConsentRegistry();
      expect(
        () => reg.revoke(DataClass.sensitive),
        throwsA(isA<ConsentNotGrantedException>()),
      );
    });

    test('revoke بعد grant تنجح وتصفّر الموافقة', () {
      final reg = ConsentRegistry();
      reg.grant(DataClass.sensitive);
      expect(reg.isGranted(DataClass.sensitive), isTrue);
      reg.revoke(DataClass.sensitive);
      expect(reg.isGranted(DataClass.sensitive), isFalse);
    });

    test('grantAll تتجاوز restricted بصمت', () {
      final reg = ConsentRegistry();
      reg.grantAll([
        DataClass.internal,
        DataClass.sensitive,
        DataClass.restricted,
      ]);
      expect(reg.isGranted(DataClass.internal), isTrue);
      expect(reg.isGranted(DataClass.sensitive), isTrue);
      expect(reg.isGranted(DataClass.restricted), isFalse);
    });

    test('revokeAll تصفّر كل الموافقات', () {
      final reg = ConsentRegistry();
      reg.grant(DataClass.sensitive);
      reg.grant(DataClass.internal);
      reg.revokeAll();
      expect(reg.grantedCount, 0);
    });

    test('grantedCount و currentlyGranted دقيقان', () {
      final reg = ConsentRegistry();
      reg.grant(DataClass.sensitive);
      reg.grant(DataClass.internal);
      expect(reg.grantedCount, 2);
      expect(reg.currentlyGranted, contains(DataClass.sensitive));
      expect(reg.currentlyGranted, contains(DataClass.internal));
    });
  });

  group('RecordSchema', () {
    test('maxClass تُرجأ أعلى فئة', () {
      const schema = RecordSchema(
        typeName: 'Invoice',
        fields: [
          DataField(name: 'id', dataClass: DataClass.public),
          DataField(name: 'totalMinor', dataClass: DataClass.sensitive),
          DataField(name: 'note', dataClass: DataClass.internal),
        ],
      );
      expect(schema.maxClass, DataClass.sensitive);
    });

    test('maxClass restricted إن وُجد واحد restricted', () {
      const schema = RecordSchema(
        typeName: 'Customer',
        fields: [
          DataField(name: 'name', dataClass: DataClass.sensitive),
          DataField(name: 'pinHash', dataClass: DataClass.restricted),
        ],
      );
      expect(schema.maxClass, DataClass.restricted);
    });

    test('fieldsInClass يُرجأ حقول فئة معيّنة', () {
      const schema = RecordSchema(
        typeName: 'Customer',
        fields: [
          DataField(name: 'name', dataClass: DataClass.sensitive),
          DataField(name: 'phone', dataClass: DataClass.sensitive),
          DataField(name: 'country', dataClass: DataClass.public),
        ],
      );
      expect(
        schema.fieldsInClass(DataClass.sensitive),
        containsAll(['name', 'phone']),
      );
      expect(schema.fieldsInClass(DataClass.sensitive).length, 2);
    });
  });

  group('CloudSyncGuard.assertExportable', () {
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
              DataField(name: 'deviceName', dataClass: DataClass.internal),
            ],
          ),
          'Customer': const RecordSchema(
            typeName: 'Customer',
            fields: [
              DataField(name: 'name', dataClass: DataClass.sensitive),
              DataField(name: 'pinHash', dataClass: DataClass.restricted),
            ],
          ),
        },
        consent: consent,
      );
    });

    test('سجل عام فقط يُصدَّر بلا موافقة', () {
      // حقول public فقط → لا موافقة لازمة.
      expect(
        () => guard.assertExportable('Invoice', {'id': 42}),
        returnsNormally,
      );
    });

    test('سجل حساس بلا موافقة → MissingConsentException', () {
      expect(
        () => guard.assertExportable('Invoice', {'totalMinor': 5000}),
        throwsA(isA<MissingConsentException>()),
      );
    });

    test('سجل حساس بموافقة → يمرّ', () {
      consent.grant(DataClass.sensitive);
      expect(
        () => guard.assertExportable('Invoice', {'totalMinor': 5000}),
        returnsNormally,
      );
    });

    test('سجل داخلي بلا موافقة → MissingConsentException', () {
      expect(
        () => guard.assertExportable('Invoice', {'deviceName': 'Galaxy'}),
        throwsA(isA<MissingConsentException>()),
      );
    });

    test('سجل مقيد → RestrictedDataExportBlockedException مهما كانت الموافقة', () {
      consent.grant(DataClass.sensitive); // حتى مع موافقة
      expect(
        () => guard.assertExportable('Customer', {'pinHash': 'abc123'}),
        throwsA(isA<RestrictedDataExportBlockedException>()),
      );
    });

    test('سجل غير مسجّل في المخطط → MissingConsentException', () {
      expect(
        () => guard.assertExportable('Unknown', {'x': 1}),
        throwsA(isA<MissingConsentException>()),
      );
    });

    test('إبطاء الموافقة بعد منحها يمنع التصدير', () {
      consent.grant(DataClass.sensitive);
      guard.assertExportable('Invoice', {'totalMinor': 5000}); // يمرّ
      consent.revoke(DataClass.sensitive);
      expect(
        () => guard.assertExportable('Invoice', {'totalMinor': 5000}),
        throwsA(isA<MissingConsentException>()),
      );
    });
  });

  group('CloudSyncGuard.assertEncryptedAtRest', () {
    late ConsentRegistry consent;
    late CloudSyncGuard guard;

    setUp(() {
      consent = ConsentRegistry();
      guard = CloudSyncGuard(schemas: const {}, consent: consent);
    });

    test('مفتاح ثابت في الكود → UnencryptedAtRestException', () {
      expect(
        () => guard.assertEncryptedAtRest(
          keySource: EncryptionKeySource.hardcodedInCode,
        ),
        throwsA(isA<UnencryptedAtRestException>()),
      );
    });

    test('لا مفتاح → UnencryptedAtRestException', () {
      expect(
        () => guard.assertEncryptedAtRest(
          keySource: EncryptionKeySource.none,
        ),
        throwsA(isA<UnencryptedAtRestException>()),
      );
    });

    test('مفتاح PIN → يمرّ', () {
      expect(
        () => guard.assertEncryptedAtRest(keySource: EncryptionKeySource.pin),
        returnsNormally,
      );
    });

    test('مفتاح Keystore → يمرّ', () {
      expect(
        () => guard.assertEncryptedAtRest(
          keySource: EncryptionKeySource.keystore,
        ),
        returnsNormally,
      );
    });
  });

  group('CloudSyncGuard.filterExportable', () {
    test('يحذف الحقول المقيدة والمحظورة، يُبقي المسموح', () {
      final consent = ConsentRegistry()..grant(DataClass.sensitive);
      final guard = CloudSyncGuard(
        schemas: {
          'Customer': const RecordSchema(
            typeName: 'Customer',
            fields: [
              DataField(name: 'id', dataClass: DataClass.public),
              DataField(name: 'name', dataClass: DataClass.sensitive),
              DataField(name: 'phone', dataClass: DataClass.internal),
              DataField(name: 'pinHash', dataClass: DataClass.restricted),
            ],
          ),
        },
        consent: consent,
      );
      final filtered = guard.filterExportable('Customer', {
        'id': 1,
        'name': 'أحمد',
        'phone': '0501234567',
        'pinHash': 'secret_hash',
      });
      expect(filtered.containsKey('id'), isTrue); // public
      expect(filtered.containsKey('name'), isTrue); // sensitive + موافقة
      expect(filtered.containsKey('phone'), isFalse); // internal + لا موافقة
      expect(filtered.containsKey('pinHash'), isFalse); // restricted دائماً
    });
  });
}
