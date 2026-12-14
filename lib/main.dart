/// حساب+ — نقطة الإقلاع الجذرية لتطبيق واجهة 2026.
///
/// الشاشات والمنطق يعيش في apps/hesab_app؛ هذا الجذر يجعل المستودع كله
/// مشروع Flutter واحد قابل للبناء عبر خط CI الجذري (flutter build apk).
library;

import 'package:flutter/material.dart';

import 'package:hesab_app/main.dart' show HesabApp;

void main() => runApp(const HesabApp());
