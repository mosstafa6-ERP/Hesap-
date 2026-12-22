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
    // موافقة مالك 2026-12-22 — الحزمتان الوحيدتان الجديدتان المعتمدتان:
    'mobile_scanner', // ماسح باركود الكاميرا في نقطة البيع (6.8.0+73)
    'permission_handler', // خدمة الأذونات الموحدة (كاميرا/إشعارات/ملفات)
    // موافقة مالك 2026-12-23 (مهمة 7.0.0+74): التخزين الآمن لحفظ جلسة
    // الدخول على الجهاز — النص صرّح بها حرفياً في المهمة.
    'flutter_secure_storage',
  };

  TrustedPackages._();

  static void assertAllowed(String packageName) {
    if (!allowed.contains(packageName)) {
      throw UntrustedPackageException(packageName);
    }
  }

  static bool isAllowed(String packageName) => allowed.contains(packageName);
}
