import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_server/duel_server.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Usage numbers made up for the tests.
class FakeUsage implements UsageSource {
  FakeUsage(this.use);
  CloudUsage use;
  Object? fail;
  var calls = 0;

  @override
  Future<CloudUsage> fetch(DateTime now) async {
    calls++;
    if (fail != null) throw fail!;
    return use;
  }
}

/// A synced account with [stats]: game -> [finished, won, pips].
Map<String, Object?> played(Map<String, List<int>> stats) => {
  'version': 1,
  'data': jsonEncode({
    'stats': {
      for (final MapEntry(key: g, value: [p, w, n]) in stats.entries)
        g: {'p': p, 'w': w, 'l': p - w, 't': 0, 'n': n},
    },
  }),
};

void main() {
  const password = 'correct horse battery staple';
  const luca = Player(uid: 'luca', name: 'Luca'), sam = Player(uid: 'sam', name: 'Sam');
  late MemoryStore store;
  late Referee ref;
  late ModDesk desk;
  late Handler handler;
  late FakeUsage usage;
  late DateTime now;

  setUp(() async {
    // 2026-12-15 20:00 UTC = noon Pacific (standard time).
    now = DateTime.utc(2026, 12, 15, 20);
    store = MemoryStore();
    final stats = ServerStats(clock: () => now, env: const {'K_REVISION': 'duel-referee-00042'});
    ref = Referee(CountingStore(store, stats), rng: Random(5), clock: () => now);
    usage = FakeUsage(CloudUsage(days: {}));
    desk = ModDesk(
      referee: ref,
      browser: MemoryBrowser(store, stats: stats),
      stats: stats,
      usage: usage,
      passwordHash: PasswordHash.of(password, iterations: 50).toString(),
      clock: () => now,
      autoSweep: false,
    );
    handler = api(ref, const TrustingVerifier(), mod: desk);
  });

  Future<(int, Map<String, Object?>)> post(String what, {String? as, Object? body}) async {
    final res = await handler(
      Request(
        'POST',
        Uri.parse('http://referee/v1/mod/$what'),
        headers: {if (as != null) 'authorization': 'Bearer $as'},
        body: body == null ? '' : jsonEncode(body),
      ),
    );
    return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
  }

  Future<void> becomeMod(String uid, {String name = 'Mod'}) async {
    final (status, _) = await post('register', as: uid, body: {'password': password, 'name': name});
    expect(status, 200);
  }

  Future<int> balance(String uid) async => (await store.get('wallets/$uid'))!['balance']! as int;

  Future<List<Map<String, Object?>>> log() async => [
    for (final e in store.docs.entries)
      if (e.key.startsWith('modlog/')) e.value,
  ]..sort((a, b) => (a['at']! as int).compareTo(b['at']! as int));

  /// A party of Luca and Sam playing Four in a Row for [stake].
  Future<(String party, String match)> game({int stake = 50}) async {
    final party = await ref.createParty(luca);
    await ref.joinParty(sam, party['code']! as String);
    for (final p in [luca, sam]) {
      await ref.wallet(p, carry: 1000);
    }
    final m = await ref.startMatch(luca, party['id']! as String, 'connect4', stake: stake);
    return (party['id']! as String, m['id']! as String);
  }

  group('the password', () {
    test('PBKDF2-HMAC-SHA256 matches the RFC 7914 test vector', () {
      final out = pbkdf2Sha256(utf8.encode('passwd'), utf8.encode('salt'), 1, 64);
      expect(
        out.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        '55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc'
        '49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783',
      );
    });

    test("the built-in hash parses; a hash checks its own password and nobody else's", () async {
      final h = PasswordHash.parse(modPasswordHash);
      expect(h.iterations, 200000);
      expect(h.salt, hasLength(16));
      expect(h.hash, hasLength(32));
      final mine = PasswordHash.of('hunter2', iterations: 10);
      expect(await mine.check('hunter2'), isTrue);
      expect(await mine.check('hunter3'), isFalse);
      expect(PasswordHash.parse('$mine').hash, mine.hash);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 3]), isTrue);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 4]), isFalse);
      expect(constantTimeEquals([1, 2], [1, 2, 0]), isFalse);
    });

    test('wrong tries double the wait for that player, and many from anyone slow everyone', () {
      final limit = AttemptLimiter(clock: () => now);
      expect(limit.begin('a'), isNull);
      limit.done('a', ok: false);
      expect(limit.begin('a'), const Duration(seconds: 1));
      now = now.add(const Duration(seconds: 1));
      expect(limit.begin('a'), isNull);
      limit.done('a', ok: false);
      now = now.add(const Duration(seconds: 1));
      expect(limit.begin('a'), const Duration(seconds: 1), reason: '2 s after the second');
      now = now.add(const Duration(seconds: 1));
      expect(limit.begin('a'), isNull);
      expect(limit.begin('a'), isNotNull, reason: 'one check at a time');
      limit.done('a', ok: true);
      expect(limit.begin('a'), isNull, reason: 'right: the slate is clean');
      limit.done('a', ok: true);

      final everyone = AttemptLimiter(clock: () => now);
      for (var i = 0; i < AttemptLimiter.globalFree; i++) {
        expect(everyone.begin('p$i'), isNull);
        everyone.done('p$i', ok: false);
      }
      expect(everyone.begin('fresh'), isNotNull, reason: 'too many wrong tries overall');
      now = now.add(const Duration(seconds: 2));
      expect(everyone.begin('fresh'), isNull);
    });

    test('the list of who guessed wrong stays small, whatever is thrown at it', () {
      var now = DateTime(2026);
      final limit = AttemptLimiter(clock: () => now);
      // A few a day for a year: day-old ones go.
      for (var day = 0; day < 365; day++) {
        for (var i = 0; i < 3; i++) {
          limit.done('d$day-$i', ok: false);
        }
        now = now.add(const Duration(days: 1));
      }
      expect(limit.remembered, lessThanOrEqualTo(AttemptLimiter.trimAt + 1));
      // A flood within one day: capped.
      for (var i = 0; i < AttemptLimiter.maxPlayers * 3; i++) {
        limit.done('f$i', ok: false);
      }
      expect(limit.remembered, lessThanOrEqualTo(AttemptLimiter.maxPlayers));
      // And the newest is still remembered (it waits its turn).
      expect(limit.begin('f${AttemptLimiter.maxPlayers * 3 - 1}'), isNotNull);
    });
  });

  group('access', () {
    test('register: wrong password, then wait, then right; the device is a moderator from then on', () async {
      final (s0, _) = await post('register', body: {'password': password});
      expect(s0, 401);
      final (s1, e1) = await post('register', as: 'luca', body: {'password': 'nope'});
      expect(s1, 403);
      expect(e1['error'], contains('not the password'));
      final (s2, e2) = await post('register', as: 'luca', body: {'password': password});
      expect(s2, 429, reason: 'backing off, even with the right one');
      expect(e2['error'], contains('Wait'));
      expect(store.docs['mods/luca'], isNull);
      now = now.add(const Duration(seconds: 2));
      final (s3, me) = await post('register', as: 'luca', body: {'password': password, 'name': 'Luca'});
      expect(s3, 200);
      expect(me['mod'], isTrue);
      expect(store.docs['mods/luca'], containsPair('name', 'Luca'));
      final (s4, again) = await post('me', as: 'luca');
      expect(s4, 200);
      expect(again['name'], 'Luca');
      expect((await log()).single['kind'], 'register');
    });

    test('every moderator call is refused to players who are not moderators', () async {
      await becomeMod('luca');
      for (final what in [
        'me',
        'overview',
        'parties',
        'usage',
        'server',
        'live',
        'players',
        'player',
        'tables',
        'admin',
        'action',
      ]) {
        final (status, body) = await post(what, as: 'sam', body: {'uid': 'luca', 'kind': 'endMatch'});
        expect(status, 403, reason: what);
        expect(body['error'], 'Moderators only');
        final (anon, _) = await post(what, body: {});
        expect(anon, 401, reason: what);
      }
      final (s, _) = await post('nonsense', as: 'luca');
      expect(s, 404);
    });

    test('a moderator revokes another; the revoked one is refused at once', () async {
      await becomeMod('luca', name: 'Luca');
      await becomeMod('sam', name: 'Sam');
      final (_, admin) = await post('admin', as: 'luca');
      expect([for (final m in admin['mods']! as List) (m as Map)['name']], ['Luca', 'Sam']);
      final (s, _) = await post('action', as: 'luca', body: {'kind': 'revokeMod', 'uid': 'sam'});
      expect(s, 200);
      expect(store.docs['mods/sam'], isNull);
      final (s2, _) = await post('usage', as: 'sam');
      expect(s2, 403);
      expect((await log()).last, allOf(containsPair('kind', 'revokeMod'), containsPair('target', 'sam')));
    });
  });

  group('actions', () {
    setUp(() => becomeMod('mod', name: 'Mo'));

    test('end a live game: stakes back, as when the host ends it; logged', () async {
      final (_, match) = await game();
      expect(await balance('luca'), 950);
      final (s, r) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'endMatch', 'match': match, 'reason': 'stuck'},
      );
      expect(s, 200);
      expect(r['ended'], isTrue);
      expect(store.docs['matches/$match']!['status'], 'over');
      expect(await balance('luca'), 1000);
      expect(await balance('sam'), 1000);
      final entry = (await log()).last;
      expect(
        entry,
        allOf(containsPair('kind', 'endMatch'), containsPair('by', 'mod'), containsPair('byName', 'Mo')),
      );
      expect(entry['reason'], 'stuck');
    });

    test('end a party: its game ends (stakes back) and the party and its code are gone', () async {
      final (party, match) = await game();
      final code = store.docs['parties/$party']!['code'];
      final (s, _) = await post('action', as: 'mod', body: {'kind': 'endParty', 'party': party});
      expect(s, 200);
      expect(store.docs['parties/$party'], isNull);
      expect(store.docs['codes/$code'], isNull);
      expect(store.docs['matches/$match']!['status'], 'over');
      expect(await balance('sam'), 1000);
    });

    test('kick a member: out of the party, as if they left', () async {
      final party = await ref.createParty(luca);
      await ref.joinParty(sam, party['code']! as String);
      final (s, _) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'kick', 'party': party['id'], 'uid': 'sam'},
      );
      expect(s, 200);
      expect(store.docs['parties/${party['id']}']!['members'], ['luca']);
      final (s2, e) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'kick', 'party': party['id'], 'uid': 'sam'},
      );
      expect(s2, 404, reason: e['error'] as String);
    });

    test('stand a player up from a blackjack table and a cash table: chips back', () async {
      await ref.wallet(luca, carry: 3000);
      await ref.bjSit(luca, 'main');
      var (s, _) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'standUp', 'table': 'bj:main', 'uid': 'luca'},
      );
      expect(s, 200);
      expect(
        ((store.docs['bj/main']!['seats']! as List).whereType<Map<Object?, Object?>>()).map((x) => x['id']),
        isNot(contains('luca')),
      );
      expect(await balance('luca'), 3000);

      await ref.cashSit(luca, 'kitchen', 1000);
      expect(await balance('luca'), 2000);
      (s, _) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'standUp', 'table': 'cash:kitchen', 'uid': 'luca'},
      );
      expect(s, 200);
      final seat = (store.docs['cash/kitchen']!['seats']! as List).whereType<Map<Object?, Object?>>().where(
        (x) => x['id'] == 'luca',
      );
      // Mid-hand: standing up once it's over (folded now); else gone already.
      expect(seat.isEmpty || seat.single['leaving'] == true, isTrue);
      final (s2, _) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'standUp', 'table': 'cash:kitchen', 'uid': 'zed'},
      );
      expect(s2, 404);
    });

    test('reset a stuck cash table: the hand is called off, everyone gets their chips back', () async {
      await ref.wallet(luca, carry: 3000);
      await ref.cashSit(luca, 'kitchen', 1000);
      expect(store.docs['cash/kitchen']!['hand'], isNotNull);
      final (s, r) = await post('action', as: 'mod', body: {'kind': 'resetTable', 'table': 'cash:kitchen'});
      expect(s, 200);
      expect(r['stoodUp'], ['luca']);
      final t = store.docs['cash/kitchen']!;
      expect(t['hand'], isNull);
      expect(
        (t['seats']! as List).whereType<Map<Object?, Object?>>().where((x) => x['id'] == 'luca'),
        isEmpty,
      );
      expect(await balance('luca'), 3000);
      expect(store.docs['here/cash.kitchen'], isNull);
    });

    test('reset a blackjack table: everyone stood up', () async {
      await ref.wallet(luca, carry: 3000);
      await ref.bjSit(luca, 'corner');
      await ref.bjBet(luca, 'corner', 10);
      final (s, r) = await post('action', as: 'mod', body: {'kind': 'resetTable', 'table': 'bj:corner'});
      expect(s, 200);
      expect(r['stoodUp'], ['luca']);
      final t = store.docs['bj/corner']!;
      expect((t['seats']! as List).whereType<Map<Object?, Object?>>().where((x) => x['id'] != null), isEmpty);
      expect(t['phase'], anyOf('idle', 'done'));
      final (bad, _) = await post('action', as: 'mod', body: {'kind': 'resetTable', 'table': 'pool:1'});
      expect(bad, 400);
    });

    test('adjust a wallet: needs a reason; logged with it', () async {
      await ref.wallet(luca, carry: 100);
      var (s, e) = await post('action', as: 'mod', body: {'kind': 'wallet', 'uid': 'luca', 'delta': 500});
      expect(s, 400, reason: e['error'] as String);
      (s, e) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'wallet', 'uid': 'luca', 'delta': 500, 'reason': 'lost a pot to a bug'},
      );
      expect(s, 200);
      expect(e['balance'], 600);
      expect(await balance('luca'), 600);
      expect((await log()).last, containsPair('reason', 'lost a pot to a bug'));
      (s, e) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'wallet', 'uid': 'nobody', 'delta': 5, 'reason': 'x'},
      );
      expect(s, 404);
    });

    test('maintenance: with new games paused nothing new starts and the message says why', () async {
      final party = await ref.createParty(luca);
      await ref.joinParty(sam, party['code']! as String);
      final (s, _) = await post(
        'action',
        as: 'mod',
        body: {'kind': 'notice', 'message': 'Back in 10 minutes', 'paused': true},
      );
      expect(s, 200);
      expect(store.docs['config/notice'], containsPair('paused', true));
      await expectLater(
        ref.startMatch(luca, party['id']! as String, 'connect4'),
        throwsA(isA<RefereeError>().having((e) => e.message, 'message', 'Back in 10 minutes')),
      );
      await ref.wallet(luca, carry: 3000);
      await expectLater(ref.cashSit(luca, 'kitchen', 1000), throwsA(isA<RefereeError>()));
      await expectLater(ref.bjSit(luca, 'main'), throwsA(isA<RefereeError>()));
      final (_, admin) = await post('admin', as: 'mod');
      expect(admin['notice'], containsPair('message', 'Back in 10 minutes'));
      await post('action', as: 'mod', body: {'kind': 'notice', 'message': '', 'paused': false});
      expect(store.docs['config/notice'], isNull);
      expect(await ref.startMatch(luca, party['id']! as String, 'connect4'), containsPair('status', 'live'));
    });

    test('clear lingering: games and parties untouched for N hours end (stakes back)', () async {
      final (oldParty, oldMatch) = await game();
      now = now.add(const Duration(hours: 7));
      final fresh = await ref.createParty(const Player(uid: 'kim', name: 'Kim'));
      final (_, tables) = await post('tables', as: 'mod', body: {'hours': 6});
      final parties = {for (final p in tables['parties']! as List) (p as Map)['id']: p};
      expect(parties[oldParty]!['lingering'], isTrue);
      expect(parties[oldParty]!['live'], 'connect4');
      expect(parties[fresh['id']]!['lingering'], isFalse);
      final m = (tables['matches']! as List).single as Map;
      expect(m, allOf(containsPair('stuck', true), containsPair('lingering', true)));
      expect(tables['lingeringParties'], 1);
      expect(tables['liveCount'], 1);
      expect((tables['cash']! as List), hasLength(CashStake.values.length));

      final (s, r) = await post('action', as: 'mod', body: {'kind': 'clearLingering', 'hours': 6});
      expect(s, 200);
      expect(r, allOf(containsPair('games', 1), containsPair('parties', 1)));
      expect(store.docs['matches/$oldMatch']!['status'], 'over');
      expect(store.docs['parties/$oldParty'], isNull);
      expect(store.docs['parties/${fresh['id']}'], isNotNull);
      expect(await balance('luca'), 1000);
    });

    test('the sweep: idle parties and games close after an hour, used ones stay', () async {
      Future<void> put(String path, Map<String, Object?> doc) =>
          store.transaction((tx) async => tx.set(path, doc));
      // A party whose game sat still, one with a member looking at it, a
      // fresh one, and a scoreboard whose party has gone.
      final (idleParty, idleMatch) = await game();
      final watched = await ref.createParty(const Player(uid: 'kim', name: 'Kim'));
      await put('boards/gone', {'expireAt': now.add(Referee.partyLife)});
      await put('cash/${CashStake.values.first.name}/hands/left', {'no': 3, 'cards': <String>[]});
      now = now.add(const Duration(minutes: 70));
      await put('players/kim', {
        'name': 'Kim',
        'seen': now.millisecondsSinceEpoch - 60000,
        'doing': {'kind': 'party', 'id': watched['id']},
      });
      final fresh = await ref.createParty(const Player(uid: 'ann', name: 'Ann'));

      // (Signed in, since 1.13.)
      expect((await handler(Request('POST', Uri.parse('http://referee/v1/sweep')))).statusCode, 401);
      final r = await handler(
        Request('POST', Uri.parse('http://referee/v1/sweep'), headers: {'authorization': 'Bearer ann'}),
      );
      expect(r.statusCode, 200);
      final out = jsonDecode(await r.readAsString()) as Map;
      expect(out, allOf(containsPair('swept', true), containsPair('games', 1), containsPair('parties', 1)));
      expect(store.docs['matches/$idleMatch']!['status'], 'over');
      expect(store.docs['parties/$idleParty'], isNull);
      expect(store.docs['parties/${watched['id']}'], isNotNull);
      expect(store.docs['parties/${fresh['id']}'], isNotNull);
      expect(store.docs['boards/gone'], isNull);
      expect(store.docs['cash/${CashStake.values.first.name}/hands/left'], isNull);
      expect(await balance('luca'), 1000);
      // What it did is kept for the overview.
      expect(store.docs['sweeps/last'], {
        'at': now.millisecondsSinceEpoch,
        'result': allOf(containsPair('games', 1), containsPair('parties', 1), containsPair('hands', 1)),
      });

      // At most hourly, whoever asks.
      expect(await desk.sweep(), containsPair('swept', false));
      now = now.add(ModDesk.sweepEvery);
      expect(await desk.sweep(), containsPair('swept', true));

      // No scheduler: a phone's hello an hour on sweeps by itself.
      final auto = api(
        ref,
        const TrustingVerifier(),
        mod: ModDesk(referee: ref, browser: MemoryBrowser(store), clock: () => now),
      );
      await put('boards/gone2', {'expireAt': now.add(Referee.partyLife)});
      now = now.add(ModDesk.sweepEvery + const Duration(minutes: 1));
      final hello = await auto(
        Request(
          'POST',
          Uri.parse('http://referee/v1/hello'),
          headers: {'authorization': 'Bearer kim'},
          body: jsonEncode({'name': 'Kim'}),
        ),
      );
      expect(hello.statusCode, 200);
      expect(store.docs['boards/gone2'], isNull);
    });

    test('one-visit players (pre-launch robots) are forgotten a week later; others stay', () async {
      Future<void> put(String path, Map<String, Object?> doc) =>
          store.transaction((tx) async => tx.set(path, doc));
      final t = now.millisecondsSinceEpoch;
      Map<String, Object?> player(String name, int first, int seen) => {
        'name': name,
        'seen': seen,
        'devices': {
          'i-$name': {'platform': 'android', 'added': first, 'seen': seen},
        },
      };
      await put('players/robot', player('Alex', t, t + 600000));
      // (Opening Duel gives every robot 50 pips.)
      await put('wallets/robot', {'balance': 150});
      await put(
        'profiles/robot',
        played({
          'daily': [0, 0, 50],
        }),
      );
      await put('players/winner', player('The B', t, t + 240000));
      await put(
        'profiles/winner',
        played({
          'daily': [0, 0, 50],
          'crazy8': [1, 1, 205],
        }),
      );
      await put('players/loser', player('Jo', t, t + 240000));
      await put(
        'profiles/loser',
        played({
          'daily': [0, 0, 50],
          'gofish': [1, 0, -20],
        }),
      );
      await put('players/once', player('Vi', t, t + 240000));
      await put(
        'profiles/once',
        played({
          'daily': [0, 0, 50],
          'connect4': [1, 0, 0],
        }),
      );
      await put('players/unsynced', player('Mo', t, t + 240000));
      await put('wallets/unsynced', {'balance': 355});
      await put('players/regular', player('Sam', t, t + 3 * 3600000));
      await put('players/friendly', player('Kai', t, t + 600000));
      await put('friends/friendly', {
        'list': {'regular': true},
      });
      await put('players/seated', {
        ...player('Bo', t, t + 600000),
        'at': {'kind': 'cash', 'id': 'micro'},
      });
      await put('cash/micro', {
        'seats': [
          null,
          {'id': 'seated'},
        ],
      });
      // Vanished from a table and a party that have both moved on since.
      await put('players/ghost', {
        ...player('Al', t, t + 600000),
        'at': {'kind': 'cash', 'id': 'micro'},
        'party': 'ended',
      });
      await put('players/player', {...player('Di', t, t + 600000), 'human': 60});
      await put('players/backed', {
        ...player('Lu', t, t + 600000),
        'games': {'play': 'link'},
      });
      now = now.add(const Duration(hours: 3, minutes: 5));
      expect(await desk.sweep(), containsPair('visitors', 0), reason: 'not gone a week yet');
      expect(store.docs['players/robot'], isNotNull);

      now = now.add(const Duration(days: 7, hours: 1));
      expect(await desk.sweep(), containsPair('visitors', 2));
      expect(store.docs['players/robot'], isNull);
      expect(store.docs['players/ghost'], isNull);
      expect(store.docs['wallets/robot'], isNull);
      for (final kept in [
        'regular',
        'friendly',
        'seated',
        'player',
        'backed',
        'winner',
        'loser',
        'once',
        'unsynced',
      ]) {
        expect(store.docs['players/$kept'], isNotNull, reason: kept);
      }
    });

    test('a party with no expiry (never auto-deleted) is listed and the sweep closes it', () async {
      await store.transaction(
        (tx) async => tx.set('parties/old', {
          'id': 'old',
          'code': 'OLDONE',
          'host': 'zed',
          'members': ['zed'],
          'names': {'zed': 'Zed'},
        }),
      );
      final fresh = await ref.createParty(const Player(uid: 'ann', name: 'Ann'));
      final tab = await desk.partiesTab(hours: 1);
      expect(tab['partyCount'], 2);
      final listed = {for (final p in tab['parties']! as List) (p as Map)['id']: p};
      expect(listed.keys, unorderedEquals(['old', fresh['id']]));
      expect(listed['old'], containsPair('lingering', true));

      expect(await desk.sweep(), allOf(containsPair('swept', true), containsPair('parties', 1)));
      expect(store.docs['parties/old'], isNull);
      expect(store.docs['parties/${fresh['id']}'], isNotNull);
    });

    test('touched by a hand once: that stays, whatever later hellos say', () async {
      Future<Object?> hello(String? touch) async {
        await ref.hello(const Player(uid: 'tia', name: 'Tia'), {'installId': 'p', 'touch': ?touch});
        return store.docs['players/tia']!['touch'];
      }

      expect(await hello(null), isNull);
      expect(await hello('sent'), 'sent');
      expect(await hello('nonsense'), 'sent');
      expect(await hello('hand'), 'hand');
      expect(await hello('sent'), 'hand');
      expect(await hello(null), 'hand');
    });

    test('is it a person? likely bots are marked, filtered and removed', () async {
      final t = now.millisecondsSinceEpoch;
      const h = 3600000;
      Future<void> put(String path, Map<String, Object?> doc) =>
          store.transaction((tx) async => tx.set(path, doc));
      Map<String, Object?> player(int first, int seen, [Map<String, Object?> more = const {}]) => {
        'name': 'Li',
        'created': t - first * h,
        'seen': t - seen * h,
        'platform': 'android',
        ...more,
      };
      await put('players/back', player(80, 2));
      await put('players/pal', player(80, 79));
      await put('friends/pal', {
        'list': {'back': 1},
      });
      await put('players/gamer', player(80, 79, {'human': 70, 'platform': 'ios'}));
      await put(
        'profiles/gamer',
        played({
          'spades': [6, 0, -40],
        }),
      );
      await put('players/robot', player(80, 78, {'human': 40}));
      await put('players/apple', player(80, 77, {'platform': 'ios'}));
      await put('players/today', player(3, 3));
      // One four-minute visit long ago, before devices rated themselves, but
      // they won something.
      await put('players/winner', {...player(900, 900), 'seen': t - 900 * h + 240000});
      await put(
        'profiles/winner',
        played({
          'daily': [0, 0, 50],
          'crazy8': [1, 1, 205],
        }),
      );
      // Four mornings of the daily reward and nothing else; and a robot's one.
      await put('players/mornings', player(900, 800));
      await put(
        'profiles/mornings',
        played({
          'daily': [0, 0, 375],
        }),
      );
      // Touched by a hand: a person, though they did nothing else. A robot
      // that got lucky twice, tapped by a program only; one with a friend.
      await put('players/hand', player(900, 900, {'touch': 'hand'}));
      await put('players/lucky', player(900, 900, {'touch': 'sent', 'human': 60}));
      await put(
        'profiles/lucky',
        played({
          'daily': [0, 0, 50],
          'gofish': [3, 2, 40],
        }),
      );
      await put('players/switch', player(900, 900, {'touch': 'sent'}));
      await put('friends/switch', {
        'list': {'back': 1},
      });
      // Four rounds of Four in a Row, one won: blind tapping does that.
      await put('players/tapper', player(900, 900, {'human': 20}));
      await put(
        'profiles/tapper',
        played({
          'daily': [0, 0, 50],
          'connect4': [4, 1, 0],
        }),
      );
      await put('players/opener', player(900, 900, {'human': 70}));
      await put('wallets/opener', {'balance': 150});
      await put(
        'profiles/opener',
        played({
          'daily': [0, 0, 50],
          'blackjack': [7, 2, -210],
          'gofish': [1, 0, 0],
        }),
      );

      Future<Map<Object?, Object?>> list(Map<String, Object?> body) async => {
        for (final p
            in ((await post('players', as: 'mod', body: body)).$2['players']! as List)
                .cast<Map<Object?, Object?>>())
          if (p['uid'] != 'mod') p['uid']: (p['who'], (p['signs'] as List).join(' ')),
      };
      final all = await list({});
      // (Coming back once: a test phone left on does that too.)
      expect(all['back'], ('bot', 'back'));
      expect(all['opener'], ('bot', 'finished 1 game'));
      expect(all['hand'], ('real', 'touched by hand'));
      expect(all['lucky'], ('bot', 'tapped only by a program won 2 games finished 3 games'));
      expect(all['switch'], ('real', 'tapped only by a program friends'));
      expect(all['tapper'], ('bot', 'finished 1 game'));
      expect(all['mornings'], ('real', 'opened Duel on 4 days or more'));
      expect(all['pal'], ('real', 'friends'));
      expect(all['gamer'], ('real', 'finished 6 games'));
      expect(all['robot'], ('bot', ''));
      expect(all['winner'], ('real', 'won 1 game finished 1 game'));
      final (_, w) = await post('player', as: 'mod', body: {'uid': 'winner'});
      expect((w['player']! as Map)['confidence'], greaterThanOrEqualTo(.8));
      expect(all['today'], ('fresh', ''));
      expect(
        (await list({'who': 'bot'})).keys,
        unorderedEquals(['robot', 'apple', 'back', 'opener', 'tapper', 'lucky']),
      );
      expect((await list({'who': 'real', 'platform': 'ios'})).keys, ['gamer']);
      expect((await list({'platform': 'ios'})).keys, unorderedEquals(['gamer', 'apple']));

      final (s, r) = await post(
        'action',
        as: 'mod',
        body: {
          'kind': 'forgetBots',
          'uids': ['robot', 'apple', 'today', 'pal', 'back', 'nobody'],
        },
      );
      expect(s, 200);
      expect(r, allOf(containsPair('forgotten', 3), containsPair('kept', 2)));
      expect(store.docs['players/robot'], isNull);
      expect(store.docs['players/pal'], isNotNull);
    });

    test('forget unnamed players: robots go, the named, recent and friended stay', () async {
      final t = now.millisecondsSinceEpoch;
      Future<void> put(String path, Map<String, Object?> doc) =>
          store.transaction((tx) async => tx.set(path, doc));
      await put('players/robot', {'name': 'Player', 'seen': t - 3600000, 'friendCode': 'ROBOT01'});
      await put('friendCodes/ROBOT01', {'uid': 'robot'});
      await put('wallets/robot', {'balance': 100});
      await put('profiles/robot', {'data': '{}', 'version': 1});
      await put('players/fresh', {'name': 'Player', 'seen': t - 60000});
      await put('players/pal', {'name': 'Player', 'seen': t - 3600000});
      await put('friends/pal', {
        'list': {'luca': 1},
      });
      await put('players/sam', {'name': 'Sam', 'seen': t - 3600000});

      final (s, r) = await post('action', as: 'mod', body: {'kind': 'forgetUnnamed'});
      expect(s, 200);
      expect(r, allOf(containsPair('forgotten', 1), containsPair('kept', 2)));
      for (final gone in ['players/robot', 'friendCodes/ROBOT01', 'wallets/robot', 'profiles/robot']) {
        expect(store.docs[gone], isNull, reason: gone);
      }
      for (final kept in ['players/fresh', 'players/pal', 'players/sam']) {
        expect(store.docs[kept], isNotNull, reason: kept);
      }
    });

    test('remove one player: their docs and friendships go; moderators and people playing stay', () async {
      final t = now.millisecondsSinceEpoch;
      Future<void> put(String path, Map<String, Object?> doc) =>
          store.transaction((tx) async => tx.set(path, doc));
      await put('players/alex', {'name': 'Alex', 'seen': t - 3600000, 'friendCode': 'ALEX0001'});
      await put('friendCodes/ALEX0001', {'uid': 'alex'});
      await put('wallets/alex', {'balance': 125});
      await put('friends/alex', {
        'list': {'luca': 1},
      });
      await put('friends/luca', {
        'list': {'alex': 1, 'sam': 1},
      });
      await put('players/busy', {
        'name': 'Busy',
        'seen': t - 60000,
        'doing': {'kind': 'match'},
      });

      final (s, _) = await post('action', as: 'mod', body: {'kind': 'forgetPlayer', 'uid': 'alex'});
      expect(s, 200);
      for (final gone in ['players/alex', 'friendCodes/ALEX0001', 'wallets/alex', 'friends/alex']) {
        expect(store.docs[gone], isNull, reason: gone);
      }
      expect((store.docs['friends/luca']!['list'] as Map).keys, ['sam']);

      expect((await post('action', as: 'mod', body: {'kind': 'forgetPlayer', 'uid': 'busy'})).$1, 409);
      expect(
        (await post('action', as: 'mod', body: {'kind': 'forgetPlayer', 'uid': 'mod'})).$1,
        anyOf(404, 409),
      );
      expect((await post('action', as: 'mod', body: {'kind': 'forgetPlayer', 'uid': 'nobody'})).$1, 404);
      expect(store.docs['players/busy'], isNotNull);
    });
  });

  group('views', () {
    setUp(() => becomeMod('mod'));

    /// A `players/{uid}` document as the identity part writes it.
    Future<void> player(
      String uid, {
      required String name,
      int? seenAgo,
      bool away = false,
      Map<String, Object?>? doing,
    }) {
      final seen = seenAgo == null ? null : now.millisecondsSinceEpoch - seenAgo;
      return store.transaction(
        (tx) async => tx.set('players/$uid', {
          'name': name,
          'platform': uid.hashCode.isEven ? 'android' : 'ios',
          'version': '1.6.0',
          'seen': ?seen,
          'away': away,
          'doing': ?doing,
          'friendCode': 'FC${uid.toUpperCase()}',
          'created': now.millisecondsSinceEpoch - 86400000,
        }),
      );
    }

    test('live: who is online now, what they are doing, versions and platforms', () async {
      await player(
        'ann',
        name: 'Ann',
        seenAgo: 10000,
        doing: {'kind': 'match', 'game': 'spades', 'id': 'm1'},
      );
      await player('bob', name: 'Bob', seenAgo: 20000, doing: {'kind': 'cash', 'id': 'kitchen'});
      await player('cy', name: 'Cy', seenAgo: 30000, away: true, doing: {'kind': 'home'});
      await player('dee', name: 'Dee', seenAgo: 3600000);
      final (s, live) = await post('live', as: 'mod');
      expect(s, 200);
      expect([for (final p in live['online']! as List) (p as Map)['name']], ['Ann', 'Bob']);
      expect(live['byKind'], {'match': 1, 'cash': 1});
      expect(live['byGame'], {'spades': 1});
      expect(live['versions'], {'1.6.0': 4});
      expect(live['seenToday'], 4);
      expect(live['total'], 4);
      expect(live['cached'], isFalse);
      final (_, again) = await post('live', as: 'mod');
      expect(again['cached'], isTrue, reason: 'cached: no reads twice in a row');
    });

    test(
      'overview: what needs attention, the counts, the free tier, the last sweep, who is online',
      () async {
        final (_, match) = await game();
        await player(
          'luca',
          name: 'Luca',
          seenAgo: 5000,
          doing: {'kind': 'match', 'game': 'connect4', 'id': match},
        );
        await player('sam', name: 'Sam', seenAgo: 8000, doing: {'kind': 'home'});
        await player('old', name: 'Old', seenAgo: 2 * 86400000);
        final (s, o) = await post('overview', as: 'mod');
        expect(s, 200);
        expect(o['attention'], isEmpty, reason: 'all good');
        expect(o, allOf(containsPair('online', 2), containsPair('playing', 1), containsPair('parties', 1)));
        expect(
          o,
          allOf(containsPair('liveGames', 1), containsPair('playedToday', 1), containsPair('total', 3)),
        );
        expect([for (final p in o['players']! as List) (p as Map)['name']], ['Luca', 'Sam']);
        expect([for (final f in o['free']! as List) (f as Map)['id']], containsAll(['reads', 'writes']));
        expect(o['sweep'], isNull, reason: 'none yet');
        expect(o['reads'], greaterThan(0));
        final (_, again) = await post('overview', as: 'mod');
        expect(again['cached'], isTrue);

        // Twenty minutes on: the game is stuck, new games are paused, and a
        // sweep has run.
        now = now.add(const Duration(minutes: 20));
        await post('action', as: 'mod', body: {'kind': 'notice', 'message': 'Back soon', 'paused': true});
        await desk.sweep();
        final (_, later) = await post('overview', as: 'mod');
        expect(
          [for (final a in later['attention']! as List) (a as Map)['text']],
          ['New games paused: Back soon', '1 stuck game'],
        );
        expect(later['sweep'], containsPair('at', now.millisecondsSinceEpoch));
        expect((later['sweep']! as Map)['result'], containsPair('games', 0));
        expect(later['nextSweep'], now.add(ModDesk.sweepEvery).millisecondsSinceEpoch);
      },
    );

    test('parties: each with its members (here or away, what they are doing) and its live game', () async {
      final (party, match) = await game();
      await player(
        'luca',
        name: 'Luca',
        seenAgo: 5000,
        doing: {'kind': 'match', 'game': 'connect4', 'id': match},
      );
      await store.transaction((tx) async {
        final p = (await tx.get('parties/$party'))!;
        tx.set('parties/$party', {
          ...p,
          'away': ['sam'],
        });
      });
      final (s, r) = await post('parties', as: 'mod', body: {'hours': 6});
      expect(s, 200);
      final p = (r['parties']! as List).single as Map;
      expect(p, allOf(containsPair('host', 'luca'), containsPair('live', 'connect4')));
      expect(p['game'], containsPair('id', match));
      final members = {for (final m in p['members']! as List) (m as Map)['uid']: m};
      expect(members['luca'], allOf(containsPair('host', true), containsPair('online', true)));
      expect(members['luca']!['doing'], containsPair('kind', 'match'));
      expect(members['sam'], allOf(containsPair('away', true), isNot(contains('online'))));
      expect(r, allOf(containsPair('partyCount', 1), containsPair('liveCount', 1)));
      expect(r['others'], isEmpty);

      // Kick Sam, then end the party.
      await post('action', as: 'mod', body: {'kind': 'kick', 'party': party, 'uid': 'sam'});
      final (_, after) = await post('parties', as: 'mod', body: {'hours': 6});
      expect(
        [for (final m in ((after['parties']! as List).single as Map)['members']! as List) (m as Map)['uid']],
        ['luca'],
      );
      await post('action', as: 'mod', body: {'kind': 'endParty', 'party': party});
      final (_, gone) = await post('parties', as: 'mod');
      expect(gone['parties'], isEmpty);

      // The tables tab, lean, leaves the parties out.
      final (_, tables) = await post('tables', as: 'mod', body: {'hours': 6, 'lean': true});
      expect(tables.containsKey('parties'), isFalse);
      expect(tables['cash'], hasLength(CashStake.values.length));
    });

    test('players: 50 a page, newest first; search by name, friend code or uid', () async {
      for (var i = 0; i < 60; i++) {
        await player('uid$i', name: 'P$i', seenAgo: i * 1000);
      }
      await player('xyzzy', name: 'luca', seenAgo: 999999);
      final (_, page1) = await post('players', as: 'mod');
      final first = page1['players']! as List;
      expect(first, hasLength(50));
      expect((first.first as Map)['uid'], 'uid0');
      final (_, page2) = await post('players', as: 'mod', body: {'after': page1['next']});
      expect(page2['players'], hasLength(11));
      expect(page2['next'], isNull);
      final (_, byName) = await post('players', as: 'mod', body: {'q': 'luc'});
      expect([for (final p in byName['players']! as List) (p as Map)['uid']], ['xyzzy']);
      final (_, byCode) = await post('players', as: 'mod', body: {'q': 'fcuid7'});
      expect([for (final p in byCode['players']! as List) (p as Map)['uid']], contains('uid7'));
      final (_, byUid) = await post('players', as: 'mod', body: {'q': 'xyzz'});
      expect([for (final p in byUid['players']! as List) (p as Map)['uid']], ['xyzzy']);
      final (_, one) = await post('player', as: 'mod', body: {'uid': 'xyzzy'});
      expect((one['player']! as Map)['name'], 'luca');
      expect(one['mod'], isFalse);
    });

    test('server: this instance, its revision, and recent errors', () async {
      final (s, server) = await post('server', as: 'mod');
      expect(s, 200);
      final (_, usage) = await post('usage', as: 'mod');
      expect((usage['server']! as Map)['instance'], containsPair('revision', 'duel-referee-00042'));
      final instance = server['instance']! as Map;
      expect(instance['revision'], 'duel-referee-00042');
      expect(instance['requests'], greaterThan(0));
      desk.stats.error('/v1/matches/:id/move', 500, StateError('boom'));
      final (_, again) = await post('server', as: 'mod');
      expect((again['errors']! as List).first, containsPair('route', '/v1/matches/:id/move'));
    });

    test('usage: estimates from the referee when Monitoring is out of reach', () async {
      usage.fail = const MonitoringError(403, 'Permission denied');
      await game();
      final (_, u) = await post('usage', as: 'mod');
      expect(u['exact'], isFalse);
      expect(u['note'], contains('roles/monitoring.viewer'));
      final reads = (u['metrics']! as List).cast<Map<Object?, Object?>>().firstWhere(
        (m) => m['id'] == 'reads',
      );
      expect(reads['used'], greaterThan(0), reason: "the referee's own count");
      expect(reads['exact'], isFalse);
    });
  });

  group('usage math', () {
    DayUse day(int reads, {int writes = 0, int requests = 0}) => DayUse()
      ..reads = reads
      ..writes = writes
      ..requests = requests;

    test('Pacific days and months, daylight saving included', () {
      expect(pacificDay(DateTime.utc(2026, 12, 15, 7, 59)), '2026-12-14');
      expect(pacificDay(DateTime.utc(2026, 12, 15, 8)), '2026-12-15');
      expect(pacificDay(DateTime.utc(2026, 7, 1, 6, 59)), '2026-06-30');
      expect(pacificDay(DateTime.utc(2026, 7, 1, 7)), '2026-07-01');
      expect(pacificMidnight(DateTime.utc(2026, 12, 15, 20)), DateTime.utc(2026, 12, 15, 8));
      expect(
        pacificMidnight(DateTime.utc(2026, 3, 8, 20)),
        DateTime.utc(2026, 3, 8, 8),
        reason: 'DST starts at 2 am',
      );
      expect(
        pacificMidnight(DateTime.utc(2026, 11, 1, 20)),
        DateTime.utc(2026, 11, 1, 7),
        reason: 'DST ends at 2 am',
      );
      expect(pacificMonthStart(DateTime.utc(2026, 12, 15)), DateTime.utc(2026, 12, 1, 8));
    });

    test('projections, the busiest day, and the likelihood of going paid', () {
      final days = <String, DayUse>{
        for (var i = 1; i <= 13; i++) '2026-12-${(i + 1).toString().padLeft(2, '0')}': day(1000 * i),
      };
      days['2026-12-10'] = day(30500); // the busiest: 61% of 50,000
      days['2026-12-15'] = day(5000, requests: 50000); // noon: half the day gone
      final r = usageReport(
        now: now,
        use: CloudUsage(
          days: days,
          vcpuSeconds: 29000,
          gibSeconds: 1000,
          egressBytes: 1 << 20,
          storedBytes: 1 << 28,
        ),
        exact: true,
      );
      final metrics = {for (final m in r['metrics']! as List) (m as Map)['id']: m};
      final reads = metrics['reads']!;
      expect(reads['used'], 5000);
      expect(reads['projected'], 10000, reason: '5,000 by noon');
      expect(reads['busiest'], 30500);
      expect(reads['busiestDay'], '2026-12-10');
      expect(reads['ratio'], closeTo(0.61, 0.001));
      expect(reads['crossOn'], isNotNull, reason: 'rising every day');
      expect(metrics['stored']!['ratio'], 0.25);
      expect(metrics['firestoreEgress']!['used'], isNull);
      // Dec 1 to noon Dec 15 Pacific: 14.5 days of 31.
      final vcpu = metrics['vcpu']!;
      expect(vcpu['projected'], (29000 / 14.5 * 31).round());
      expect(vcpu['ratio'], closeTo(29000 / 14.5 * 31 / 180000, 0.001));
      expect(metrics['requests']!['used'], 50000);
      final outlook = r['outlook']! as Map;
      expect(outlook['level'], 'medium');
      expect(outlook['reason'], 'Reads at 61% of the daily limit on the busiest day (Dec 10)');
      expect((r['daily']! as List), hasLength(14));
      expect(((r['daily']! as List).last as Map)['day'], '2026-12-15');

      final quiet = usageReport(
        now: now,
        use: CloudUsage(days: {'2026-12-15': day(100)}),
        exact: false,
      );
      expect((quiet['outlook']! as Map)['level'], 'low');
      expect((quiet['outlook']! as Map)['reason'], endsWith('(estimate)'));

      final busy = usageReport(
        now: now,
        use: CloudUsage(days: {'2026-12-15': day(0)}, vcpuSeconds: 190000),
        exact: true,
      );
      final run = {for (final m in busy['metrics']! as List) (m as Map)['id']: m}['vcpu']!;
      expect((busy['outlook']! as Map)['level'], 'high');
      expect(run['crossOn'], lessThan(now.millisecondsSinceEpoch), reason: 'already past the limit');
    });

    test('Monitoring answers are read into days (and a refusal becomes an error)', () async {
      var asked = 0;
      final client = MockClient((req) async {
        asked++;
        final filter = req.url.queryParameters['filter']!;
        if (filter.contains('read_count')) {
          return http.Response(
            jsonEncode({
              'timeSeries': [
                {
                  'points': [
                    {
                      'interval': {'endTime': '2026-12-15T19:00:00Z'},
                      'value': {'int64Value': '120'},
                    },
                    {
                      'interval': {'endTime': '2026-12-15T07:30:00Z'},
                      'value': {'int64Value': '30'},
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        if (filter.contains('allocation_time') && filter.contains('cpu')) {
          return http.Response(
            jsonEncode({
              'timeSeries': [
                {
                  'points': [
                    {
                      'interval': {'endTime': '2026-12-15T19:00:00Z'},
                      'value': {'doubleValue': 12.5},
                    },
                  ],
                },
              ],
            }),
            200,
          );
        }
        return http.Response('{}', 200);
      });
      final use = await MonitoringSource(client, project: 'p').fetch(now);
      expect(use.days['2026-12-15']!.reads, 120);
      expect(use.days['2026-12-14']!.reads, 30);
      expect(use.vcpuSeconds, 12.5);
      expect(asked, greaterThan(5));

      final refused = MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'message': 'Permission monitoring.timeSeries.list denied'},
          }),
          403,
        ),
      );
      await expectLater(
        MonitoringSource(refused, project: 'p').fetch(now),
        throwsA(isA<MonitoringError>().having((e) => '$e', 'text', contains('roles/monitoring.viewer'))),
      );
    });

    test('the counting store counts reads, writes and deletes', () async {
      final stats = ServerStats(clock: () => now);
      final counted = CountingStore(MemoryStore(), stats);
      await counted.transaction((tx) async {
        await tx.get('a/1');
        await tx.get('a/1');
        tx.set('a/1', {'x': 1});
        tx.delete('a/2');
      });
      await counted.get('a/1');
      final today = stats.days[pacificDay(now)]!;
      expect([today.reads, today.writes, today.deletes], [2, 1, 1]);
    });
  });
}
