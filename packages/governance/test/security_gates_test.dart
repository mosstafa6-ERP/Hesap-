// فاحص الأسرار + الاعتماديات الموثوقة + بوابة سيادة البيانات.
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  group('SecretScanner (القاعدة 5 — فحص Block D رقم 7)', () {
    test('يكشف مفتاحاً بقيمة حرفية', () {
      const src = '''
final config = Config();
var x = 1;
apiKey: 'super_secret_value_123'
''';
      final findings = SecretScanner.scan(src);
      expect(findings, isNotEmpty);
    });

    test('نص نظيف بلا نتائج', () {
      const src = '''
final amountMinor = 115000;
String contractCurrency = 'SAR';
''';
      expect(SecretScanner.scan(src), isEmpty);
    });

    test('أسطر التعليق مستبعدة من الفحص', () {
      const src = '''
// token: 'example_token_value'
/* password: 'not_a_real_pass_123' */
''';
      expect(SecretScanner.scan(src), isEmpty);
    });
  });

  group('TrustedPackages', () {
    test('crypto مسموحة (موثقة في حزمة الاستئناف)', () {
      expect(TrustedPackages.isAllowed('crypto'), isTrue);
      expect(() => TrustedPackages.assertAllowed('crypto'), returnsNormally);
    });

    test('حزمة غير موثوقة ترفض', () {
      expect(
        () => TrustedPackages.assertAllowed('unknown_xyz'),
        throwsA(isA<UntrustedPackageException>()),
      );
    });
  });

  group('DataSovereigntyGate', () {
    test('تصدير بلا موافقة يرفض', () {
      expect(
        () => DataSovereigntyGate.assertExportAllowed(
            approved: false, reason: 'نسخة احتياطية', destination: 'GAS'),
        throwsA(isA<ExportBlockedException>()),
      );
    });

    test('تصدير بلا سبب يرفض', () {
      expect(
        () => DataSovereigntyGate.assertExportAllowed(
            approved: true, reason: '  ', destination: 'GAS'),
        throwsA(isA<ExportBlockedException>()),
      );
    });

    test('تصدير موافق عليه مسبب يمر', () {
      expect(
        () => DataSovereigntyGate.assertExportAllowed(
            approved: true, reason: 'طلب مدقق خارجي موثق', destination: 'GAS'),
        returnsNormally,
      );
    });
  });
}
