import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Writes that aren't needed aren't made: a person's own cards only when
/// they change, a check-in only now and then, the lobby's tables only
/// when the bots have played on.
void main() {
  const luca = Player(uid: 'luca', name: 'Luca', version: '1.12.0');
  const sam = Player(uid: 'sam', name: 'Sam', version: '1.12.0');
  const kim = Player(uid: 'kim', name: 'Kim', version: '1.12.0');
  final people = {'luca': luca, 'sam': sam, 'kim': kim};

  late Writes store;
  late Referee ref;
  var now = DateTime.utc(2026, 12, 1, 12);

  setUp(() async {
    now = DateTime.utc(2026, 12, 1, 12);
    store = Writes(MemoryStore());
    ref = Referee(store, rng: Random(6), clock: () => now);
    for (final p in people.values) {
      await ref.wallet(p, carry: 50000);
    }
  });

  Future<Doc> start(String game, {int stake = 0}) async {
    final p = await ref.createParty(luca);
    await ref.joinParty(sam, p['code']! as String);
    await ref.joinParty(kim, p['code']! as String);
    return ref.startMatch(luca, p['id']! as String, game, stake: stake);
  }

  Future<Doc> secret(String id) async => (await store.inner.get('secrets/$id'))!['state']! as Doc;

  group("a person's own cards", () {
    test("Hold'em: dealt to everyone at the start, then written only with a new hand", () async {
      var m = await start('holdem');
      final id = m['id']! as String;
      expect(store.set.where((p) => p.contains('/hands/')).toSet(), {
        for (final uid in people.keys) 'matches/$id/hands/$uid',
      });
      final game = onlineGames['holdem']!;
      final rng = Random(2);
      var handWrites = 0, moves = 0, deals = 0;
      for (; moves < 60 && m['status'] == 'live'; moves++) {
        final seat = m['turn']! as int;
        final uid = (m['seats']! as List)[seat] as String;
        final before = await secret(id);
        final dealt = (before['hands']! as List).length;
        store.set.clear();
        m = await ref.move(people[uid]!, id, m['version']! as int, game.autoMove(before, seat, rng));
        final after = await secret(id);
        final hands = store.set.where((p) => p.contains('/hands/')).toList();
        handWrites += hands.length;
        if ((after['hands']! as List).length == dealt) {
          expect(hands, isEmpty, reason: 'move $moves is inside a hand: nobody has new cards');
        } else {
          deals++;
        }
        // What each phone reads is always what the referee would send.
        for (final (i, s) in (m['seats']! as List).indexed) {
          expect(
            await store.inner.get('matches/$id/hands/$s').then((d) => d!..remove('expireAt')),
            game.private(after, i),
            reason: "$s's cards after move $moves",
          );
        }
      }
      expect(deals, greaterThan(1), reason: 'a few hands were played');
      expect(handWrites, lessThanOrEqualTo(deals * people.length));
      expect(handWrites, lessThan(moves * people.length), reason: 'it used to be ${people.length} a move');
    });

    test("Liar's Dice: a bid changes nobody's dice; a call rolls everyone's again", () async {
      var m = await start('liars');
      final id = m['id']! as String;
      final game = onlineGames['liars']!;
      final rng = Random(3);
      for (var i = 0; i < 80 && m['status'] == 'live'; i++) {
        final seat = m['turn']! as int;
        final uid = (m['seats']! as List)[seat] as String;
        final before = await secret(id);
        final move = game.autoMove(before, seat, rng);
        store.set.clear();
        m = await ref.move(people[uid]!, id, m['version']! as int, move);
        final after = await secret(id);
        final changed = {
          for (final (j, s) in (m['seats']! as List).indexed)
            if (!_same(game.private(before, j), game.private(after, j))) 'matches/$id/hands/$s',
        };
        expect(store.set.where((p) => p.contains('/hands/')).toSet(), changed, reason: 'after $move');
      }
    });

    test('a pause, a bot sitting in and coming back leave everyone with the right cards', () async {
      var m = await start('holdem');
      final id = m['id']! as String;
      final game = onlineGames['holdem']!;
      Future<void> right(String when) async {
        final state = await secret(id);
        for (final (i, s) in (m['seats']! as List).indexed) {
          final mine = await store.inner.get('matches/$id/hands/$s');
          expect(mine!..remove('expireAt'), game.private(state, i), reason: "$s's cards $when");
        }
      }

      m = await ref.forfeit(sam, id);
      expect(m['paused'], isNotNull);
      await right('while paused');
      m = await ref.decide(luca, id, 'bot');
      await right('with a bot sitting in');
      m = await ref.rejoin(sam, id);
      await right('once Sam is back');
      // A game from before the marks (its secret has none): the next move
      // writes everyone's, then it's lean again.
      await store.inner.transaction((tx) async {
        final s = (await tx.get('secrets/$id'))!..remove('hands');
        tx.set('secrets/$id', s);
      });
      for (var i = 0; i < 2; i++) {
        final seat = m['turn']! as int;
        final uid = (m['seats']! as List)[seat] as String;
        final before = await secret(id);
        final dealt = (before['hands']! as List).length;
        store.set.clear();
        m = await ref.move(people[uid]!, id, m['version']! as int, game.autoMove(before, seat, Random(i)));
        if (((await secret(id))['hands']! as List).length != dealt) break;
        expect(store.set.where((p) => p.contains('/hands/')), hasLength(i == 0 ? 3 : 0));
        await right('after move $i');
      }
    });
  });

  group('check-ins at a shared table', () {
    Future<int> stamp(String key) async => (await store.inner.get('here/cash.kitchen'))![key]! as int;

    test('one in two is saved, and a phone that keeps checking in is never taken for gone', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
      var saved = 0;
      for (var i = 0; i < 60; i++) {
        now = now.add(Presence.beatEvery);
        store.set.clear();
        // Sam's phone checks in half a beat after Luca's.
        var t = await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
        if (store.set.contains('here/cash.kitchen')) saved++;
        now = now.add(const Duration(milliseconds: 2500));
        t = await ref.cashTick(sam, 'kitchen', here: true, device: 'tablet');
        now = now.subtract(const Duration(milliseconds: 2500));
        // Whoever's turn it is folds (a turn left to run out is another story).
        final turn = t['turn'] as int?;
        final who = turn == null ? null : ((t['seats']! as List)[turn] as Map)['id'];
        if (people[who] case final p?) {
          t = await ref.cashMove(p, 'kitchen', t['version']! as int, {'kind': 'fold'});
        }
        for (final s in (t['seats']! as List).whereType<Map<Object?, Object?>>()) {
          if (s['id'] == null) continue;
          expect(s['away'], isNot(true), reason: '${s['id']} after ${i * 5} s');
          expect(s['sittingOut'], isNot(true));
        }
        final age = now.millisecondsSinceEpoch - await stamp('luca');
        expect(age, lessThanOrEqualTo((Presence.saveEvery + Presence.beatEvery).inMilliseconds));
      }
      expect(saved, inInclusiveRange(28, 31), reason: 'every other check-in of 60');
      expect(await stamp('luca:phone'), await stamp('luca'));
    });

    test('two check-ins lost in a row are forgiven; a phone gone 20 s is sat out', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      var t = await ref.cashSit(sam, 'kitchen', 1000, checksIn: true);
      bool away(String uid) =>
          (t['seats']! as List).whereType<Map<Object?, Object?>>().firstWhere(
            (s) => s['id'] == uid,
          )['away'] ==
          true;
      Future<void> beat({bool samToo = true}) async {
        now = now.add(Presence.beatEvery);
        t = await ref.cashTick(luca, 'kitchen', here: true);
        if (samToo) t = await ref.cashTick(sam, 'kitchen', here: true);
      }

      // The worst case: Sam's last saved check-in is a beat old when two go
      // missing.
      await beat();
      await beat();
      await beat(samToo: false);
      await beat(samToo: false);
      expect(away('sam'), isFalse, reason: 'two lost check-ins');
      await beat();
      expect(away('sam'), isFalse);
      // Gone: after 20 s without a word the table stops waiting.
      for (var i = 0; i < 5; i++) {
        await beat(samToo: false);
      }
      expect(away('sam'), isTrue);
      // Back with the next check-in.
      await beat();
      expect(away('sam'), isFalse);
    });

    test("a table's check-ins go by themselves a month after the last one", () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      final here = (await store.inner.get('here/cash.kitchen'))!;
      expect(DateTime.parse('${here['expireAt']}'), now.add(Presence.idleFor));
      expect(here['luca'], now.millisecondsSinceEpoch);
      // The date is nobody's check-in.
      now = now.add(Presence.beatEvery);
      final t = await ref.cashTick(luca, 'kitchen', here: true);
      expect(
        (t['seats']! as List).whereType<Map<Object?, Object?>>().where((s) => s['away'] == true),
        isEmpty,
      );
    });

    test('stepping away is heard at once, whatever was saved when', () async {
      await ref.cashSit(luca, 'kitchen', 1000, checksIn: true);
      now = now.add(const Duration(seconds: 3));
      await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      store.set.clear();
      await ref.cashTick(luca, 'kitchen', away: true, device: 'phone');
      expect(store.set, contains('here/cash.kitchen'));
      final here = (await store.inner.get('here/cash.kitchen'))!;
      expect(
        now.millisecondsSinceEpoch - (here['luca']! as int),
        greaterThan(Presence.goneAfter.inMilliseconds),
      );
      // And coming back is saved at once too (the last time kept is old).
      store.set.clear();
      await ref.cashTick(luca, 'kitchen', here: true, device: 'phone');
      expect(store.set, contains('here/cash.kitchen'));
    });
  });

  group('lobbies', () {
    test('looking at the cash tables again saves nothing until the bots have played on', () async {
      final first = await ref.cashLobby(luca);
      expect(store.set.where((p) => p.startsWith('cash/')), hasLength(4), reason: 'the tables are made');
      store.set.clear();
      for (var i = 0; i < 7; i++) {
        now = now.add(const Duration(seconds: 15));
        final again = await ref.cashLobby(luca);
        expect(again['tables'], first['tables'], reason: 'the same tables ${(i + 1) * 15} s on');
      }
      expect(store.set, isEmpty);
      now = now.add(const Duration(seconds: 15));
      final later = await ref.cashLobby(luca);
      expect(store.set.where((p) => p.startsWith('cash/')), hasLength(4));
      expect(
        ((later['tables']! as List).first as Map)['hands'],
        greaterThan(((first['tables']! as List).first as Map)['hands'] as int),
      );
      // Sitting down still catches the table up to the minute.
      now = now.add(const Duration(seconds: 61));
      final t = await ref.cashSit(luca, 'kitchen', 1000);
      expect(t['hands'], greaterThan(((later['tables']! as List).first as Map)['hands'] as int));
    });

    test("the blackjack lobby doesn't read the shoes of tables nobody is at", () async {
      await ref.bjLobby(luca);
      store.read.clear();
      store.set.clear();
      now = now.add(const Duration(seconds: 15));
      await ref.bjLobby(luca);
      expect(store.read.where((p) => p.startsWith('bjSecrets/')), isEmpty);
      expect(store.set, isEmpty);
      // Someone's there: that table is caught up as before.
      await ref.bjSit(sam, 'corner', checksIn: true);
      store.read.clear();
      await ref.bjLobby(luca);
      expect(store.read.where((p) => p.startsWith('bjSecrets/')), ['bjSecrets/corner']);
    });

    test('a blackjack check-in reads the shoe only when the table has a step to take', () async {
      await ref.bjSit(sam, 'corner', checksIn: true);
      var quietTicks = 0, steps = 0;
      for (var i = 0; i < 30; i++) {
        now = now.add(const Duration(seconds: 3));
        store.read.clear();
        store.set.clear();
        final before = (await store.inner.get('bj/corner'))!['version'];
        final t = await ref.bjTick(sam, 'corner', here: true, device: 'phone');
        if (t['phase'] == 'betting' &&
            !((t['wants'] as Map?) ?? const {}).containsKey('${_seatOf(t, 'sam')}')) {
          await ref.bjBet(sam, 'corner', 10);
          continue;
        }
        if (t['version'] == before) {
          quietTicks++;
          expect(store.read, isNot(contains('bjSecrets/corner')), reason: 'tick $i changed nothing');
          expect(store.set.where((p) => p.startsWith('bj')), isEmpty);
        } else {
          steps++;
        }
      }
      expect(quietTicks, greaterThan(5));
      expect(steps, greaterThan(0), reason: 'and the table still moves on when something is due');
    });
  });

  test("a party's code is written with the party once, then not with every change", () async {
    final p = await ref.createParty(luca);
    final code = 'codes/${p['code']}';
    expect(store.set, contains(code));
    store.set.clear();
    await ref.joinParty(sam, p['code']! as String);
    await ref.setMode(luca, p['id']! as String, 'vote');
    await ref.setBots(luca, p['id']! as String, [
      {'name': 'Pip', 'look': 'cap', 'difficulty': 'easy'},
    ]);
    expect(store.set, isNot(contains(code)));
    expect(store.set.where((s) => s.startsWith('parties/')), hasLength(3));
    // The code still finds it, and still goes when the party does.
    expect((await ref.joinParty(kim, p['code']! as String))['members'], hasLength(3));
    for (final who in [luca, sam, kim]) {
      await ref.leaveParty(who, p['id']! as String);
    }
    expect(await store.inner.get(code), isNull);
  });
}

int? _seatOf(Doc t, String uid) {
  final i = (t['seats']! as List).indexWhere((s) => s is Map && s['id'] == uid);
  return i < 0 ? null : i;
}

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) return a.length == b.length && a.keys.every((k) => _same(a[k], b[k]));
  if (a is List && b is List) {
    return a.length == b.length && [for (var i = 0; i < a.length; i++) _same(a[i], b[i])].every((x) => x);
  }
  return a == b;
}

/// Notes every document read and written through it.
class Writes implements Store {
  Writes(this.inner);
  final MemoryStore inner;
  final set = <String>[];
  final read = <String>[];

  @override
  Future<Doc?> get(String path) {
    read.add(path);
    return inner.get(path);
  }

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) => inner.transaction((tx) => body(_Tx(tx, this)));
}

class _Tx implements Tx {
  _Tx(this._inner, this._log);
  final Tx _inner;
  final Writes _log;

  @override
  Future<Doc?> get(String path) {
    if (!_log.read.contains(path)) _log.read.add(path);
    return _inner.get(path);
  }

  @override
  void set(String path, Doc doc) {
    _log.set.add(path);
    _inner.set(path, doc);
  }

  @override
  void delete(String path) => _inner.delete(path);
}
