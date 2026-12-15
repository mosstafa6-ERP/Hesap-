/// حساب+ — نقطة الإقلاع الجذرية لتطبيق واجهة 2026.
///
/// الشاشات والمنطق يعيش في apps/hesab_app؛ هذا الجذر يجعل المستودع كله
/// مشروع Flutter واحد قابل للبناء عبر خط CI الجذري (flutter build apk).
///
/// مهم جداً: هذه هي نقطة الإقلاع التي يُبنى منها APK الهاتف الفعلي.
/// لذلك تركيب طبقة التشخيص (installDiagnostics) يجب أن يمر من هنا —
/// وإلا ظلّ أي استثناء رسم على الجهاز الحقيقي يظهر شاشة فارغة/رمادية
/// بلا أي نص عربي يفسّره، كما حدث في عجز «لوحة القيادة الفارغة».
library;

import 'package:flutter/material.dart';

import 'package:hesab_app/diagnostics.dart' show installDiagnostics;
import 'package:hesab_app/main.dart' show HesabApp;

/// إقلاع APK الحقيقي: تركيب التشخيص أولاً ثم تشغيل التطبيق.
///
/// دالة مسمّاة (لا مجرد جسم main) ليتمكن اختبار الواجهة من تمرير المسار
/// الفعلي نفسه الذي يسلكه APK الهاتف حرفياً — الجذر والبذرة واللوحة.
void bootRootApp() {
  installDiagnostics();
  runApp(const HesabApp());
}

void main() => bootRootApp();
