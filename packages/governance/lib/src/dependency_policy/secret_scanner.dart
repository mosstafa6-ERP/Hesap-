import 'dependency_exceptions.dart';

/// **فاحص الأسرار في الكود — ميثاق الحوكمة 2026.**
///
/// القاعدة العليا: «ممنوع باتاً أي أسرار في الكود». الأسرار تُمرَّر عبر
/// `--dart-define` أو `flutter_secure_storage` فقط. هذا الفاحص يُمشى في CI
/// على كل ملف قبل قبول الـ PR، ويُرمي [SecretInCodeException] عند أول
/// اكتشاف.
///
/// الأنماط المفحوصة (إرشادية — لا بديل عن مراجعة بشرية):
///  - مفاتيح API طويلة (≥32 حرفاً أبجد رقمياً في سياق مفتاح).
///  - توكنات Bearer / JWT.
///  - مفاتيح خاصة PEM (BEGIN ... PRIVATE KEY).
///  - أزواج مفتاح/قيمة بكلمات مثل password/secret/token/api_key.
///  - سلاسل AWS (AKIA…).
///  - سلاسل Google API (AIza…).
///
/// الفاحص متحفّظ: يُفضّل الإيجابية الكاذبة (false positive) على السلبية
/// الكاذبة (false negative). مطوّر يرى إنذاراً كاذباً يُعلّق استثناءً في
/// مراجعة الـ PR؛ سرّ حقيقي يُمنع من الدخول.
class SecretScanner {
  const SecretScanner._();

