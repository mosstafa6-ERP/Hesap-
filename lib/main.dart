/// حساب+ — قشرة الإقلاع للبناء الجذري (CI يبني من الجذر عبر workflow
/// بلا صلاحية workflow على التوكن الحالي).
///
/// الشاشات والمنطق والاختبارات ومضيف الأندرويد كلها تعيش في apps/hesab_app
/// حصراً (android/ وtest/ وbuild/ في الجذر وصلات رمزية إليها)، وهذه
/// النقطة نفسها القاعدة الذهبية: سطران متزامنان — نفس مسار BOOT TEST
/// الذي أثبت نجاحه على أندرويد 13 حرفياً.
library;

import 'package:flutter/material.dart';
import 'package:hesab_app/boot.dart' show HesabBootstrapApp;

/// إقلاع APK الحقيقي — القاعدة الذهبية حرفياً: سطران متزامنان فقط.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HesabBootstrapApp());
}
