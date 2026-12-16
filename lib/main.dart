/// حساب+ — اختبار إقلاع بدائي (Bare-Metal Boot Test) 6.0.5+53.
///
/// هذه هي نقطة الإقلاع التي يُبنى منها APK الهاتف فعلياً (CI يبني من الجذر:
/// `flutter { source = "../.." }`). على أندرويد 13 بقيت الشاشة بيضاء
/// تماماً رغم كل طبقات التشخيص — لا شريط عنوان ولا DiagnosticBar ولا
/// _BootLoadingScreen ولا الشاشة الحمراء، وهذا ينفي وجود أي رسم من Flutter
/// إطلاقاً. لذا هذه الجولة تجربة عزل حاسمة: main() متزامن بسيط جداً لا
/// يعتمد على أي شيء (بلا AppState ولا bootHesabApp ولا بيانات ولا شرط ولا
/// انتظار) يرسم شاشة حمراء بنص ثابت:
///
///   BOOT TEST 6.0.5 — OK
///
/// تفسير النتيجة على الهاتف:
/// - ظهرت الشاشة الحمراء والنص → المحرك والـ Manifest ونقطة الدخول
///   سليمة قطعاً، والمشكلة في bootHesabApp/AppState — تُستعاد نقطة الإقلاع
///   الحقيقية مباشرة في الجولة التالية.
/// - لم تظهر (بقاء الأبيض حتى مع هذا الحد الأدنى) → المشكلة في الـ
///   Manifest أو MainActivity أو مسار البناء أو المحرك نفسه، قبل أي Dart.
library;

import 'package:flutter/material.dart';

/// اختبار الإقلاع البدائي — حرفياً كما طُلب: متزامن، بلا أي اعتماد.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Directionality(
    textDirection: TextDirection.rtl,
    child: MaterialApp(
      home: Scaffold(
        backgroundColor: Colors.red,
        body: Center(
          child: Text(
            'BOOT TEST 6.0.5 — OK',
            style: TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    ),
  ));
}
