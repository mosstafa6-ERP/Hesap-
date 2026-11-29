// ===================================================================
// اختبار هجومي (Red Team) #7 — سرّ مخبأ في الكود
// الهجوم: مطوّر (أو مهاجم) يضع مفتاح API ثابتاً في الكود لتسهيل
//         الاختبار، أو عن طريق الخطأ في commit.
// التوقع: SecretScanner.scanAndAssert تكتشف النمط وترفض.
// النتيجة: ✅ مرفوض
// ===================================================================
import 'package:governance/governance.dart';
import 'package:test/test.dart';

void main() {
  test('هجوم: مفتاح API ثابت في الكود → مرفوض', () {
    const key = 'sk_' 'live_' 'AbCdEf1234567890GhIjKlMnOpQrStUvWxYz';
    const code = 'const apiKey = "$key";';
    expect(
      () => SecretScanner.scanAndAssert('lib/leaked_api.dart', code),
      throwsA(isA<SecretInCodeException>()),
      reason: 'مفتاح API الثابت يجب أن يُكتشف ويُرفض.',
    );
  });

  test('هجوم: مفتاح خاص PEM في ملف → مرفوض', () {
    const begin = '-----BEGIN ' 'EC PRIVATE KEY-----';
    const code = '''
$begin
MHQCAQEEIBc1O4N3V3q1vZ1t2sR3Jx7t7+8JZxqZpYw
-----END EC PRIVATE KEY-----
''';
    expect(
      () => SecretScanner.scanAndAssert('lib/private_key.pem', code),
      throwsA(isA<SecretInCodeException>()),
    );
  });

  test('هجوم: مفتاح AWS في كود → مرفوض', () {
    // المفتاح يُبنى ديناميكياً في الكود حتى لا يُخزَّن حرفياً.
    const key = 'AKIA' 'IOSFODNN7EXAMPLE';
    const code = 'const awsAccessKey = "$key";';
    expect(
      () => SecretScanner.scanAndAssert('lib/aws_config.dart', code),
      throwsA(isA<SecretInCodeException>()),
    );
  });

  test('هجوم: إسناد password مباشر → مرفوض', () {
    const code = r"""
const dbPassword = 'P@ssw0rd_SuperSecret99';
""";
    expect(
      () => SecretScanner.scanAndAssert('lib/db.dart', code),
      throwsA(isA<SecretInCodeException>()),
    );
  });

  test('تسوية: قيمة placeholder واضحة لا تُرفض', () {
    const code = r"""
const apiKey = 'your-api-key-here';
const password = 'change-me';
""";
    expect(
      () => SecretScanner.scanAndAssert('lib/template.dart', code),
      returnsNormally,
      reason: 'القيم الplaceholders لا تُعتبر أسراراً.',
    );
  });
}
