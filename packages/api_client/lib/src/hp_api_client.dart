/// عميل بوابة api(token, fn, args) — X9: نقطة النهاية https فقط،
/// وS5: توقيع HMAC-SHA256 لكل نداء. لا رابط يُكتب في الكود أبداً.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dtos.dart';
import 'hp_hmac.dart';

/// نقل مجرد — يسمح بالاختبار بلا شبكة (FakeTransport في الاختبارات).
abstract class HpTransport {
  Future<Map<String, dynamic>> post(String fn, Map<String, dynamic> body);
}

/// نقل GAS الفعلي — POST JSON إلى رابط Script؛ http أو رابط مشوه يُرفض
/// في البناء نفسه فلا رمز جلسة يسير على اتصال غير مشفر أبداً (X9).
class GasScriptTransport implements HpTransport {
  GasScriptTransport({required this.endpoint}) {
    final u = Uri.tryParse(endpoint);
    if (u == null ||
        !(u.scheme == 'https') ||
        u.host.isEmpty ||
        !endpoint.contains('script.google.com')) {
      throw ArgumentError('endpoint غير صالح — https وscript.google.com حصراً');
    }
    _uri = Uri.parse(endpoint);
  }

  late final Uri _uri;
  final String endpoint;

  @override
  Future<Map<String, dynamic>> post(
    String fn,
    Map<String, dynamic> body,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.postUrl(_uri);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      final parsed = jsonDecode(text);
      if (parsed is Map<String, dynamic>) return parsed;
      return {'ok': false, 'error': 'استجابة غير مفهومة من الخادم'};
    } finally {
      client.close();
    }
  }
}

/// العميل الموحد — كل نداء يمر من هنا: غلاف، توقيع، وبطلان جلسة.
class HpApiClient {
  HpApiClient({
    required this.transport,
    this.signRequests = false,
    this.onSessionInvalid,
  });

  final HpTransport transport;
  final bool signRequests;
  final void Function(String message)? onSessionInvalid;

  /// رمز الجلسة الحالي — يضبطه متحكم الجلسة بعد الدخول.
  String? token;

  Future<Envelope<T>> call<T>(
    String fn,
    Map<String, dynamic> args,
    T Function(dynamic raw) decode,
  ) async {
    final body = <String, dynamic>{
      'token': token ?? '',
      'fn': fn,
      'args': args,
    };
    if (signRequests && (token?.isNotEmpty ?? false)) {
      body['sig'] = hpHmacHex(jsonEncode(body), token!);
    }
    final Map<String, dynamic> j;
    try {
      j = await transport.post(fn, body);
    } on SocketException {
      return Envelope<T>(ok: false, error: 'لا اتصال بالخادم');
    } on TimeoutException {
      return Envelope<T>(ok: false, error: 'انتهت مهلة الاتصال');
    }
    final err = j['error']?.toString() ?? '';
    if ((err.contains('access-denied') || err.contains('bind')) &&
        onSessionInvalid != null) {
      onSessionInvalid!(err);
    }
    return Envelope<T>.fromJson(j, decode);
  }
}
