/// HMAC-SHA256 — توقيع كل نداء بحمولة كائنية على رمز الجلسة (C02/S5).
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// بصمة سداسية عشرية لحمولة نصية بمفتاح رمز الجلسة.
String hpHmacHex(String payload, String key) {
  final hmac = Hmac(sha256, utf8.encode(key));
  return hmac.convert(utf8.encode(payload)).toString();
}
