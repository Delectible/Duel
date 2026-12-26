import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duel/core/online/firebase_backend.dart';
import 'package:duel/core/online/link_stats.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/referee_client_io.dart';
import 'package:duel/core/online/referee_http.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The wire to the referee: a call that fails on the way is sent again
/// only when twice does nothing twice; everything else goes once.
void main() {
  /// A referee whose first [drop] requests fail as [how] says.
  ({RefereeHttp wire, List<String> seen, List<Duration> pauses, LinkStats stats}) referee({
    int drop = 0,
    Object Function()? how,
    int status = 200,
    String body = '{"ok":true}',
    Duration timeout = const Duration(seconds: 20),
  }) {
    final seen = <String>[], pauses = <Duration>[];
    final stats = LinkStats();
    var n = 0;
    final client = MockClient((q) async {
      seen.add(q.url.path);
      if (n++ < drop) {
        final e = how?.call();
        if (e is http.Response) return e;
        throw e ?? const SocketException('Connection reset by peer');
      }
      return http.Response(body, status);
    });
    final wire = RefereeHttp(
      'https://referee.test',
      client: client,
      timeout: timeout,
      pause: (d) async => pauses.add(d),
      random: Random(1),
      stats: stats,
    );
    return (wire: wire, seen: seen, pauses: pauses, stats: stats);
  }

  test('what may be sent twice: asking, check-ins, guarded moves; never what acts', () {
    for (final p in [
      '/v1/matches/m1/get',
      '/v1/matches/m1/move',
      '/v1/matches/m1/timeout',
      '/v1/matches/m1/rejoin',
      '/v1/matches/m1/away',
      '/v1/parties/p1/check',
      '/v1/cash',
      '/v1/cash/low/tick',
      '/v1/cash/low/move',
      '/v1/bj',
      '/v1/bj/t1/tick',
      '/v1/bj/t1/move',
      '/v1/hello',
      '/v1/wallet',
      '/v1/gift',
      '/v1/gift/take',
      '/v1/friends',
      '/v1/devices',
      '/v1/profile/get',
    ]) {
      expect(RefereeHttp.repeatable(p), isTrue, reason: p);
    }
    for (final p in [
      '/v1/parties',
      '/v1/parties/join',
      '/v1/parties/p1/start',
      '/v1/parties/p1/vote',
      '/v1/parties/p1/leave',
      '/v1/parties/p1/end',
      '/v1/matches/m1/forfeit',
      '/v1/matches/m1/rematch',
      '/v1/matches/m1/end',
      '/v1/matches/m1/decide',
      '/v1/cash/low/sit',
      '/v1/cash/low/topup',
      '/v1/cash/low/leave',
      '/v1/cash/low/say',
      '/v1/bj/t1/sit',
      '/v1/bj/t1/bet',
      '/v1/bj/t1/refill',
      '/v1/friends/add',
      '/v1/friends/remove',
      '/v1/invite',
      '/v1/profile',
      '/v1/link/start',
      '/v1/link/claim',
      '/v1/devices/remove',
      '/v1/report',
      '/v1/mod/people',
      '/v1/chips/p1',
      '/v1/tools/p1',
      '/v1/deck/p1',
      '/v1/boards/p1',
      '/v1/restore',
    ]) {
      expect(RefereeHttp.repeatable(p), isFalse, reason: p);
    }
  });

  test('a dropped connection: a check-in goes again and the caller never hears of it', () async {
    final r = referee(drop: 1);
    expect(await r.wire.post('/v1/parties/p1/check', const {}, token: 't'), {'ok': true});
    expect(r.seen, hasLength(2));
    expect(r.pauses, hasLength(1));
    expect(r.pauses.single.inMilliseconds, inInclusiveRange(100, 300));
    expect(r.stats.calls, 1);
    expect(r.stats.retried, 1);
    expect(r.stats.failed, 0);
  });

  test('three tries at most, the third after a longer pause; then the failure as it came', () async {
    final r = referee(drop: 9);
    await expectLater(
      r.wire.post('/v1/matches/m1/get', const {}, token: 't'),
      throwsA(isA<SocketException>()),
    );
    expect(r.seen, hasLength(3));
    expect(r.pauses, hasLength(2));
    expect(r.pauses[1], greaterThanOrEqualTo(const Duration(milliseconds: 300)));
    expect(r.pauses[1], lessThanOrEqualTo(const Duration(milliseconds: 900)));
    expect(r.stats.failed, 1);
  });

  test('what acts is sent once: a dropped "start" is the caller\'s to decide', () async {
    final r = referee(drop: 1);
    await expectLater(
      r.wire.post('/v1/parties/p1/start', const {'game': 'row'}, token: 't'),
      throwsA(isA<SocketException>()),
    );
    expect(r.seen, hasLength(1));
    expect(r.pauses, isEmpty);
  });

  test('an instance starting (503) is asked again; the referee\'s own no is not', () async {
    final starting = referee(drop: 1, how: () => http.Response('Service Unavailable', 503));
    expect(await starting.wire.post('/v1/hello', const {}, token: 't'), {'ok': true});
    expect(starting.seen, hasLength(2));

    final no = referee(status: 409, body: jsonEncode({'error': 'Out of date: the game moved on'}));
    await expectLater(
      no.wire.post('/v1/matches/m1/move', const {'version': 3, 'move': {}}, token: 't'),
      throwsA(
        isA<OnlineError>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.message, 'message', 'Out of date: the game moved on'),
      ),
    );
    expect(no.seen, hasLength(1), reason: 'an answer is an answer');
    expect(no.stats.failed, 0);
  });

  test('slow is not dropped: a try that times out is not sent again', () async {
    final r = referee(drop: 1, how: () => TimeoutException('slow'));
    await expectLater(r.wire.post('/v1/hello', const {}, token: 't'), throwsA(isA<TimeoutException>()));
    expect(r.seen, hasLength(1));
  });

  test('no answer for a while: asked again beside the first, and the first answer counts', () async {
    // The first request sits on a dead connection; the second gets through.
    var n = 0;
    final stats = LinkStats();
    final dead = Completer<http.Response>();
    final wire = RefereeHttp(
      'https://referee.test',
      client: MockClient((q) => n++ == 0 ? dead.future : Future.value(http.Response('{"n":2}', 200))),
      timeout: const Duration(milliseconds: 400),
      patience: const Duration(milliseconds: 40),
      stats: stats,
    );
    final t = Stopwatch()..start();
    expect(await wire.post('/v1/matches/m1/move', const {}, token: 't'), {'n': 2});
    expect(t.elapsedMilliseconds, lessThan(300), reason: 'not the whole time-out');
    expect(n, 2);
    expect(stats.retried, 1);

    // Slow, not dead: the first answers after the second was sent, and counts.
    n = 0;
    final slow = Completer<http.Response>();
    final wire2 = RefereeHttp(
      'https://referee.test',
      client: MockClient((q) => n++ == 0 ? slow.future : Completer<http.Response>().future),
      timeout: const Duration(milliseconds: 400),
      patience: const Duration(milliseconds: 40),
      stats: LinkStats(),
    );
    final answer = wire2.post('/v1/hello', const {}, token: 't');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    slow.complete(http.Response('{"n":1}', 200));
    expect(await answer, {'n': 1});
    expect(n, 2);

    // What acts is never asked twice, however slow.
    n = 0;
    final wire3 = RefereeHttp(
      'https://referee.test',
      client: MockClient((q) {
        n++;
        return Completer<http.Response>().future;
      }),
      timeout: const Duration(milliseconds: 150),
      patience: const Duration(milliseconds: 40),
      stats: LinkStats(),
    );
    await expectLater(
      wire3.post('/v1/parties/p1/start', const {}, token: 't'),
      throwsA(isA<TimeoutException>()),
    );
    expect(n, 1);
  });

  test('the sign-in goes with every try, as JSON', () async {
    final heads = <Map<String, String>>[];
    final wire = RefereeHttp(
      'https://referee.test',
      client: MockClient((q) async {
        heads.add(q.headers);
        expect(jsonDecode(q.body), {'here': true});
        return http.Response('{}', 200);
      }),
    );
    await wire.post('/v1/cash/low/tick', const {'here': true}, token: 'abc');
    expect(heads.single['authorization'], 'Bearer abc');
    expect(heads.single['content-type'], startsWith('application/json'));
  });

  test('a page that is not the referee\'s JSON is a problem with words, not a crash', () async {
    final r = referee(body: '<html>oops</html>');
    await expectLater(
      r.wire.post('/v1/parties', const {}, token: 't'),
      throwsA(isA<OnlineError>().having((e) => e.message, 'message', contains('server had a problem'))),
    );
  });

  test(
    'the wake-up ping: GET /health, no sign-in, nothing in it; a failure is the caller\'s to shrug off',
    () async {
      final asked = <http.Request>[];
      var status = 200;
      final stats = LinkStats();
      final wire = RefereeHttp(
        'https://referee.test',
        client: MockClient((q) async {
          asked.add(q);
          return http.Response('ok', status);
        }),
        stats: stats,
      );
      await wire.ping();
      expect(asked.single.method, 'GET');
      expect(asked.single.url.path, '/health');
      expect(asked.single.headers.containsKey('authorization'), isFalse);
      expect(asked.single.body, isEmpty);
      expect(stats.pings, 1);
      expect(stats.calls, 0, reason: 'not a call: the debug report counts it apart');
      status = 503;
      await expectLater(wire.ping(), throwsStateError);
    },
  );

  test('phones keep the connection to the referee open between check-ins (20 s apart)', () {
    // dart:io's own 15 s would drop it before the next tick, and the wake-up
    // ping's handshake would be thrown away before the tap it was for.
    expect(refereeIdle, greaterThan(const Duration(seconds: 20)));
    expect(refereeIdle, lessThanOrEqualTo(const Duration(seconds: 60)));
    final c = refereeClient();
    expect(c, isA<http.Client>());
    c.close();
  });

  test('live documents are counted while listened to, and let go when cancelled or done', () async {
    final stats = LinkStats();
    final a = StreamController<int>(), b = StreamController<int>();
    final subA = FirebaseBackend.counted(a.stream, stats).listen((_) {});
    FirebaseBackend.counted(b.stream, stats).listen((_) {});
    expect(stats.listening, 2);
    await subA.cancel();
    expect(stats.listening, 1);
    await a.close();
    await b.close();
    await Future<void>.delayed(Duration.zero);
    expect(stats.listening, 0);
    expect(stats.mostListening, 2);
    expect(a.hasListener, isFalse, reason: 'cancelling reaches the source');
  });
}
