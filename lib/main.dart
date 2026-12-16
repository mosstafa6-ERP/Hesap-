/// حساب+ — نقطة الإقلاع الجذرية لتطبيق واجهة 2026.
///
/// الشاشات والمنطق يعيش في apps/hesab_app؛ هذا الجذر يجعل المستودع كله
/// مشروع Flutter واحد قابل للبناء عبر خط CI الجذري (flutter build apk).
///
/// القاعدة الذهبية 6.0.6+54 — هذه هي نقطة الإقلاع التي يُبنى منها APK
/// الهاتف فعلياً، وهي الآن متزامنة من سطرين حصراً: ضبط الربط ثم
/// `runApp(HesabBootstrapApp())` فوراً — نفس مسار BOOT TEST الذي أثبت
/// نجاحه على أندرويد 13 حرفياً (المحرك والـ Manifest وMainActivity
/// ومسار البناء سليمة، والنطاق الجذري بلا runZonedGuarded حول الإطار
/// الأول ولا أي انتظار أو شرط قبله). كل التهيئة (التشخيص، AppState،
/// initialize) تجري بعد أول إطار داخل [HesabBootstrapApp]، وأي استثناء
/// فيها يعرض شاشة حمراء كاملة بنصه وأثر مكدسه — لا شاشة بيضاء أبداً.
library;

import 'package:flutter/material.dart';
import 'package:hesab_app/boot.dart' show HesabBootstrapApp;

/// إقلاع APK الحقيقي — القاعدة الذهبية حرفياً: سطران متزامنان فقط.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HesabBootstrapApp());
}
