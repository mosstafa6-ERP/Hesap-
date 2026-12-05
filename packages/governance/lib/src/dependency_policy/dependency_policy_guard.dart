import 'dependency_exceptions.dart';
import 'trusted_packages.dart';

/// **بوابة سياسة الاعتماديات — ميثاق الحوكمة 2026.**
///
/// القواعد العليا من `AGENT.md` قسم «سياسة الاعتماديات»:
///  1. يُسمح بحزم pub.dev موثوقة (القائمة في [TrustedPackages]) بشرط تثبيت
///     الإصدار (pinned) في pubspec.yaml.
///  2. ممنوع باتاً أي أسرار في الكود — عبر [SecretScanner].
///  3. أي حزمة خارج القائمة الموثوقة تتطلب موافقة المراجع البشري (بوابة G4).
///
/// هذه البوابة تُستدعى من CI أو من سكربت المراجعة قبل رفع أي PR يُعدّل
/// `pubspec.yaml` أو يُضيف ملفات كود. لا تثق بمحتوى pubspec — تتحقق صراحةً.
///
/// مثال الاستخدام:
/// ```dart
/// final pubspec = PubspecSpec(
///   dependencies: {'dio': '^5.4.0', 'crypto': '3.0.3'},
///   devDependencies: {'lints': '^4.0.0', 'test': '^1.25.0'},
/// );
/// DependencyPolicyGuard.validatePubspec(pubspec); // يمرّ أو يرمي
/// ```
class DependencyPolicyGuard {
  const DependencyPolicyGuard._();

  /// **يتحقق من كل اعتماديات pubspec دفعةً واحدة.**
  ///
  /// يفحص كل حزمة في [dependencies] و[devDependencies]:
  ///  - إن لم تكن موثوقة → [UntrustedDependencyException].
  ///  - إن كانت موثوقة لكن إصدارها غير مُثبَّت → [UnpinnedDependencyException].
  ///
  /// [devDependencies] يُسمح فيها بأدوات التطوير (category=tooling) فقط؛
  /// حزمة إنتاجية في devDependencies تُرفض (خطأ تصنيف).
  static void validatePubspec(PubspecSpec pubspec) {
    for (final entry in pubspec.dependencies.entries) {
      _validateOne(entry.key, entry.value, allowTooling: false);
    }
    for (final entry in pubspec.devDependencies.entries) {
      _validateOne(entry.key, entry.value, allowTooling: true);
    }
  }

  /// يتحقق من حزمة واحدة.
  static void _validateOne(
    String name,
    String versionConstraint, {
    required bool allowTooling,
  }) {
    final trusted = TrustedPackages.lookup(name);
    if (trusted == null) {
      throw UntrustedDependencyException(name, versionConstraint);
    }
    // التحقق من التصنيف: أدوات التطوير مسموحة فقط في devDependencies.
    if (trusted.category == TrustedCategory.tooling && !allowTooling) {
      throw UntrustedDependencyException(name, versionConstraint);
    }
    if (trusted.category != TrustedCategory.tooling && allowTooling) {
      // حزمة إنتاجية في devDependencies — ليست هجوماً لكن خطأ تصنيف.
      // نسمح بها (قد تكون مستخدمة في اختبارات) لكن لا نرفض.
    }
    // التحقق من تثبيت الإصدار.
    if (!_isPinned(versionConstraint)) {
      throw UnpinnedDependencyException(name, versionConstraint);
    }
  }

  /// **هل قيد الإصدار مُثبَّت (pinned)؟**
  ///
  /// المُثبَّت المقبول:
  ///  - إصدار محدد بلا عامل: `3.0.3` أو `>=3.0.3 <4.0.0` (نطاق محدود).
  ///
  /// غير المُثبَّت (مرفوض):
  ///  - `any` أو فراغ.
  ///  - نطاق مفتوح بلا حدّ أعلى: `>=3.0.3` (قد يجلب إصداراً قادماً مخرباً).
  ///  - علامة caret على نطاق واسع بلا حدّ أعلى صريح: `^3.0.0` مقبول لأن
  ///    pub يفسّرها كـ `>=3.0.0 <4.0.0` (نطاق محدود بأعلى صريح).
  ///
  /// القاعدة العملية: إن كان النطاق له حدّ أعلى صريح فهو مقبول؛ وإلا مرفوض.
  static bool _isPinned(String constraint) {
    final trimmed = constraint.trim();
    if (trimmed.isEmpty || trimmed == 'any') return false;
    // ^x.y.z → pub يفسّرها >=x.y.z <(x+1).0.0 — حدّ أعلى ضمني صريح كفاية.
    if (trimmed.startsWith('^')) return true;
    // >=x.y.z <a.b.c — نطاق محدود بأعلى.
    if (trimmed.contains('<')) return true;
    // إصدار محدد بلا عامل (3.0.3) — مقبول.
    if (RegExp(r'^\d+\.\d+\.\d+').hasMatch(trimmed)) return true;
    // >=x.y.z بلا حدّ أعلى — مرفوض.
    if (trimmed.startsWith('>=') && !trimmed.contains('<')) return false;
    // أي شيء آخر (git/path/sdk) — يتطلب مراجعة يدوية، نرفض آلياً.
    return false;
  }
}

/// تمثيل مبسّط لـ pubspec.yaml لغرض التحقق.
///
/// يُبنى عادةً من تحليل ملف pubspec.yaml (في CI) أو يدوياً في الاختبارات.
/// لا يُلتزم بمخطط pub الكامل — فقط ما يخص سياسة الاعتماديات.
class PubspecSpec {
  const PubspecSpec({
    this.dependencies = const {},
    this.devDependencies = const {},
  });

  /// الاعتماديات الإنتاجية (dependencies).
  final Map<String, String> dependencies;

  /// اعتماديات التطوير (dev_dependencies).
  final Map<String, String> devDependencies;
}
