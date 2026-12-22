import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:test/test.dart';

/// The referee as it's served (gzip for whoever accepts it) and the
/// signing keys it checks tokens against.
void main() {
  group('served', () {
    late HttpServer server;
    late Uri base;

    setUp(() async {
      final referee = Referee(MemoryStore(), rng: Random(1))..sharedTablesUnset = true;
      server = await io.serve(api(referee, const TrustingVerifier()), InternetAddress.loopbackIPv4, 0);
      base = Uri.parse('http://127.0.0.1:${server.port}');
    });

    tearDown(() => server.close(force: true));

    /// One raw call (dart:io would unzip the answer by itself: off here).
    Future<(HttpHeaders, List<int>)> post(String path, {bool gzipOk = true, String origin = ''}) async {
      final client = HttpClient()..autoUncompress = false;
      try {
        final req = await client.postUrl(base.resolve(path));
        req.headers
          ..set('authorization', 'Bearer luca')
          ..set('content-type', 'application/json');
        if (gzipOk) {
          req.headers.set('accept-encoding', 'gzip');
        } else {
          req.headers.removeAll('accept-encoding');
        }
        if (origin.isNotEmpty) req.headers.set('origin', origin);
        req.write(jsonEncode({'name': 'Luca'}));
        final res = await req.close();
        final bytes = await res.fold<List<int>>([], (all, chunk) => all..addAll(chunk));
        return (res.headers, bytes);
      } finally {
        client.close(force: true);
      }
    }

    test('answers are gzipped for a caller that takes gzip, plain for one that does not', () async {
      final (headers, bytes) = await post('/v1/cash');
      expect(headers.value('content-encoding'), 'gzip');
      final lobby = jsonDecode(utf8.decode(gzip.decode(bytes))) as Map;
      expect(lobby['tables'], hasLength(4));
      final plain = utf8.encode(jsonEncode(lobby));
      expect(bytes.length, lessThan(plain.length ~/ 2), reason: '${bytes.length} of ${plain.length} bytes');

      final (plainHeaders, plainBytes) = await post('/v1/cash', gzipOk: false);
      expect(plainHeaders.value('content-encoding'), isNull);
      expect((jsonDecode(utf8.decode(plainBytes)) as Map)['tables'], hasLength(4));
    });

    test('the app (package:http) and a browser read them as before', () async {
      final res = await http.post(
        base.resolve('/v1/parties'),
        headers: {'authorization': 'Bearer luca', 'content-type': 'application/json'},
        body: jsonEncode({'name': 'Luca'}),
      );
      expect(res.statusCode, 200);
      expect((jsonDecode(res.body) as Map)['code'], hasLength(6));
      // A browser's call keeps its CORS headers; an error keeps its status.
      final (headers, bytes) = await post(
        '/v1/parties/nope/check',
        origin: 'https://duel.darkroomcamera.app',
      );
      expect(headers.value('access-control-allow-origin'), 'https://duel.darkroomcamera.app');
      // (A few bytes aren't worth zipping.)
      expect(headers.value('content-encoding'), isNull);
      expect((jsonDecode(utf8.decode(bytes)) as Map)['error'], isA<String>());
      final missing = await http.post(
        base.resolve('/v1/parties/nope/check'),
        headers: {'authorization': 'Bearer x'},
      );
      expect(missing.statusCode, 404);
    });
  });

  group('signing keys', () {
    test('fetched once for everyone asking at once, kept as long as Google says', () async {
      var fetches = 0;
      var now = DateTime.utc(2026, 12, 1);
      final verifier = FirebaseTokenVerifier(
        'demo',
        clock: () => now,
        client: MockClient((_) async {
          fetches++;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return http.Response('{"k1":"cert"}', 200, headers: {'cache-control': 'public, max-age=600'});
        }),
      );
      final all = await Future.wait([for (var i = 0; i < 5; i++) verifier.keys()]);
      expect(all.every((k) => k['k1'] == 'cert'), isTrue);
      expect(fetches, 1);
      now = now.add(const Duration(minutes: 9));
      await verifier.keys();
      expect(fetches, 1);
      now = now.add(const Duration(minutes: 2));
      await verifier.keys();
      expect(fetches, 2);
    });

    test("when Google can't be reached, the keys in hand keep working", () async {
      var down = false, fetches = 0;
      var now = DateTime.utc(2026, 12, 1);
      final verifier = FirebaseTokenVerifier(
        'demo',
        clock: () => now,
        client: MockClient((_) async {
          fetches++;
          if (down) return http.Response('busy', 503);
          return http.Response('{"k1":"cert"}', 200, headers: {'cache-control': 'max-age=600'});
        }),
      );
      // Nothing in hand yet: a failed fetch is a failure.
      down = true;
      await expectLater(verifier.keys(), throwsStateError);
      expect(await verifier.uid('not-a-token'), isNull);
      down = false;
      expect(await verifier.keys(), {'k1': 'cert'});
      // Due again, and Google is down: the old keys, and another try a
      // minute later (not on every call).
      now = now.add(const Duration(minutes: 11));
      down = true;
      final before = fetches;
      expect(await verifier.keys(), {'k1': 'cert'});
      expect(await verifier.keys(), {'k1': 'cert'});
      expect(fetches, before + 1);
      now = now.add(const Duration(seconds: 61));
      down = false;
      await verifier.keys();
      expect(fetches, before + 2);
    });
  });
}
