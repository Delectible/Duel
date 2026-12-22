import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// What each call costs on Firestore: documents read and written (the
/// free tier's 50,000 reads and 20,000 writes a day are the budget) and
/// round trips (each one is time a player waits). The numbers here are
/// ceilings: a change that makes a call dearer fails, and says by how much.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.14.0');
  const sam = Player(uid: 'sam', name: 'Sam', version: '1.14.0');
  const kim = Player(uid: 'kim', name: 'Kim', version: '1.14.0');
  const ann = Player(uid: 'ann', name: 'Ann', version: '1.14.0');
  final people = {
    for (final p in [luca, sam, kim, ann]) p.uid: p,
  };

  late Meter meter;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 1, 12);

  setUp(() async {
    now = DateTime.utc(2026, 12, 1, 12);
    meter = Meter(MemoryStore());
    ref = Referee(
      Outbox(meter, FakePusher(), clock: () => now),
      rng: Random(4),
      clock: () => now,
    );
    for (final p in people.values) {
      await ref.wallet(p, carry: 50000);
      await ref.hello(p, {'installId': 'phone-${p.uid}', 'name': p.name, 'version': '1.12.0'});
    }
  });

  Future<Cost> cost(Future<Object?> Function() call) async {
    meter.reset();
    await call();
    return meter.cost;
  }

  Future<String> party(List<Player> members) async {
    final p = await ref.createParty(members.first);
    for (final m in members.skip(1)) {
      await ref.joinParty(m, p['code']! as String);
    }
    return p['id']! as String;
  }

  Player toMove(Doc m) => people[(m['seats']! as List)[m['turn']! as int]]!;

  /// What an Easy bot would play for whoever's turn it is.
  Future<Doc> auto(Doc m) async {
    final id = m['id']! as String;
    final secret = (await meter.inner.get('secrets/$id'))!['state']! as Map<String, Object?>;
    return onlineGames[m['game']]!.autoMove(secret, m['turn']! as int, Random(9));
  }

  final table = <String, Cost>{};
  tearDownAll(() {
    // The numbers, for docs/dev/audit-server.md.
    // ignore: avoid_print
    print('\n${'call'.padRight(46)} reads writes trips');
    for (final MapEntry(:key, :value) in table.entries) {
      // ignore: avoid_print
      print(
        '${key.padRight(46)} ${'${value.reads}'.padLeft(5)} ${'${value.writes}'.padLeft(6)} ${'${value.trips}'.padLeft(5)}',
      );
    }
  });

  /// [call] costs at most [r] reads, [w] writes and [t] round trips.
  Future<void> most(
    String what,
    int r,
    int w,
    int t,
    Future<Object?> Function() call, {
    int times = 1,
  }) async {
    var got = const Cost(0, 0, 0);
    for (var i = 0; i < times; i++) {
      got += await cost(call);
    }
    table[what] = got;
    expect(got.reads, lessThanOrEqualTo(r), reason: '$what: documents read');
    expect(got.writes, lessThanOrEqualTo(w), reason: '$what: documents written');
    expect(got.trips, lessThanOrEqualTo(t), reason: '$what: round trips to Firestore');
  }

  test('a hello, a party check', () async {
    now = now.add(const Duration(minutes: 2));
    final body = {'installId': 'phone-luca', 'name': 'Luca', 'version': '1.12.0'};
    await most('hello (heartbeat, no party)', 1, 1, 2, () => ref.hello(luca, body));
    final id = await party([luca, sam]);
    now = now.add(const Duration(minutes: 2));
    await most('hello (heartbeat, in a party)', 2, 1, 3, () => ref.hello(luca, body));
    await most('hello again within 100 s', 2, 0, 3, () => ref.hello(luca, body));
    await ref.checkParty(luca, id);
    await most('party check, nothing new (2 people)', 3, 0, 3, () => ref.checkParty(luca, id));
    final four = await party([luca, sam, kim, ann]);
    await ref.checkParty(luca, four);
    await most('party check, nothing new (4 people)', 5, 0, 3, () => ref.checkParty(luca, four));
    await most('party: the host changes a setting', 1, 1, 2, () => ref.setMode(luca, four, 'first'));
    // An invite link looks before it joins: the code and the party.
    final code = (await meter.inner.get('parties/$four'))!['code']! as String;
    await most('peek at a party by its code', 2, 0, 2, () => ref.peekParty(kim, code));
  });

  test('party games: start, moves, fetch', () async {
    final two = await party([luca, sam]);
    late Doc m;
    Future<Doc> move() async {
      final mv = await auto(m);
      return m = await ref.move(toMove(m), m['id']! as String, m['version']! as int, mv);
    }

    /// The next move of [what] kind (the others are played by the way).
    Future<void> kind(String what, String name, int writes) async {
      for (var i = 0; i < 200; i++) {
        final next = await auto(m);
        if (next['kind'] == what) return most(name, 3, writes, 3, move);
        await move();
      }
      fail('nobody made a $what');
    }

    await most(
      'start Four in a Row (2 people)',
      6,
      3,
      5,
      () async => m = await ref.startMatch(luca, two, 'connect4'),
    );
    await most('move, Four in a Row', 3, 2, 3, move);
    await most('fetch the match', 2, 0, 2, () => ref.getMatch(luca, m['id']! as String));
    await ref.endMatch(luca, m['id']! as String);

    final four = await party([luca, sam, kim, ann]);
    await most(
      "start Hold'em (4 people, a stake)",
      13,
      11,
      4,
      () async => m = await ref.startMatch(luca, four, 'holdem', stake: 100),
    );
    // Inside a hand: nobody's cards change, so nobody's are written.
    await most("move, Hold'em (4 people)", 3, 2, 3, move);
    now = now.add(const Duration(minutes: 2));
    await most(
      "a turn that ran out, Hold'em",
      3,
      2,
      3,
      () async => m = await ref.claimTimeout(luca, m['id']! as String),
    );
    await ref.endMatch(luca, m['id']! as String);

    // Four more writes than before 1.14: each person's cards go to their
    // own document (the deck's seed used to be in the match for all).
    await most(
      'start Crazy Eights (4 people)',
      11,
      7,
      5,
      () async => m = await ref.startMatch(luca, four, 'crazy8'),
    );
    // Playing a card writes nobody's; drawing one, the drawer's.
    await kind('play', 'move, Crazy Eights (4 people)', 2);
    await kind('draw', 'move that draws, Crazy Eights (4 people)', 3);
    await ref.endMatch(luca, m['id']! as String);
    // The same way in the others: a hand each at the start, and the hand
    // of whoever was given a card. Two-handed Spades writes both while the
    // cards are drawn: the card just taken, and the next one offered.
    await most(
      'start Go Fish (4 people)',
      10,
      7,
      4,
      () async => m = await ref.startMatch(luca, four, 'gofish'),
    );
    await kind('ask', 'ask, Go Fish (4 people)', 3);
    await kind('fish', 'fish, Go Fish (4 people)', 3);
    await ref.endMatch(luca, m['id']! as String);
    await most('start Spades (2 people)', 8, 5, 5, () async => m = await ref.startMatch(luca, two, 'spades'));
    await kind('draw', 'draw, Spades (2 people)', 4);
    await kind('play', 'move, Spades (2 people)', 2);
    await ref.endMatch(luca, m['id']! as String);
    // Blitz: nearly every move ends a turn, and the next player draws.
    await most('start Blitz (4 people)', 10, 7, 4, () async => m = await ref.startMatch(luca, four, 'blitz'));
    await most('move, Blitz (4 people)', 3, 3, 3, move);
    await ref.endMatch(luca, m['id']! as String);
    await most(
      "start Liar's Dice (4 people)",
      10,
      7,
      4,
      () async => m = await ref.startMatch(luca, four, 'liars'),
    );
    await most("move, Liar's Dice (4 people)", 3, 2, 3, move);
  });

  test('the shared tables: lobbies and check-ins', () async {
    await ref.cashLobby(luca);
    now = now.add(const Duration(seconds: 15));
    await most('cash lobby (every 15 s while open)', 9, 0, 3, () => ref.cashLobby(luca));
    await most('cash: sit down', 12, 6, 6, () => ref.cashSit(luca, 'kitchen', 1000, checksIn: true));
    await most('cash: a minute of check-ins (12)', 30, 12, 30, times: 12, () {
      now = now.add(const Duration(seconds: 5));
      return ref.cashTick(luca, 'kitchen', here: true, device: 'phone-luca');
    });
    // A phone whose listener has gone deaf asks for its cards with each
    // tick: one read (and one trip) more than the tick, while it lasts.
    await most('cash: a minute of check-ins, deaf, with its cards (12)', 42, 12, 42, times: 12, () {
      now = now.add(const Duration(seconds: 5));
      return ref.cashTick(luca, 'kitchen', here: true, device: 'phone-luca', cards: true);
    });
    await ref.bjLobby(sam);
    now = now.add(const Duration(seconds: 15));
    await most('blackjack lobby (every 15 s while open)', 9, 0, 3, () => ref.bjLobby(sam));
    await most('blackjack: sit down', 13, 4, 7, () => ref.bjSit(sam, 'corner', checksIn: true));
    await ref.bjBet(sam, 'corner', 10);
    await most('blackjack: a minute of check-ins (20)', 50, 16, 50, times: 20, () {
      now = now.add(const Duration(seconds: 3));
      return ref.bjTick(sam, 'corner', here: true, device: 'phone-sam');
    });
  });

  // The Launch tab's counts and an error that spreads (1.14): they ride on
  // writes that happen anyway, or are saved a few minutes' worth at a time.
  test('the daily counts, and telling the moderators of an error', () async {
    const new1 = Player(uid: 'new1', name: 'New', version: '1.14.0');
    final body = {'installId': 'phone-new1', 'name': 'New', 'version': '1.14.0'};
    await most('hello, a brand-new player', 3, 2, 4, () => ref.hello(new1, body));
    final id = await party([luca, sam]);
    final code = (await meter.inner.get('parties/$id'))!['code']! as String;
    await most('join a party by its code (new player)', 5, 2, 5, () => ref.joinParty(new1, code));
    now = now.add(const Duration(hours: 20));
    await most('hello, back the next day', 2, 1, 3, () => ref.hello(new1, body));
    await most('saving the counts (at most every 5 min)', 1, 1, 2, () => ref.saveNumbers(force: true));
    await most('nothing to save', 0, 0, 0, () => ref.saveNumbers(force: true));

    final browser = MemoryBrowser(meter.inner);
    ref.lister = browser;
    await meter.inner.transaction((tx) async => tx.set('mods/kim', {'since': 1}));
    var n = 0;
    Future<Doc> oops() =>
        ref.oops(Player(uid: 'd${n++}', name: ''), {'error': 'Boom', 'stack': '#0 a', 'version': '1.14.0'});
    await most('an error report', 1, 1, 2, oops);
    for (var i = 0; i < 19; i++) {
      await oops();
    }
    // (And the moderators' list, a query: a document each.)
    await most('… the one that tells a moderator', 3, 3, 6, oops);
    await most('… and the ones after it', 1, 1, 2, oops);
  });

  // Since 2.0 an app checks in every 20 s and says so (`beat`), and
  // says hello every ten minutes: see `Presence` and `Outbox.slackOf`.
  test('the shared tables and an open app, checking in the slow way (2.0)', () async {
    await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
    await most('cash: a minute of check-ins, 2.0 (3)', 8, 5, 8, times: 3, () {
      now = now.add(const Duration(seconds: 20));
      return ref.cashTick(luca, 'kitchen', here: true, device: 'phone-luca', beat: 20);
    });
    await ref.bjSit(sam, 'corner', checksIn: true);
    await ref.bjBet(sam, 'corner', 10);
    await most('blackjack: a minute of check-ins, 2.0 (3)', 9, 6, 9, times: 3, () {
      now = now.add(const Duration(seconds: 20));
      return ref.bjTick(sam, 'corner', here: true, device: 'phone-sam', beat: 20);
    });
    final old = {'installId': 'phone-kim', 'name': 'Kim', 'version': '1.12.0'};
    await most('an open app, an hour of hellos, 1.12 (30)', 30, 30, 60, times: 30, () {
      now = now.add(const Duration(minutes: 2));
      return ref.hello(kim, old);
    });
    final slow = {'installId': 'phone-ann', 'name': 'Ann', 'version': '2.0.0', 'beat': 600};
    await ref.hello(ann, slow);
    await most('an open app, an hour of hellos, 2.0 (6)', 6, 6, 12, times: 6, () {
      now = now.add(const Duration(minutes: 10));
      return ref.hello(ann, slow);
    });
  });
}

