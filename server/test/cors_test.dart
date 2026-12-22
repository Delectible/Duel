import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// The browser version calls the referee from another origin.
void main() {
  late Handler handler;

  setUp(() => handler = api(Referee(MemoryStore(), rng: Random(2)), const TrustingVerifier()));

  Future<Response> send(String method, String path, {String? origin, String? as}) async => handler(
    Request(
      method,
      Uri.parse('http://referee$path'),
      headers: {
        'origin': ?origin,
        if (as != null) 'authorization': 'Bearer $as',
        if (method == 'OPTIONS') 'access-control-request-method': 'POST',
        if (method == 'OPTIONS') 'access-control-request-headers': 'authorization,content-type',
      },
      body: method == 'POST' ? '{"name": "Luca"}' : null,
    ),
  );

  test('the site gets its preflight answered', () async {
    final res = await send('OPTIONS', '/v1/parties', origin: 'https://duel.darkroomcamera.app');
    expect(res.statusCode, 204);
    expect(res.headers['access-control-allow-origin'], 'https://duel.darkroomcamera.app');
    expect(res.headers['access-control-allow-methods'], contains('POST'));
    expect(res.headers['access-control-allow-methods'], contains('OPTIONS'));
    expect(res.headers['access-control-allow-headers']!.toLowerCase(), contains('authorization'));
    expect(res.headers['access-control-allow-headers']!.toLowerCase(), contains('content-type'));
  });

  test('answers to the site are readable, errors too', () async {
    final ok = await send('POST', '/v1/parties', origin: 'https://duel.darkroomcamera.app', as: 'luca');
    expect(ok.statusCode, 200);
    expect(ok.headers['access-control-allow-origin'], 'https://duel.darkroomcamera.app');
    final unsigned = await send('POST', '/v1/parties', origin: 'https://duel.darkroomcamera.app');
    expect(unsigned.statusCode, 401);
    expect(unsigned.headers['access-control-allow-origin'], 'https://duel.darkroomcamera.app');
    final health = await send('GET', '/health', origin: 'http://localhost:5173');
    expect(health.headers['access-control-allow-origin'], 'http://localhost:5173');
  });

  test('other sites get nothing extra', () async {
    for (final origin in [
      'https://evil.example',
      'https://duel.darkroomcamera.app.evil.example',
      'https://duel.dingodigital.app.evil.example',
      'https://dingodigital.app',
      'http://duel.darkroomcamera.app',
      'https://localhost:8080',
      'http://localhost.evil.example',
    ]) {
      final pre = await send('OPTIONS', '/v1/parties', origin: origin);
      expect(pre.headers['access-control-allow-origin'], isNull, reason: origin);
      final res = await send('POST', '/v1/parties', origin: origin, as: 'luca');
      expect(res.headers['access-control-allow-origin'], isNull, reason: origin);
    }
  });

  test('phones (no Origin) are untouched', () async {
    final res = await send('POST', '/v1/parties', as: 'luca');
    expect(res.statusCode, 200);
    expect(res.headers['access-control-allow-origin'], isNull);
  });

  test('local dev servers on any port', () {
    expect(corsAllows('http://localhost:1234'), isTrue);
    expect(corsAllows('http://127.0.0.1:8080'), isTrue);
    expect(corsAllows('http://localhost'), isTrue);
    expect(corsAllows('http://localhost:1234/x'), isFalse);
  });
}
