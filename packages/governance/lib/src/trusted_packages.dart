/// قائمة الاعتماديات الموثوقة — أي pub.add جديد يجب أن يكون بالقائمة
/// (القاعدة 5 + حدود حزمة الاستئناف قسم ج).
library;

class UntrustedPackageException implements Exception {
  final String packageName;

  UntrustedPackageException(this.packageName);

  @override
  String toString() =>
      'UntrustedPackageException: الحزمة «$packageName» ليست بالقائمة الموثوقة '
      '— أضفها بقرار موثق أولاً';
}

class TrustedPackages {
  static const Set<String> allowed = {
    'crypto', // سلسلة هاش التدقيق (مسموحة وموثقة في حزمة الاستئناف)
    'test', // إطار الاختبار
    'meta',
    'collection',
    'path',
  };

  TrustedPackages._();

  static void assertAllowed(String packageName) {
    if (!allowed.contains(packageName)) {
      throw UntrustedPackageException(packageName);
    }
  }

  static bool isAllowed(String packageName) => allowed.contains(packageName);
}
