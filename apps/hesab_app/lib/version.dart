/// مصدر الحقيقة الواحد لرقم الإصدار — يظهر في الشريط الجانبي ونافذة «حول».
///
/// يجب أن يطابق `version:` في pubspec.yaml الجذري (hesab) وفي
/// apps/hesab_app/pubspec.yaml. أي رفع نسخة جديدة يبدأ من هنا.
library;

/// اسم التطبيق كما يظهر في الواجهة.
const String kAppName = 'حـساب+';

/// رقم الإصدار الظاهر للمستخدم (طابق pubspec).
const String kAppVersion = '5.8.0';

/// رقم البناء (طابق +build في pubspec).
const int kAppBuild = 45;

/// سطر التعريف المختصر — للشريط الجانبي.
const String kAppVersionLine = 'واجهة 2026 — الإصدار $kAppVersion';
