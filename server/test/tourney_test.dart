import 'dart:math';

import 'package:duel_engine/poker/tournament.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// The poker tournament with the party: a field filled with bots, every
/// table on the clock (any phone claims what's due), moves checked by the
/// hand, people who leave sitting out (still paid by place), the hole cam
/// once you're out, the prizes by place.
void main() {
  const v = '1.10.0';
  const luca = Player(uid: 'luca', name: 'Luca', version: v),
      sam = Player(uid: 'sam', name: 'Sam', version: v),
      kim = Player(uid: 'kim', name: 'Kim', version: v);
  final people = {'luca': luca, 'sam': sam, 'kim': kim};

  var now = DateTime(2026);
  Future<(Referee, String)> party(List<Player> who, {List<Map<String, Object?>> bots = const []}) async {
    now = DateTime(2026);
    final ref = Referee(MemoryStore(), rng: Random(7), clock: () => now);
    final p = await ref.createParty(who.first);
    for (final x in who) {
      await ref.wallet(x, carry: 10000);
    }
    for (final x in who.skip(1)) {
      await ref.joinParty(x, p['code']! as String);
    }
    if (bots.isNotEmpty) await ref.setBots(who.first, p['id']! as String, bots);
    return (ref, p['id']! as String);
  }

  Tournament tour(Map<String, Object?> m) =>
      Tournament.fromJson(((m['state']! as Map)['t']! as Map).cast<String, Object?>());
  Future<int> balance(Referee ref, String uid) async =>
      (await ref.store.get('wallets/$uid'))!['balance']! as int;
  Future<Map<String, Object?>?> hands(Referee ref, Map<String, Object?> m, String uid) =>
      ref.store.get('matches/${m['id']}/hands/$uid');

  /// On to the next thing due, claimed by [by].
  Future<Map<String, Object?>> tick(Referee ref, Map<String, Object?> m, {Player by = luca}) async {
    final d = m['deadline'] as int?;
    if (d != null) now = DateTime.fromMillisecondsSinceEpoch(max(now.millisecondsSinceEpoch, d));
    return ref.claimTimeout(by, m['id']! as String);
  }

  /// The person to act anywhere (and where), if any.
  ({Entrant e, int table, int no})? toAct(Map<String, Object?> m) {
    final t = tour(m);
    for (var n = 0; n < t.tables.length; n++) {
      final tt = t.tables[n];
      final seat = tt.turn, h = tt.hand;
      if (seat == null || h == null) continue;
      final e = t.at(n, seat);
      if (e != null && e.person && !e.away && !e.left) return (e: e, table: n, no: h.no);
    }
    return null;
  }

  /// Plays on to the end: people call (or check), everything else on the
  /// clock. [skip]: people who never act (their clocks run out).
  Future<Map<String, Object?>> playOut(
    Referee ref,
    Map<String, Object?> m, {
    Set<String> skip = const {},
  }) async {
    for (var i = 0; i < 20000 && m['status'] == 'live'; i++) {
      final who = toAct(m);
      if (who != null && !skip.contains(who.e.id)) {
        m = await ref.move(people[who.e.id]!, m['id']! as String, 0, {
          'k': 'act',
          'table': who.table,
          'no': who.no,
          'kind': 'call',
        });
        continue;
      }
      m = await tick(ref, m);
    }
    return m;
  }

  test('a party of two and a bot: a field of 12, the seat draw, then every table on the clock', () async {
    final (ref, id) = await party(
      [luca, sam],
      bots: [
        {'name': 'Robo', 'look': 'fin', 'difficulty': 'hard'},
      ],
    );
    var m = await ref.startMatch(luca, id, 'tourney', stake: 500, options: const {'field': 12});
    expect(await balance(ref, 'luca'), 9500);
    expect(await balance(ref, 'sam'), 9500);
    var t = tour(m);
    expect(t.field, 12);
    expect(t.tables, hasLength(2));
    expect(t.entrants.where((e) => e.person).map((e) => e.id).toSet(), {'luca', 'sam'});
    expect(t.entrants.any((e) => e.name == 'Robo' && !e.person), isTrue);
    expect(t.entrants.map((e) => e.name).toSet(), hasLength(12));
    // The first hands come with the seat draw, timed to show once it's
    // over (4 seconds): no phone has to ask for them.
    expect(t.startedAt, now.millisecondsSinceEpoch + 4000);
    expect(t.tables.every((x) => x.hand?.at == t.startedAt), isTrue);
    expect(m['deadline'], greaterThan(t.startedAt));
    // Too early: nothing to claim, nothing changes.
    final v0 = m['version'];
    m = await ref.claimTimeout(sam, m['id']! as String);
    expect(m['version'], v0);
    t = tour(m);
    // No shuffles or hole cards in what everyone reads; your own cards in
    // your hands doc.
    final public = (m['state']! as Map)['t']! as Map;
    expect('$public'.contains('seed'), isFalse);
    expect('$public'.contains('holes'), isFalse);
    final me = t.byId('luca')!;
    final mine = (await hands(ref, m, 'luca'))!['me']! as Map;
    expect(mine['table'], me.table);
    expect(mine['no'], t.tables[me.table].hand!.no);
    expect(mine['cards'], hasLength(2));
    expect((await hands(ref, m, 'luca'))!['cam'], isNull);
  });

  test('played to the end: the pot paid by place, bots\' shares to the bank', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(
      luca,
      id,
      'tourney',
      stake: 500,
      options: const {'field': 12, 'level': 'easy'},
    );
    m = await playOut(ref, m);
    expect(m['status'], 'over');
    final t = tour(m);
    expect(t.over, isTrue);
    final payouts = ((m['result']! as Map)['payouts']! as Map).cast<String, int>();
    final seats = (m['seats']! as List).cast<String>();
    for (final uid in ['luca', 'sam']) {
      final e = t.byId(uid)!;
      final prize = Tournament.prizeIn(500 * 12, e.place!, 12);
      expect(payouts['${seats.indexOf(uid)}'] ?? 0, prize);
      expect(await balance(ref, uid), 9500 + prize);
    }
  });

  test('a wrong move, an old hand, someone else\'s turn: refused', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'tourney', options: const {'field': 12});
    for (var i = 0; i < 200 && toAct(m) == null; i++) {
      m = await tick(ref, m);
    }
    final who = toAct(m)!;
    final other = who.e.id == 'luca' ? sam : luca;
    final mid = m['id']! as String;
    Future<void> refused(Player p, Map<String, Object?> move) => expectLater(
      ref.move(p, mid, 0, move),
      throwsA(isA<RefereeError>().having((e) => e.status, 'status', 400)),
    );
    await refused(other, {'k': 'act', 'table': who.table, 'no': who.no, 'kind': 'call'});
    await refused(people[who.e.id]!, {'k': 'act', 'table': who.table, 'no': who.no - 1, 'kind': 'call'});
    await refused(people[who.e.id]!, {
      'k': 'act',
      'table': who.table,
      'no': who.no,
      'kind': 'raise',
      'amount': 1,
    });
    m = await ref.move(people[who.e.id]!, mid, 0, {
      'k': 'act',
      'table': who.table,
      'no': who.no,
      'kind': 'fold',
    });
    final h = tour(m).tables[who.table].hand!;
    expect(h.no != who.no || h.moves.any((x) => x[0] == 0), isTrue);
  });

  test('your clock runs out: you sit out (check or fold) until you say you\'re back', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'tourney', options: const {'field': 12});
    for (var i = 0; i < 300 && toAct(m)?.e.id != 'sam'; i++) {
      final who = toAct(m);
      if (who != null) {
        m = await ref.move(luca, m['id']! as String, 0, {
          'k': 'act',
          'table': who.table,
          'no': who.no,
          'kind': 'call',
        });
      } else {
        m = await tick(ref, m);
      }
    }
    expect(toAct(m)?.e.id, 'sam');
    // Sam's 30 seconds run out: anyone's claim plays it for him.
    m = await tick(ref, m);
    expect(tour(m).byId('sam')!.away, isTrue);
    // Sitting out, his hands fold (counted: his phone tells him when he's
    // back).
    for (var i = 0; i < 400 && tour(m).byId('sam')!.autoFolds == 0; i++) {
      final who = toAct(m);
      m = who == null
          ? await tick(ref, m)
          : await ref.move(luca, m['id']! as String, 0, {
              'k': 'act',
              'table': who.table,
              'no': who.no,
              'kind': 'call',
            });
    }
    expect(tour(m).byId('sam')!.autoFolds, greaterThan(0));
    expect(tour(m).byId('luca')!.autoFolds, 0);
    m = await ref.move(sam, m['id']! as String, 0, {'k': 'back'});
    expect(tour(m).byId('sam')!.away, isFalse);
  });

  test('Next hand: once everyone still in at the table has seen it, the next comes at once', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'tourney', options: const {'field': 12, 'seating': 'together'});
    final mid = m['id']! as String;
    final table = tour(m).byId('luca')!.table;
    expect(tour(m).byId('sam')!.table, table);
    // Play until a hand at their table is over on the clock, both still in.
    LiveHand? over(Map<String, Object?> m) {
      final h = tour(m).tables[table].hand;
      final after = h?.after;
      if (h == null || h.settled || after == null || h.ends! <= now.millisecondsSinceEpoch) return null;
      final both = ['luca', 'sam'].every((uid) {
        final k = h.seats.indexOf(tour(m).byId(uid)!.seat);
        return k >= 0 && after[k] > 0;
      });
      return both ? h : null;
    }

    for (var i = 0; i < 400 && over(m) == null; i++) {
      final who = toAct(m);
      m = who == null
          ? await tick(ref, m)
          : await ref.move(people[who.e.id]!, mid, 0, {
              'k': 'act',
              'table': who.table,
              'no': who.no,
              'kind': 'call',
            });
    }
    final h = over(m)!;
    // Luca's seen it: Sam hasn't yet, so it waits for its time.
    m = await ref.move(luca, mid, 0, {'k': 'next', 'table': table, 'no': h.no});
    expect(tour(m).tables[table].hand!.no, h.no);
    expect(tour(m).tables[table].hand!.settled, isFalse);
    // An old hand, another table: nothing happens (and no error).
    m = await ref.move(sam, mid, 0, {'k': 'next', 'table': table, 'no': h.no - 1});
    expect(tour(m).tables[table].hand!.no, h.no);
    // Sam too: settled and the next one dealt there and then.
    m = await ref.move(sam, mid, 0, {'k': 'next', 'table': table, 'no': h.no});
    final next = tour(m).tables[table].hand!;
    expect(next.no, h.no + 1);
    expect(next.at, lessThan(h.ends!));
  });

  test('leaving: you sit out and the rest play on; with everyone gone it plays itself out', () async {
    final (ref, id) = await party([luca, sam, kim]);
    var m = await ref.startMatch(luca, id, 'tourney', stake: 500, options: const {'field': 18});
    m = await tick(ref, m);
    m = await ref.forfeit(sam, m['id']! as String);
    expect(m['status'], 'live');
    expect(m['paused'], isNull);
    expect(tour(m).byId('sam')!.left, isTrue);
    // Back in: dealt in again.
    m = await ref.rejoin(sam, m['id']! as String);
    expect(tour(m).byId('sam')!.left, isFalse);
    m = await ref.forfeit(sam, m['id']! as String);
    m = await ref.forfeit(kim, m['id']! as String);
    expect(m['status'], 'live');
    m = await ref.forfeit(luca, m['id']! as String);
    // Nobody left to watch: straight to the end, prizes by place all the
    // same.
    expect(m['status'], 'over');
    final t = tour(m);
    expect(t.over, isTrue);
    final seats = (m['seats']! as List).cast<String>();
    final payouts = ((m['result']! as Map)['payouts']! as Map).cast<String, int>();
    for (final uid in ['luca', 'sam', 'kim']) {
      final prize = Tournament.prizeIn(500 * 18, t.byId(uid)!.place!, 18);
      expect(payouts['${seats.indexOf(uid)}'] ?? 0, prize);
    }
  });

  test('nobody still playing (out of chips, or left): over at once, the party isn\'t kept waiting', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'tourney', stake: 500, options: const {'field': 12});
    // Neither acts: both blinded away. The moment the second is out, it's
    // over (the bots don't play on for the podium).
    for (var i = 0; i < 20000 && m['status'] == 'live'; i++) {
      m = await tick(ref, m);
      final t = tour(m);
      if (!t.byId('luca')!.live && !t.byId('sam')!.live) break;
    }
    final t = tour(m);
    expect([t.byId('luca')!.live, t.byId('sam')!.live], [false, false]);
    expect(m['status'], 'over');
    expect(t.over, isTrue);
    final seats = (m['seats']! as List).cast<String>();
    final payouts = ((m['result']! as Map)['payouts']! as Map).cast<String, int>();
    for (final uid in ['luca', 'sam']) {
      expect(payouts['${seats.indexOf(uid)}'] ?? 0, Tournament.prizeIn(500 * 12, t.byId(uid)!.place!, 12));
    }
  });

  for (final paid in [false, true]) {
    test(
      'the host ends it ${paid ? 'in the money: places as the chips stand' : 'before the money: buy-ins back'}',
      () async {
        final (ref, id) = await party([luca, sam]);
        var m = await ref.startMatch(luca, id, 'tourney', stake: 5000, options: const {'field': 12});
        bool inMoney() => Tournament.prizeIn(5000 * 12, tour(m).left, 12) > 0;
        for (var i = 0; paid ? i < 20000 && !inMoney() : i < 40; i++) {
          final who = toAct(m);
          m = who == null || (paid && i.isOdd)
              ? await tick(ref, m)
              : await ref.move(people[who.e.id]!, m['id']! as String, 0, {
                  'k': 'act',
                  'table': who.table,
                  'no': who.no,
                  'kind': paid ? 'fold' : 'call',
                });
        }
        expect(m['status'], 'live');
        expect(inMoney(), paid);
        final standings = tour(m).standings;
        m = await ref.endMatch(luca, m['id']! as String);
        expect(m['status'], 'over');
        final seats = (m['seats']! as List).cast<String>();
        final payouts = ((m['result']! as Map)['payouts']! as Map).cast<String, int>();
        for (final uid in ['luca', 'sam']) {
          final k = standings.indexWhere((e) => e.id == uid);
          final place = standings[k].place ?? k + 1;
          expect(
            payouts['${seats.indexOf(uid)}'] ?? 0,
            paid
                ? Tournament.prizeIn(5000 * 12, place, 12)
                : standings[k].live
                ? 5000
                : 0,
          );
        }
      },
    );
  }

  test('the host sits out (left) and can still end it for everyone', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'tourney', stake: 500, options: const {'field': 12});
    m = await tick(ref, m);
    m = await ref.forfeit(luca, m['id']! as String);
    expect(m['status'], 'live', reason: 'Sam still plays');
    expect(m['paused'], isNull, reason: 'a tournament never waits on the host');
    expect((await ref.store.get('parties/$id'))!['host'], 'luca', reason: 'the crown stays');
    await expectLater(ref.endMatch(sam, m['id']! as String), throwsA(isA<RefereeError>()));
    m = await ref.endMatch(luca, m['id']! as String);
    expect(m['status'], 'over');
    expect(m['result'], containsPair('reason', 'ended'));
  });

  test('out of it: the hole cam, live at tables with nobody still in', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'tourney', options: const {'field': 12});
    // Sam never acts: blinded away until he's out.
    m = await playOut(ref, m, skip: {'sam'});
    expect(tour(m).byId('sam')!.live, isFalse);
    final cam = (await hands(ref, m, 'sam'))!['cam'];
    expect(cam, isA<Map<Object?, Object?>>());
  });

  test('buy-ins: the lounge\'s, else free; an old app is asked to update', () async {
    final (ref, id) = await party([luca, sam]);
    var m = await ref.startMatch(luca, id, 'tourney', stake: 777);
    expect(m['stake'], 0);
    await ref.endMatch(luca, m['id']! as String);
    m = await ref.startMatch(luca, id, 'tourney', stake: 5000);
    expect(m['stake'], 5000);
    expect(tour(m).field, 18);
    await ref.endMatch(luca, m['id']! as String);
    const old = Player(uid: 'kim', name: 'Kim', version: '1.9.2');
    await ref.wallet(old, carry: 100);
    final p = await ref.store.get('parties/$id');
    await ref.joinParty(old, p!['code']! as String);
    await expectLater(
      ref.startMatch(luca, id, 'tourney'),
      throwsA(isA<RefereeError>().having((e) => e.message, 'message', contains('Kim needs the latest Duel'))),
    );
  });
}
