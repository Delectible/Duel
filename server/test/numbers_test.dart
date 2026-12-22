import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// The Launch tab's numbers (1.14): each step of a new player's first two
/// weeks counts once, on the day they were new; the counts go out in
/// batches; nothing kept says who; the marker goes by itself, and with
/// Delete my data.
void main() {
  late MemoryStore store;
  late Referee ref;
  late Handler handler;
  // Noon in Los Angeles.
  final start = DateTime.utc(2026, 12, 22, 20);
  var now = start;
  const day0 = '2026-12-22';

  Referee instance() => Referee(
    Outbox(store, FakePusher(), clock: () => now),
    rng: Random(3),
    clock: () => now,
  );

  setUp(() {
    now = start;
    store = MemoryStore();
    ref = instance();
    final stats = ServerStats(clock: () => now);
    handler = api(
      ref,
      const TrustingVerifier(),
      mod: ModDesk(
        referee: ref,
        browser: MemoryBrowser(store, stats: stats),
        stats: stats,
        passwordHash: PasswordHash.of('open sesame', iterations: 50).toString(),
        clock: () => now,
        autoSweep: false,
      ),
      rate: RateLimit(clock: () => now),
    );
  });
  tearDown(() => Numbers.on = true);

  Player who(String uid) => Player(uid: uid, name: uid, version: '1.14.0');

  Future<Doc> hello(String uid, {bool away = false, Doc? doing}) =>
      ref.hello(who(uid), {'installId': 'phone-$uid', 'name': uid, 'away': away, 'doing': ?doing});

  Future<Map<String, Object?>> counts([String day = day0]) async {
    await ref.saveNumbers(force: true);
    final days = (store.docs[Numbers.path]?['days'] as Map?) ?? const {};
    return ((days[day] as Map?) ?? const {}).cast<String, Object?>();
  }

  int? steps(String uid) => store.docs['players/$uid']?['steps'] as int?;

  /// Four in a Row, played down two columns to a win.
  Future<Doc> play(Doc party, String host) async {
    var m = await ref.startMatch(who(host), party['id']! as String, 'connect4');
    for (final col in [0, 1, 0, 1, 0, 1, 0]) {
      final uid = (m['seats']! as List)[m['turn']! as int] as String;
      m = await ref.move(who(uid), m['id']! as String, m['version']! as int, {'column': col});
    }
    expect((m['result']! as Map)['reason'], 'won');
    return m;
  }

  test('a friend off an invite link, all the way: each step once, and the host along the way', () async {
    await hello('luca');
    final party = await ref.createParty(who('luca'));
    await hello('luca');
    expect((await counts())['party'], isNull, reason: 'alone in a party is not a party');

    await ref.peekParty(who('sam'), party['code']! as String);
    await ref.peekParty(who('sam'), party['code']! as String);
    await hello('sam');
    await ref.joinParty(who('sam'), party['code']! as String);
    await hello('luca');
    expect(await counts(), {'new': 2, 'active': 2, 'links': 1, 'party': 2, 'invited': 1});

    await play(party, 'luca');
    now = now.add(const Duration(minutes: 1));
    for (var i = 0; i < 3; i++) {
      await hello('sam', away: i == 1);
      await hello('luca');
    }
    expect(await counts(), {
      'new': 2,
      'active': 2,
      'links': 1,
      'party': 2,
      'invited': 1,
      'started:connect4': 1,
      'game': 2,
      'invitedGame': 1,
      'finished:connect4': 1,
    });
    // A second game: the game counts, the players don't again.
    await play((await ref.getMatchParty(party['id']! as String))!, 'luca');
    now = now.add(const Duration(minutes: 1));
    await hello('sam');
    final c = await counts();
    expect((c['finished:connect4'], c['game'], c['invitedGame']), (2, 2, 1));
    // Nothing kept with the counts says who.
    expect(jsonEncode(store.docs[Numbers.path]), isNot(anyOf(contains('sam'), contains('luca'))));
  });

  test('joining before the first hello (a link does): still theirs, on this instance or another', () async {
    await hello('luca');
    final party = await ref.createParty(who('luca'));
    await ref.joinParty(who('sam'), party['code']! as String);
    expect(store.docs['players/sam'], isNull);
    await hello('sam');
    expect(store.docs['players/sam']!['party'], party['id']);
    // Another instance took Kim's join: what they're doing says where.
    await instance().joinParty(who('kim'), party['code']! as String);
    await hello('kim', doing: {'kind': 'party', 'id': party['id']});
    // A made-up party isn't one.
    await hello('ann', doing: {'kind': 'party', 'id': 'nowhere'});
    expect(store.docs['players/ann']!.containsKey('party'), isFalse);
    final c = await counts();
    expect((c['new'], c['invited']), (4, 2));
  });

  test("joining later than an hour after arriving is a party, not coming by an invite", () async {
    await hello('luca');
    await hello('sam');
    final party = await ref.createParty(who('luca'));
    now = now.add(const Duration(minutes: 61));
    await ref.joinParty(who('sam'), party['code']! as String);
    final c = await counts();
    expect((c['party'], c['invited']), (1, null));
  });

  test('leaving straight after the game counts it; a game ended early or left does not', () async {
    for (final u in ['luca', 'sam', 'kim', 'ann']) {
      await hello(u);
    }
    var party = await ref.createParty(who('luca'));
    await ref.joinParty(who('sam'), party['code']! as String);
    var m = await ref.startMatch(who('luca'), party['id']! as String, 'connect4');
    await ref.endMatch(who('luca'), m['id']! as String);
    await ref.leaveParty(who('sam'), party['id']! as String);
    expect((await counts())['game'], isNull);
    expect((await counts())['finished:connect4'], isNull);

    party = await ref.createParty(who('kim'));
    await ref.joinParty(who('ann'), party['code']! as String);
    m = await play(party, 'kim');
    await ref.leaveParty(who('ann'), party['id']! as String);
    expect((await counts())['game'], 1);
    expect(store.docs['parties/${party['id']}']!['finished'], ['kim']);
    await ref.endParty(who('kim'), party['id']! as String);
    expect((await counts())['game'], 2);
  });

  test(
    'back the next day and the next week: only in their windows, once, on the day they were new',
    () async {
      await hello('luca');
      now = start.add(const Duration(hours: 6));
      await hello('luca');
      expect((await counts())['day'], isNull, reason: 'the same evening');
      now = start.add(const Duration(hours: 20));
      await hello('luca', away: true);
      expect((await counts())['day'], isNull, reason: 'going away is not coming back');
      await hello('luca');
      await hello('luca');
      now = start.add(const Duration(days: 5));
      await hello('luca');
      expect((await counts())['week'], isNull);
      now = start.add(const Duration(days: 8));
      await hello('luca');
      now = start.add(const Duration(days: 9));
      await hello('luca');
      expect(await counts(), {'new': 1, 'active': 1, 'day': 1, 'week': 1});
      expect(await counts('2026-12-30'), {'active': 1});
      // Two weeks: the marker goes, and with it the following.
      expect(steps('luca'), isNotNull);
      now = start.add(const Duration(days: 15));
      await hello('luca');
      expect(store.docs['players/luca']!.containsKey('steps'), isFalse);
    },
  );

  test('players from before this are not followed', () async {
    await hello('luca');
    await store.transaction((tx) async {
      tx.set('players/luca', {...(await tx.get('players/luca'))!}..remove('steps'));
    });
    final party = await ref.createParty(who('luca'));
    await hello('sam');
    await ref.joinParty(who('sam'), party['code']! as String);
    await hello('luca');
    expect((await counts())['party'], 1);
    expect(store.docs['players/luca']!.containsKey('steps'), isFalse);
  });

  test('Delete my data takes the marker, and the note on the party', () async {
    await hello('luca');
    await hello('sam');
    final party = await ref.createParty(who('luca'));
    await ref.joinParty(who('sam'), party['code']! as String);
    await play(party, 'luca');
    expect(store.docs['parties/${party['id']}']!['finished'], containsAll(['luca', 'sam']));
    expect(steps('sam'), isNotNull);
    await ref.deleteMe(who('sam'));
    expect(store.docs['players/sam'], isNull);
    expect(store.docs['parties/${party['id']}']!['finished'], ['luca']);
  });

  test('saved in batches: the first at once, then at most every five minutes; a failure waits', () async {
    var saves = 0;
    final watched = _Watched(store, () => saves++);
    ref = Referee(
      Outbox(watched, FakePusher(), clock: () => now),
      rng: Random(3),
      clock: () => now,
    );
    handler = api(ref, const TrustingVerifier());
    Future<void> say(String uid) async => handler(
      Request(
        'POST',
        Uri.parse('http://referee/v1/hello'),
        headers: {'authorization': 'Bearer $uid'},
        body: jsonEncode({'name': uid, 'installId': 'phone-$uid'}),
      ),
    );
    Object? fresh() => ((store.docs[Numbers.path]!['days'] as Map)[day0] as Map)['new'];
    await say('p0');
    expect((saves, fresh()), (1, 1));
    for (var i = 1; i < 30; i++) {
      now = now.add(const Duration(seconds: 5));
      await say('p$i');
    }
    expect((saves, fresh()), (1, 1), reason: 'waiting in memory');
    now = now.add(const Duration(minutes: 5));
    watched.down = true;
    await say('p30');
    expect(fresh(), 1);
    watched.down = false;
    now = now.add(const Duration(minutes: 6));
    await say('p31');
    expect((saves, fresh()), (2, 32));
  });

  test('two instances add up; a day falls off after ninety', () async {
    final other = instance();
    await hello('luca');
    await other.hello(who('sam'), {'installId': 'x', 'name': 'sam'});
    await other.saveNumbers(force: true);
    expect((await counts())['new'], 2);
    for (var i = 1; i <= 95; i++) {
      now = start.add(Duration(days: i));
      await hello('luca');
      await ref.saveNumbers(force: true);
    }
    final days = (store.docs[Numbers.path]!['days'] as Map).keys.toList()..sort();
    expect(days, hasLength(Numbers.keepDays));
    expect(days.first, isNot(day0));
  });

  test('the switch off: nothing counted, nobody marked', () async {
    Numbers.on = false;
    await hello('luca');
    expect(store.docs['players/luca']!.containsKey('steps'), isFalse);
    expect(await counts(), isEmpty);
  });

  test('the page: moderators only; sums, who came back once their time is up, games by popularity', () async {
    Future<(int, Doc)> ask(String what, String uid, [Doc body = const {}]) async {
      final res = await handler(
        Request(
          'POST',
          Uri.parse('http://referee/v1/mod/$what'),
          headers: {'authorization': 'Bearer $uid'},
          body: jsonEncode(body),
        ),
      );
      return (res.statusCode, (jsonDecode(await res.readAsString()) as Map).cast<String, Object?>());
    }

    expect((await ask('numbers', 'sam')).$1, 403);
    await ask('register', 'rae', {'password': 'open sesame', 'name': 'Rae'});
    await hello('luca');
    final (status, live) = await ask('numbers', 'rae');
    expect(status, 200);
    expect((live['new'], live['since']), (1, day0), reason: 'what this instance had waiting is in it');
    expect(live['day'], {'on': '2026-12-25'});
    expect(live['week'], {'on': '2027-01-06'});

    final r = Numbers.report({
      'days': {
        '2026-12-01': {'new': 10, 'day': 4, 'week': 3, 'active': 10, 'started:spades': 99},
        '2026-12-20': {
          'new': 5,
          'day': 2,
          'party': 3,
          'started:spades': 1,
          'started:holdem': 6,
          'finished:holdem': 4,
        },
        '2026-12-22': {'new': 4, 'day': 0, 'party': 1, 'game': 1, 'active': 9, 'started:cash': 2},
      },
    }, start.add(const Duration(days: 1)));
    expect(r['today'], '2026-12-23');
    expect((r['new'], r['party'], r['game']), (9, 4, 1));
    // New on the 22nd: their next day isn't over yet, so they don't count
    // against it.
    expect(r['day'], {'of': 5, 'back': 2, 'from': '2026-12-07', 'to': '2026-12-20'});
    expect(r['week'], {'of': 10, 'back': 3, 'from': '2026-12-01', 'to': '2026-12-08'});
    expect((r['days']! as List).last, {'day': '2026-12-23', 'active': 0, 'new': 0});
    expect(r['days'], hasLength(14));
    expect(
      [for (final g in (r['games']! as List).cast<Doc>()) '${g['game']} ${g['started']} ${g['finished']}'],
      ['holdem 6 4', 'cash 2 0', 'spades 1 0'],
    );
  });
}

extension on Referee {
  Future<Doc?> getMatchParty(String id) => store.get('parties/$id');
}

/// Counts the saves of the numbers, and refuses them while [down].
class _Watched implements Store {
  _Watched(this._inner, this._saved);
  final Store _inner;
  final void Function() _saved;
  var down = false;

  @override
  Future<Doc?> get(String path) => _inner.get(path);

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) =>
      _inner.transaction((tx) => body(_WatchedTx(tx, this)));
}

class _WatchedTx implements Tx {
  _WatchedTx(this._tx, this._store);
  final Tx _tx;
  final _Watched _store;

  @override
  Future<Doc?> get(String path) => _tx.get(path);

  @override
  void set(String path, Doc doc) {
    if (path == Numbers.path) {
      if (_store.down) throw StateError('Firestore is out');
      _store._saved();
    }
    _tx.set(path, doc);
  }

  @override
  void delete(String path) => _tx.delete(path);
}
