/// القائمة الموثوقة لحزم pub.dev — ميثاق الحوكمة 2026.
///
/// الميثاق: «يُسمح بحزم pub.dev موثوقة (sqlcipher، pdf، dio) بشرط تثبيت
/// الإصدارات (pinned)». هذه القائمة تُحدّد الحزم المسموح بها بلا موافقة
/// إضافية. أي حزمة خارجها تتطلب موافقة المراجع البشري (بوابة G4 العتاد/القانون).
///
/// القائمة مقسّمة لفئات لتسهيل المراجعة:
///  - [crypto]: التشفير (تجزئة، HMAC) — أساس سجل التدقيق.
///  - [storage]: التخزين المشفّر (SQLCipher فوق sqflite).
///  - [network]: الشبكة (dio) للواجهة مع الخادم GAS.
///  - [serialization]: تسلسل البيانات (JSON/PDF).
///  - [tooling]: أدوات البناء والتطوير فقط (dev_dependencies).
library;

/// فئات القائمة الموثوقة.
enum TrustedCategory {
  /// تشفير وتجزئة — أساس النزاهة.
  crypto,

  /// تخزين مشفّر — SQLCipher/sqflite.
  storage,

  /// شبكة واتصال — dio للخادم GAS.
  network,

  /// تسلسل وتقارير — JSON/PDF.
  serialization,

  /// أدوات تطوير فقط (dev_dependencies) — lint/test.
  tooling,
}

/// سجلّ حزمة موثوقة واحدة.
class TrustedPackage {
  const TrustedPackage({
    required this.name,
    required this.category,
    required this.rationale,
  });

  /// اسم الحزمة كما في pub.dev (بدون نسخة).
  final String name;

  /// الفئة التي تنتمي إليها.
  final TrustedCategory category;

  /// سبب الموافقة (موجز عربي).
  final String rationale;
}

/// **القائمة الموثوقة الثابتة لحزم حساب+.**
///
/// لا تُعدَّل إلا بموافقة المراجع البشري وتوثيق في CHANGELOG. إضافة حزمة
/// جديدة هنا تُسجَّل في سجل التدقيق كتغيير إعدادات.
class TrustedPackages {
  const TrustedPackages._();

  /// سجلّ الحزم الموثوقة.
  static const List<TrustedPackage> all = [
    // --- تشفير ---
    TrustedPackage(
      name: 'crypto',
      category: TrustedCategory.crypto,
      rationale: 'تجزئة SHA-256/HMAC لسجل التدقيق غير القابل للتعديل.',
    ),
    TrustedPackage(
      name: 'cryptography',
      category: TrustedCategory.crypto,
      rationale: 'بدائل تشفير متقدمة إن لزم (AES-GCM).',
    ),

    // --- تخزين مشفّر ---
    TrustedPackage(
      name: 'sqflite',
      category: TrustedCategory.storage,
      rationale: 'طبقة SQL الأساسية فوق SQLite.',
    ),
    TrustedPackage(
      name: 'sqflite_sqlcipher',
      category: TrustedCategory.storage,
      rationale: 'SQLCipher — تشفير SQLite بمفتاح من PIN/Keystore.',
    ),
    TrustedPackage(
      name: 'sqflite_common',
      category: TrustedCategory.storage,
      rationale: 'طبقة مشتركة لاختبار sqflite بلا Flutter.',
    ),
    TrustedPackage(
      name: 'flutter_secure_storage',
      category: TrustedCategory.storage,
      rationale: 'خزن المفاتيح في Keystore/Keychain — لا في الكود.',
    ),
    TrustedPackage(
      name: 'path',
      category: TrustedCategory.storage,
      rationale: 'تحديد مسار ملف قاعدة البيانات.',
    ),
    TrustedPackage(
      name: 'path_provider',
      category: TrustedCategory.storage,
      rationale: 'مسار دليل التطبيق لقاعدة البيانات.',
    ),

    // --- شبكة ---
    TrustedPackage(
      name: 'dio',
      category: TrustedCategory.network,
      rationale: 'عميل HTTP للخادم GAS — يدعم اعتراضات ومعالجة أخطاء.',
    ),
    TrustedPackage(
      name: 'http',
      category: TrustedCategory.network,
      rationale: 'بديل dio الخفيف إن لزم.',
    ),

    // --- تسلسل وتقارير ---
    TrustedPackage(
      name: 'pdf',
      category: TrustedCategory.serialization,
      rationale: 'توليد فواتير/تقارير PDF محلياً بلا اتصال.',
    ),
    TrustedPackage(
      name: 'intl',
      category: TrustedCategory.serialization,
      rationale: 'تنسيق الأرقام/التواريخ/العملات حسب اللغة.',
    ),

    // --- أدوات تطوير (dev_dependencies فقط) ---
    TrustedPackage(
      name: 'lints',
      category: TrustedCategory.tooling,
      rationale: 'قواعد التحليل الثابتة (dev فقط).',
    ),
    TrustedPackage(
      name: 'test',
      category: TrustedCategory.tooling,
      rationale: 'إطار الاختبارات (dev فقط).',
    ),
    TrustedPackage(
      name: 'mockito',
      category: TrustedCategory.tooling,
      rationale: 'محاكاة في اختبارات الوحدة (dev فقط).',
    ),
    TrustedPackage(
      name: 'build_runner',
      category: TrustedCategory.tooling,
      rationale: 'مولّد الكود لـ freezed/json (dev فقط).',
    ),
    TrustedPackage(
      name: 'melos',
      category: TrustedCategory.tooling,
      rationale: 'إدارة monorepo متعدد الحزم (dev فقط).',
    ),
  ];

  /// أسماء الحزم الموثوقة (مجموعة للبحث السريع).
  static final Set<String> names = all.map((p) => p.name).toSet();

  /// هل الحزمة موثوقة؟
  static bool isTrusted(String name) => names.contains(name);

  /// يُرجع سجلّ الحزمة الموثوقة أو null.
  static TrustedPackage? lookup(String name) {
    for (final p in all) {
      if (p.name == name) return p;
    }
    return null;
  }
}