class Cost {
  const Cost(this.reads, this.writes, this.trips);
  final int reads, writes, trips;
  Cost operator +(Cost o) => Cost(reads + o.reads, writes + o.writes, trips + o.trips);
  Cost operator ~/(int n) => Cost((reads / n).ceil(), (writes / n).ceil(), (trips / n).ceil());
  @override
  String toString() => '$reads reads, $writes writes, $trips trips';
}

/// Counts what goes to the store as Firestore would bill and carry it:
/// each document read once per transaction, each document written or
/// deleted once per commit, and a round trip per group of reads asked for
/// together, per commit, and per read outside a transaction.
class Meter implements Store {
  Meter(this.inner);
  final MemoryStore inner;
  var _reads = 0, _writes = 0, _trips = 0;

  void reset() => _reads = _writes = _trips = 0;
  Cost get cost => Cost(_reads, _writes, _trips);

  var _wave = false;

  @override
  Future<Doc?> get(String path) {
    _reads++;
    if (!_wave) {
      _wave = true;
      _trips++;
      scheduleMicrotask(() => _wave = false);
    }
    return inner.get(path);
  }

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) => inner.transaction((tx) async {
    final m = _MeterTx(tx, this);
    final r = await body(m);
    _writes += m.written.length;
    _trips++; // the commit
    return r;
  });
}

class _MeterTx implements Tx {
  _MeterTx(this._inner, this._meter);
  final Tx _inner;
  final Meter _meter;
  final _seen = <String>{};
  final written = <String>{};
  var _wave = false;

  @override
  Future<Doc?> get(String path) {
    if (!written.contains(path) && _seen.add(path)) {
      _meter._reads++;
      if (!_wave) {
        _wave = true;
        _meter._trips++;
        scheduleMicrotask(() => _wave = false);
      }
    }
    return _inner.get(path);
  }

  @override
  void set(String path, Doc doc) {
    written.add(path);
    _inner.set(path, jsonDecode(jsonEncode(doc, toEncodable: encodeTime)) as Doc);
  }

  @override
  void delete(String path) {
    written.add(path);
    _inner.delete(path);
  }
}