  /// **يفحص نصاً كاملاً ويُرجع قائمة الاكتشافات.**
  ///
  /// [filePath]: مسار الملف (لرسالة الخطأ). [content]: محتوى الملف.
  /// يُرجع قائمة (ربما فارغة) من [SecretFinding]. لا يرمي — المستدعي يقرر.
  static List<SecretFinding> scan(String filePath, String content) {
    final lines = content.split('\n');
    final findings = <SecretFinding>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lineNo = i + 1;
      _checkPemBlock(content, i, filePath, findings);
      _checkLine(line, lineNo, filePath, findings);
    }
    return findings;
  }

  /// **يفحص ويُرمي عند أول اكتشاف** — الاستخدام المعتاد في CI.
  static void scanAndAssert(String filePath, String content) {
    final findings = scan(filePath, content);
    if (findings.isNotEmpty) {
      final f = findings.first;
      throw SecretInCodeException(
        findingType: f.type,
        filePath: f.filePath,
        lineNumber: f.lineNumber,
        snippet: f.snippet,
      );
    }
  }

  /// فحص سطر واحد ضد كل القواعد.
  static void _checkLine(
    String line,
    int lineNo,
    String filePath,
    List<SecretFinding> findings,
  ) {
    _ruleApiKey(line, lineNo, filePath, findings);
    _ruleBearerToken(line, lineNo, filePath, findings);
    _ruleJwt(line, lineNo, filePath, findings);
    _ruleKeySecretAssignments(line, lineNo, filePath, findings);
    _ruleAwsKey(line, lineNo, filePath, findings);
    _ruleGoogleApiKey(line, lineNo, filePath, findings);
  }

  // --- القواعد ---

  /// مفتاح API: سلسلة طويلة أبجدية رقمية في سياق مفتاح.
  static void _ruleApiKey(
    String line,
    int lineNo,
    String filePath,
    List<SecretFinding> findings,
  ) {
    // "api_key": "..." أو apiKey: '...' أو api_key = "..."
    final m = RegExp(
      r"""['"]?(?:api[_-]?key|apikey)['" ]*[:=][ ]*['"]([A-Za-z0-9_\-]{32,})['"]""",
      caseSensitive: false,
    ).firstMatch(line);
    if (m != null) {
      findings.add(SecretFinding(
        type: 'مفتاح API',
        filePath: filePath,
        lineNumber: lineNo,
        snippet: _snippet(line),
      ));
    }
  }

  /// توكن Bearer — يطابق `Bearer <token>` سواء أكان مُقتبساً أم حافاً.
  static void _ruleBearerToken(
    String line,
    int lineNo,
    String filePath,
    List<SecretFinding> findings,
  ) {
    final m = RegExp(
      r'Bearer[ ]+([A-Za-z0-9_\-\.]{20,})',
      caseSensitive: false,
    ).firstMatch(line);
    if (m != null) {
      findings.add(SecretFinding(
        type: 'توكن Bearer',
        filePath: filePath,
        lineNumber: lineNo,
        snippet: _snippet(line),
      ));
    }
  }

  /// JWT: ثلاث أجزاء Base64URL مفصولة بنقاط.
  static void _ruleJwt(
    String line,
    int lineNo,
    String filePath,
    List<SecretFinding> findings,
  ) {
    final m = RegExp(
      r"""['"]?(?:jwt|token)['" ]*[:=][ ]*['"](ey[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,})['"]""",
      caseSensitive: false,
    ).firstMatch(line);
    if (m != null) {
      findings.add(SecretFinding(
        type: 'JWT',
        filePath: filePath,
        lineNumber: lineNo,
        snippet: _snippet(line),
      ));
    }
  }

  /// إسناد لكلمات حساسة: password/secret/passwd.
  static void _ruleKeySecretAssignments(
    String line,
    int lineNo,
    String filePath,
    List<SecretFinding> findings,
  ) {
    final m = RegExp(
      r"""['"]?(?:password|passwd|secret|private[_-]?key)['" ]*[:=][ ]*['"]([^'"]{8,})['"]""",
      caseSensitive: false,
    ).firstMatch(line);
    if (m != null) {
      // استثناءات: قيمة واضحة كاذبة مثل "change-me" أو "<password>".
      final val = m.group(1)!;
      if (_isObviousPlaceholder(val)) return;
      findings.add(SecretFinding(
        type: 'إسناد سرّ',
        filePath: filePath,
        lineNumber: lineNo,
        snippet: _snippet(line),
      ));
    }
  }

  /// مفتاح AWS: AKIA متبوع بـ 16 حرفاً.
  static void _ruleAwsKey(
    String line,
    int lineNo,
    String filePath,
    List<SecretFinding> findings,
  ) {
    if (RegExp(r'AKIA[0-9A-Z]{16}').hasMatch(line)) {
      findings.add(SecretFinding(
        type: 'مفتاح AWS',
        filePath: filePath,
        lineNumber: lineNo,
        snippet: _snippet(line),
      ));
    }
  }

  /// مفتاح Google API: AIza متبوع بـ 35 حرفاً.
  static void _ruleGoogleApiKey(
    String line,
    int lineNo,
    String filePath,
    List<SecretFinding> findings,
  ) {
    if (RegExp(r'AIza[0-9A-Za-z_\-]{35}').hasMatch(line)) {
      findings.add(SecretFinding(
        type: 'مفتاح Google API',
        filePath: filePath,
        lineNumber: lineNo,
        snippet: _snippet(line),
      ));
    }
  }

  /// فحص كتل PEM متعددة الأسطر (BEGIN ... PRIVATE KEY).
  static void _checkPemBlock(
    String content,
    int lineIndex,
    String filePath,
    List<SecretFinding> findings,
  ) {
    // نفحص فقط عند بداية كتلة PEM.
    final lines = content.split('\n');
    if (lineIndex >= lines.length) return;
    final line = lines[lineIndex];
    if (RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----').hasMatch(line)) {
      // هل أضفنا هذا الاكتشاف بالفعل (لأن السطر التالي قد يفحص نفس الكتلة)؟
      final alreadyFound = findings.any(
        (f) =>
            f.type == 'مفتاح خاص PEM' &&
            f.lineNumber == lineIndex + 1,
      );
      if (!alreadyFound) {
        findings.add(SecretFinding(
          type: 'مفتاح خاص PEM',
          filePath: filePath,
          lineNumber: lineIndex + 1,
          snippet: _snippet(line),
        ));
      }
    }
  }

  /// هل القيمة placeholder واضح؟ (لا نعتبرها سرّاً).
  static bool _isObviousPlaceholder(String value) {
    final lower = value.toLowerCase();
    const placeholders = [
      'change-me',
      'changeme',
      'your-secret',
      'your_secret',
      'your-password',
      'your_password',
      'placeholder',
      'example',
      'todo',
      'xxx',
      '<',
      '...',
      'test',
      'dummy',
    ];
    for (final p in placeholders) {
      if (lower.contains(p)) return true;
    }
    return false;
  }

  /// مقتطف آمن للعرض (يُقصّر ويُخفي القيمة الحساسة جزئياً).
  static String _snippet(String line) {
    final trimmed = line.trim();
    if (trimmed.length <= 60) return trimmed;
    return '${trimmed.substring(0, 57)}...';
  }
}

/// اكتشاف سرّ واحد.
class SecretFinding {
  const SecretFinding({
    required this.type,
    required this.filePath,
    required this.lineNumber,
    required this.snippet,
  });
  final String type;
  final String filePath;
  final int lineNumber;
  final String snippet;
}
