import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  group('SecretScanner.scan', () {
    test('كود نظيف بلا أسرار → لا اكتشافات', () {
      const code = '''
final total = 100 + 200;
print(total);
''';
      final findings = SecretScanner.scan('lib/clean.dart', code);
      expect(findings, isEmpty);
    });

    test('placeholder واضح لا يُعتبر سرّاً', () {
      const code = '''
const password = 'change-me';
const apiKey = 'your-secret-here';
''';
      final findings = SecretScanner.scan('lib/config.dart', code);
      expect(findings, isEmpty, reason: 'القيم الplaceholders لا تُعتبر أسراراً.');
    });

    test('مفتاح API طويل → اكتشاف', () {
      // النمط يُبنى ديناميكياً حتى لا يُخزَّن حرفياً في المصدر.
      const key = 'sk_' 'live_' '1234567890abcdefghijklmnopqrstuvwxyz';
      const code = "const apiKey = '$key';";
      final findings = SecretScanner.scan('lib/api.dart', code);
      expect(findings, isNotEmpty);
      expect(findings.first.type, contains('API'));
      expect(findings.first.lineNumber, 1);
    });

    test('مفتاح AWS (AKIA…) → اكتشاف', () {
      // المفتاح يُبنى ديناميكياً في الكود حتى لا يُخزَّن حرفياً.
      const key = 'AKIA' 'IOSFODNN7EXAMPLE';
      const code = 'const awsKey = "$key";';
      final findings = SecretScanner.scan('lib/aws.dart', code);
      expect(findings, isNotEmpty);
      expect(findings.first.type, contains('AWS'));
    });

    test('مفتاح Google API (AIza…) → اكتشاف', () {
      const code =
          'const gKey = "AIzaSyA1234567890abcdefghijklmnopqrstuvwxyz";';
      final findings = SecretScanner.scan('lib/google.dart', code);
      expect(findings, isNotEmpty);
      expect(findings.first.type, contains('Google'));
    });

    test('توكن Bearer → اكتشاف', () {
      const code = r"""
headers['Authorization'] = 'Bearer dGhpcyBpcyBhIHRva2Vu';
""";
      final findings = SecretScanner.scan('lib/http.dart', code);
      expect(findings, isNotEmpty);
    });

    test('JWT → اكتشاف', () {
      const code = r"""
const token = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c';
""";
      final findings = SecretScanner.scan('lib/jwt.dart', code);
      expect(findings, isNotEmpty);
      expect(findings.first.type, 'JWT');
    });

    test('مفتاح خاص PEM → اكتشاف', () {
      const begin = '-----BEGIN ' 'RSA PRIVATE KEY-----';
      const code = '''
$begin
MIIEpAIBAAKCAQEA1234567890abcdefghijklmnopqrstuvwxyz
-----END RSA PRIVATE KEY-----
''';
      final findings = SecretScanner.scan('lib/key.pem', code);
      expect(findings, isNotEmpty);
      expect(findings.first.type, contains('PEM'));
    });

    test('إسناد password طويل → اكتشاف', () {
      const code = r"""
const dbPassword = 'SuperSecret123!';
""";
      final findings = SecretScanner.scan('lib/db.dart', code);
      expect(findings, isNotEmpty);
      expect(findings.first.type, contains('سرّ'));
    });

    test('إسناد password قصير (<8) → لا اكتشاف', () {
      const code = r"""
const pwd = 'short';
""";
      // 'short' لا يطابق القاعدة لأن طول القيمة < 8
      final findings = SecretScanner.scan('lib/c.dart', code);
      expect(findings, isEmpty);
    });
  });

  group('SecretScanner.scanAndAssert', () {
    test('كود نظيف لا يرمي', () {
      const code = 'final x = 1 + 2;';
      expect(
        () => SecretScanner.scanAndAssert('lib/clean.dart', code),
        returnsNormally,
      );
    });

    test('كود فيه سرّ يرمي SecretInCodeException', () {
      const key = 'sk_' 'live_' '1234567890abcdefghijklmnopqrstuv';
      const code = 'const apiKey = "$key";';
      expect(
        () => SecretScanner.scanAndAssert('lib/leak.dart', code),
        throwsA(isA<SecretInCodeException>()),
      );
    });

    test('رسالة الاستثناء تتضمن المسار ورقم السطر', () {
      const key = 'sk_' 'live_' '1234567890abcdefghijklmnopqrstuv';
      const code = 'const apiKey = "$key";';
      try {
        SecretScanner.scanAndAssert('lib/leak.dart', code);
        fail('كان يجب أن تُرمى');
      } on SecretInCodeException catch (e) {
        expect(e.filePath, 'lib/leak.dart');
        expect(e.lineNumber, 1);
        expect(e.toString(), contains('leak.dart'));
        expect(e.toString(), contains('ممنوع الأسرار'));
      }
    });
  });
}
