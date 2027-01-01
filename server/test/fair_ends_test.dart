import 'dart:math';

import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Clocks, endings and pips at the edges: a round that begins on the same
/// seat, someone already out going home, a game called off.
void main() {
  const v = '1.18.3';
  const ana = Player(uid: 'ana', name: 'Ana', version: v);
  const ben = Player(uid: 'ben', name: 'Ben', version: v);
  const cleo = Player(uid: 'cleo', name: 'Cleo', version: v);
  final by = {'ana': ana, 'ben': ben, 'cleo': cleo};
  late MemoryStore store;
  late DateTime now;
  late Referee ref;
  setUp(() async {
    store = MemoryStore();
    now = DateTime.utc(2027, 1, 1, 12);
    ref = Referee(store, rng: Random(3), clock: () => now);
    for (final p in by.values) {
      await ref.wallet(p, carry: 10000);
      await ref.hello(p, {'installId': '${p.uid}-install', 'name': p.name, 'version': p.version});
    }
  });
  Future<Doc> party(List<Player> people) async {
    var p = await ref.createParty(people.first);
    for (final x in people.skip(1)) {
      p = await ref.joinParty(x, p['code']! as String);
    }
    return p;
  }

  Doc match(Doc m) => store.docs['matches/${m['id']}']!;
  Doc secret(Doc m) => (store.docs['secrets/${m['id']}']!['state']! as Map).cast<String, Object?>();
  Player at(Doc m, int s) => by[(m['seats']! as List)[s]]!;
  void wait(int s) => now = now.add(Duration(seconds: s));
  int left(Doc m) => (match(m)['deadline']! as int) - now.millisecondsSinceEpoch;

  test('Goofspiel: a new round gets a fresh clock whoever bid last', () async {
    final p = await party([ana, ben]);
    final m = await ref.startMatch(ana, '${p['id']}', 'gops');
    final id = '${m['id']}';
    wait(1);
    await ref.move(at(m, 1), id, 0, {'bid': 3});
    wait(39);
    await ref.move(at(m, 0), id, 0, {'bid': 4});
    expect(left(m), greaterThanOrEqualTo(45000));
  });

  test('BS: whoever answered last and plays next gets the whole turn', () async {
    final p = await party([ana, ben]);
    final m = await ref.startMatch(ana, '${p['id']}', 'bs');
    final id = '${m['id']}';
    final a = match(m)['turn']! as int;
    await ref.move(
      at(m, a),
      id,
      match(m)['version']! as int,
      onlineGames['bs']!.autoMove(secret(m), a, Random(1)),
    );
    final b = match(m)['turn']! as int;
    expect(b, isNot(a));
    wait(13);
    await ref.move(at(m, b), id, 0, {'kind': 'pass'});
    expect(match(m)['turn'], b);
    expect(left(m), greaterThanOrEqualTo(40000));
  });

  test('Blackjack Showdown: last to bet plays first with a whole turn', () async {
    final p = await party([ana, ben]);
    final m = await ref.startMatch(ana, '${p['id']}', 'blackjack');
    final id = '${m['id']}';
    wait(1);
    await ref.move(at(m, 1), id, 0, onlineGames['blackjack']!.autoMove(secret(m), 1, Random(1)));
    wait(18);
    await ref.move(at(m, 0), id, 0, onlineGames['blackjack']!.autoMove(secret(m), 0, Random(1)));
    expect(left(m), greaterThanOrEqualTo(25000));
  });

  test('Goofspiel: two slow rounds far apart are not "two in a row"', () async {
    final p = await party([ana, ben]);
    final m = await ref.startMatch(ana, '${p['id']}', 'gops');
    final id = '${m['id']}';
    Future<void> bid(int s) =>
        ref.move(at(m, s), id, 0, onlineGames['gops']!.autoMove(secret(m), s, Random(1)));
    for (var r = 0; r < 6; r++) {
      if (r == 0 || r == 5) {
        await bid(1);
        wait(120);
        await ref.claimTimeout(at(m, 1), id);
      } else {
        await bid(0);
        await bid(1);
      }
    }
    expect(match(m)['standIns'], isEmpty);
  });

  for (final n in [2, 3]) {
    test('a tournament of $n ended before the money: buy-ins back', () async {
      final who = by.values.take(n).toList();
      final p = await party(who);
      final m = await ref.startMatch(ana, '${p['id']}', 'tourney', stake: 5000, options: {'field': 18});
      await ref.endMatch(ana, '${m['id']}');
      final b = [for (final x in who) store.docs['wallets/${x.uid}']!['balance']];
      expect(b, everyElement(10000));
    });
  }

  // (Ana plays as the bots would, Ben throws it all in.)
  for (final game in ['holdem', 'liars', 'blitz', 'blackjack']) {
    for (final people in [
      [ana, ben],
      [ana, ben, cleo],
    ]) {
      test(
        '$game, ${people.length} people and bots: someone already out goes home, and it plays on',
        () async {
          final p = await party(people);
          await ref.setBots(ana, '${p['id']}', [
            {'name': 'Pip', 'look': 'cap', 'difficulty': 'easy'},
            {'name': 'Pop', 'look': 'fin', 'difficulty': 'easy'},
          ]);
          final g = onlineGames[game]!;
          for (var tries = 0; tries < 60; tries++) {
            final m = await ref.startMatch(ana, '${p['id']}', game);
            final id = '${m['id']}', b = (m['seats']! as List).indexOf('ben');
            for (var i = 0; i < 400 && match(m)['status'] == 'live' && !g.isOut(secret(m), b); i++) {
              final turn = match(m)['turn'] as int?;
              for (final s in turn != null ? [turn] : [for (var k = 0; k < people.length; k++) k]) {
                if (match(m)['status'] != 'live' || g.isOut(secret(m), s)) continue;
                final shove = game == 'holdem' && s == b;
                try {
                  final sd = game == 'blackjack' ? BjShowdown.replay(secret(m)) : null;
                  final broke = sd == null
                      ? null
                      : sd.round == null
                      ? {'k': 'bet', 'amount': sd.maxBet(s)}
                      : {'k': 'move', 'm': 'hit'};
                  final mv = shove
                      ? {'kind': 'raise', 'amount': 1 << 20}
                      : (s == b ? broke : null) ?? g.autoMove(secret(m), s, Random(i));
                  await ref.move(at(m, s), id, match(m)['version']! as int, mv);
                } on RefereeError {
                  // (They had moved already, or can't raise.)
                  if (shove) await ref.move(at(m, s), id, match(m)['version']! as int, {'kind': 'call'});
                }
              }
            }
            if (match(m)['status'] != 'live' || match(m)['paused'] != null || !g.isOut(secret(m), b)) {
              if (match(m)['status'] == 'live') await ref.endMatch(ana, id);
              continue;
            }
            await ref.leaveParty(ben, '${p['id']}');
            expect(match(m)['status'], 'live');
            expect(match(m)['paused'], isNull);
            return;
          }
          fail('Ben was never out with the game still on');
        },
      );
    }
  }

  test('blocking the friend you play for a stake is not a way to win it', () async {
    final p = await party([ana, ben]);
    await ref.startMatch(ana, '${p['id']}', 'connect4', stake: 1000);
    await ref.block(ana, 'ben');
    expect(store.docs['wallets/ana']!['balance'], 10000);
    expect(store.docs['wallets/ben']!['balance'], 10000);
  });

  test('one on one: the other leaves while your phone is locked: you win', () async {
    final p = await party([ana, ben]);
    final m = await ref.startMatch(ana, '${p['id']}', 'connect4', stake: 1000);
    await ref.standAside(ben, '${m['id']}');
    // (Ana's turn now.)
    await ref.forfeit(ana, '${m['id']}');
    expect(store.docs['wallets/ben']!['balance'], 11000);
  });
}
