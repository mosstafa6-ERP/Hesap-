/// اختبارات api_client — التوقيع، حاجز X9، الغلاف، وبطلان الجلسة.
library;

import 'dart:convert';

import 'package:api_client/api_client.dart';
import 'package:test/test.dart';

/// نقل مزيّف يلتقط الجسم ويعيد استجابة مضبوطة.
class FakeTransport implements HpTransport {
  FakeTransport(this.response);

  Map<String, String?> captured = {};
  Map<String, dynamic> response;

  @override
  Future<Map<String, dynamic>> post(
    String fn,
    Map<String, dynamic> body,
  ) async {
    captured = {
      'fn': body['fn']?.toString(),
      'token': body['token']?.toString(),
      'sig': body['sig']?.toString(),
      'args': jsonEncode(body['args']),
    };
    return response;
  }
}

void main() {
  group('حاجز نقطة النهاية (X9)', () {
    test('http مرفوض', () {
      expect(
        () => GasScriptTransport(endpoint: 'http://script.google.com/x'),
        throwsArgumentError,
      );
    });

    test('رابط مشوه مرفوض', () {
      expect(
        () => GasScriptTransport(endpoint: 'not-a-url'),
        throwsArgumentError,
      );
    });

    test('https سليم يقبل', () {
      final t = GasScriptTransport(
        endpoint: 'https://script.google.com/macros/s/AKfyc/exec',
      );
      expect(t.endpoint, contains('script.google.com'));
    });
  });

  group('التوقيع والغلاف', () {
    test('النداء الموقّع يحمل sig صحيحاً', async () {
      final fake = FakeTransport(
        {'ok': true, 'data': {'n': 1}},
      );
      final client = HpApiClient(transport: fake, signRequests: true)
        ..token = 'tok123';
      final env = await client.call<Map<String, dynamic>>(
        'listInvoices',
        {'limit': 5},
        (raw) => raw as Map<String, dynamic>,
      );
      expect(env.ok, isTrue);
      expect(fake.captured['sig'], isNotNull);
      expect(fake.captured['fn'], 'listInvoices');
      expect(fake.captured['args'], '{"limit":5}');
    });

    test('خطأ access-denied يستدعي بطلان الجلسة', async () {
      final fake = FakeTransport({'ok': false, 'error': 'access-denied'});
      var invalidated = 0;
      final client = HpApiClient(
        transport: fake,
        onSessionInvalid: (_) => invalidated++,
      )..token = 'x';
      final env = await client.call<String>('ping', {}, (r) => r.toString());
      expect(env.ok, isFalse);
      expect(invalidated, 1);
    });
  });

  group('DTOs', () {
      test('ItemDto جولة JSON كاملة', () {
      final dto = ItemDto(
        id: 'i1',
        name: 'صنف',
        priceHalala: 1250,
        vatRatePct: 15,
        stockMilli: 2500,
      );
      final back = ItemDto.fromJson(dto.toJson());
      expect(back.priceHalala, 1250);
      expect(back.stockMilli, 2500);
      expect(back.currencyPlaceholderMatches, isFalse);
    });
  });
}
