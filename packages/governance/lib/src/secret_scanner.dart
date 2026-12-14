/// فاحص الأسرار — القاعدة 5 من الميثاق: لا مفاتيح ولا أسرار ولا بيانات
/// حقيقية في الكود. صفر نتائج مطلوب في كل تسليم (فحص Block D رقم 7).
library;

import 'dart:io';

class SecretFinding {
  final int line;
  final String rule;
  final String snippet;

  const SecretFinding(this.line, this.rule, this.snippet);

  @override
  String toString() => 'سطر $line — قاعدة $rule: $snippet';
}

class SecretScanner {
  SecretScanner._();

  static final List<RegExp> _rules = [
    RegExp(
        '(apiKey|api_key|secret|token|password|passwd)\\s*[:=]\\s*[\'\"]'
        '[A-Za-z0-9_.\\-+/=]{6,}[\'\"]',
        caseSensitive: false),
    RegExp(r'AKIA[0-9A-Z]{16}'),
    RegExp(r'sk_live_[0-9a-zA-Z]{10,}'),
    RegExp(r'-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----'),
  ];

  static bool _isComment(String line) {
    final t = line.trim();
    return t.startsWith('//') || t.startsWith('*') || t.startsWith('/*') || t.startsWith('#');
  }

  /// يفحص نصاً واحداً ويعيد النتائج (تعليقات الكود مستبعدة من الفحص).
  static List<SecretFinding> scan(String source) {
    final findings = <SecretFinding>[];
    final lines = source.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (_isComment(lines[i])) continue;
      for (var r = 0; r < _rules.length; r++) {
        if (_rules[r].hasMatch(lines[i])) {
          findings.add(SecretFinding(i + 1, 'rule-${r + 1}', lines[i].trim()));
        }
      }
    }
    return findings;
  }

  /// يفحص ملفات .dart تحت مسار معين (لأجل CI — بطاقة CI لاحقة، ق3).
  static List<SecretFinding> scanDirectory(String path) {
    final findings = <SecretFinding>[];
    final dir = Directory(path);
    if (!dir.existsSync()) return findings;
    final entities = dir.listSync(recursive: true);
    for (final e in entities) {
      if (e is File && e.path.endsWith('.dart')) {
        for (final f in scan(e.readAsStringSync())) {
          findings.add(SecretFinding(f.line, '${e.path}:${f.rule}', f.snippet));
        }
      }
    }
    return findings;
  }
}
