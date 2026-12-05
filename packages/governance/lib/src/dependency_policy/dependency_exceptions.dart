/// استثناءات سياسة الاعتماديات — ميثاق الحوكمة 2026.
///
/// تُرمى هذه الاستثناءات حين يخترق نشرٌ ما سياسة الاعتماديات المُلزمة في
/// `AGENT.md`: حزمة غير موثوقة، أو إصدار غير مُثبَّت (غير pinned)، أو
/// اكتشاف سرّ في الكود.
library;

/// حزمة خارجية ليست في القائمة الموثوقة — مرفوضة.
///
/// الميثاق: «يُسمح بحزم pub.dev موثوقة (sqlcipher، pdf، dio) بشرط تثبيت
/// الإصدارات». أي حزمة خارج هذه القائمة تتطلب موافقة المراجع البشري
/// (بوابة G4 العتاد/القانون).
class UntrustedDependencyException implements Exception {
  const UntrustedDependencyException(this.package, this.versionConstraint);
  final String package;
  final String versionConstraint;
  @override
  String toString() =>
      'UntrustedDependency: الحزمة «$package» (القيد «$versionConstraint») '
      'ليست في القائمة الموثوقة — تتطلب موافقة المراجع البشري (بوابة G4).';
}

/// حزمة موثوقة لكن إصدارها غير مُثبَّت (مثلاً `any` أو نطاق واسع بلا حدّ
/// أدنى وأعلى) — مرفوضة. الميثاق يُلزم بتثبيت الإصدار (pinned).
class UnpinnedDependencyException implements Exception {
  const UnpinnedDependencyException(this.package, this.versionConstraint);
  final String package;
  final String versionConstraint;
  @override
  String toString() =>
      'UnpinnedDependency: الحزمة «$package» بقيد «$versionConstraint» '
      'غير مُثبَّتة (unpinned) — الميثاق يُلزم بإصدار محدد في pubspec.yaml.';
}

/// اكتُشف نمط سرّ في الكود أو الملف — مرفوض قاطعاً.
///
/// الميثاق: «ممنوع باتاً أي أسرار في الكود» — تُمرَّر الأسرار عبر
/// `--dart-define` أو `flutter_secure_storage` فقط. هذا الاستثناء يُرمى
/// حين يعثر [SecretScanner] على نمط يشبه مفتاحاً/توكن/كلمة سرّ.
class SecretInCodeException implements Exception {
  const SecretInCodeException({
    required this.findingType,
    required this.filePath,
    required this.lineNumber,
    required this.snippet,
  });
  final String findingType;
  final String filePath;
  final int lineNumber;
  final String snippet;
  @override
  String toString() =>
      'SecretInCode: اكتُشف $findingType في $filePath:$lineNumber — '
      'ممنوع الأسرار في الكود (استخدم --dart-define أو flutter_secure_storage).';
}
