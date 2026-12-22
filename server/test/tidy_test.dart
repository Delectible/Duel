import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// 1.13's tidy-ups: a light limit on how fast one player may call, typed
/// helper text past the name screen, and moderators told of a new report.
void main() {
  late MemoryStore store;
  late Referee ref;
  late Handler handler;
  late FakePusher pusher;
  var now = DateTime.utc(2026, 12, 22, 12);

  setUp(() {
    now = DateTime.utc(2026, 12, 22, 12);
    store = MemoryStore();
    pusher = FakePusher();
    final out = Outbox(store, pusher, clock: () => now);
    ref = Referee(out, rng: Random(1), clock: () => now);
    final stats = ServerStats(clock: () => now);
    final desk = ModDesk(
      referee: ref,
      browser: MemoryBrowser(store, stats: stats),
      stats: stats,
      passwordHash: PasswordHash.of('open sesame', iterations: 50).toString(),
      clock: () => now,
      autoSweep: false,
    );
    handler = api(
      ref,
      const TrustingVerifier(),
      mod: desk,
      rate: RateLimit(clock: () => now),
    );
  });
  tearDown(() {
    RateLimit.on = true;
    TextScreen.on = true;
    ModPing.on = true;
    NameScreen.shared = NameScreen();
  });

  Future<(int, Doc)> post(String path, String uid, [Doc body = const {}]) async {
    final res = await handler(
      Request(
        'POST',
        Uri.parse('http://referee/v1/$path'),
        headers: {'authorization': 'Bearer $uid'},
        body: jsonEncode(body),
      ),
    );
    return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
  }

  group('rate limit', () {
    test('real play never meets it: a call a second for an hour, and a burst on starting up', () async {
      for (var i = 0; i < 60; i++) {
        expect((await post('friends', 'luca')).$1, 200);
      }
      for (var i = 0; i < 3600; i++) {
        now = now.add(const Duration(seconds: 1));
        expect((await post('friends', 'luca')).$1, 200);
      }
    });

    test('a flood is turned down calmly, only for the one flooding, and passes', () async {
      var refused = 0;
      for (var i = 0; i < 1000; i++) {
        final (s, r) = await post('friends', 'bot');
        if (s == 429) {
          refused++;
          expect(r['slow'], isTrue);
          expect(r['error'], isNot(contains('429')));
        }
      }
      expect(refused, 1000 - 240);
      expect((await post('friends', 'luca')).$1, 200);
      now = now.add(const Duration(seconds: 10));
      expect((await post('friends', 'bot')).$1, 200);
    });

    test('the switch off: no limit', () async {
      RateLimit.on = false;
      for (var i = 0; i < 600; i++) {
        expect((await post('friends', 'bot')).$1, 200);
      }
    });
  });

  group('helper text', () {
    setUp(() => NameScreen.shared = NameScreen(block: ['blorp']));

    test('names and notes the screen turns down are replaced; ids, moves and clean text are not', () {
      final out = TextScreen.screen({
        'op': 'blorp',
        'id': 'blorp',
        'name': 'Blorp',
        'note': 'what a blorp',
        'choices': ['Pizza', 'blorp', 'Tacos'],
        'players': [
          {'id': 'p1', 'name': 'Sam'},
          {'id': 'p2', 'name': 'B L O R P'},
        ],
        'teams': [
          ['Ann', 'blorp'],
        ],
        'angle': 1.5,
      });
      expect(out['op'], 'blorp');
      expect(out['id'], 'blorp');
      expect(out['name'], startsWith('Player '));
      expect(out['note'], TextScreen.hidden);
      expect(out['choices'], ['Pizza', TextScreen.hidden, 'Tacos']);
      expect((out['players']! as List)[0], {'id': 'p1', 'name': 'Sam'});
      expect(((out['players']! as List)[1] as Map)['name'], startsWith('Player '));
      expect(out['teams'], [
        ['Ann', TextScreen.hidden],
      ]);
      expect(out['angle'], 1.5);
    });

    test("the spinner's choices reach the party screened", () async {
      // (The moderators' own blocked words, as every call picks them up.)
      await store.transaction(
        (tx) async => tx.set('config/moderation', {
          'words': ['blorp'],
        }),
      );
      final party = (await post('parties', 'luca', {'name': 'Luca'})).$2;
      await post('parties/join', 'sam', {'name': 'Sam', 'code': party['code']});
      final (s, r) = await post('tools/${party['id']}', 'luca', {
        'tool': 'wheel',
        'state': {
          'choices': ['Pizza', 'blorp'],
          'spin': 3,
        },
      });
      expect(s, 200);
      expect((r['wheel']! as Map)['choices'], ['Pizza', TextScreen.hidden]);
      expect((store.docs['tools/${party['id']}']!['wheel']! as Map)['choices'], ['Pizza', TextScreen.hidden]);
    });
  });

  group('a new report', () {
    Future<Doc> together() async {
      await post('mod/register', 'rae', {'password': 'open sesame', 'name': 'Rae'});
      await post('hello', 'rae', {'name': 'Rae', 'installId': 'install-rae-1', 'fcm': 'token-rae'});
      final party = (await post('parties', 'luca', {'name': 'Luca'})).$2;
      for (final uid in ['sam', 'kim']) {
        await post('parties/join', uid, {'name': uid, 'code': party['code']});
      }
      return party;
    }

    Doc about(String uid, Doc party) => {
      'uid': uid,
      'reason': 'play',
      'where': {'kind': 'party', 'id': party['id']},
    };

    test('buzzes the moderators once, saying where and not who; a burst is one buzz', () async {
      final party = await together();
      expect((await post('report', 'luca', about('sam', party))).$1, 200);
      await Future<void>.delayed(Duration.zero);
      final sent = pusher.sent.where((s) => s.push.data['kind'] == 'report').toList();
      expect(sent, hasLength(1));
      expect(sent.single.token, 'token-rae');
      expect(sent.single.push.body, contains('Party ${party['code']}'));
      expect(sent.single.push.body, isNot(contains('sam')));
      await post('report', 'luca', about('kim', party));
      await post('report', 'kim', about('sam', party));
      await Future<void>.delayed(Duration.zero);
      expect(pusher.sent.where((s) => s.push.data['kind'] == 'report'), hasLength(1));
      now = now.add(const Duration(minutes: 11));
      await post('report', 'sam', about('kim', party));
      await Future<void>.delayed(Duration.zero);
      expect(pusher.sent.where((s) => s.push.data['kind'] == 'report'), hasLength(2));
    });

    test('the switch off: the desk only', () async {
      ModPing.on = false;
      final party = await together();
      await post('report', 'luca', about('sam', party));
      await Future<void>.delayed(Duration.zero);
      expect(pusher.sent.where((s) => s.push.data['kind'] == 'report'), isEmpty);
    });
  });
}
