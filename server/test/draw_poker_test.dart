import 'dart:convert';
import 'dart:math';

import 'package:duel_engine/poker/tournament.dart';
import 'package:duel_server/duel_server.dart';
import 'package:test/test.dart';

/// Five-card draw online, at the Sit & Go and in the tournament: whole
/// games of random play. What everyone reads never holds a card of a hand
/// still being played; each player's own five (and the new ones after
/// their swap) come privately; an older app is told to update.
void main() {
  const v = '1.16.0';
  const luca = Player(uid: 'luca', name: 'Luca', version: v),
      sam = Player(uid: 'sam', name: 'Sam', version: v);
  var now = DateTime.utc(2026, 12, 20);
  final bots = [
    {'name': 'Pip', 'look': 'cap', 'difficulty': 'easy'},
    {'name': 'Finn', 'look': 'fin', 'difficulty': 'hard'},
  ];

  Future<(Referee, MemoryStore, String)> party(int seed, {bool withBots = true}) async {
    now = DateTime.utc(2026, 12, 20);
    final store = MemoryStore();
    final ref = Referee(store, rng: Random(seed), clock: () => now);
    final p = await ref.createParty(luca);
    await ref.joinParty(sam, p['code']! as String);
    if (withBots) await ref.setBots(luca, p['id']! as String, bots);
    return (ref, store, p['id']! as String);
  }

  Future<Map<String, Object?>> secret(MemoryStore s, Map<String, Object?> m) async =>
      ((await s.get('secrets/${m['id']}'))!['state']! as Map).cast<String, Object?>();

  for (var seed = 0; seed < 12; seed++) {
    test('a Sit & Go of five-card draw, random play, seed $seed', () async {
      final (ref, store, id) = await party(seed);
      final rng = Random(seed * 7 + 1);
      var m = await ref.startMatch(luca, id, 'holdem', options: const {'game': 'draw'});
      final mid = m['id']! as String;
      expect((m['state']! as Map)['game'], 'draw');
      var swaps = 0;
      for (var i = 0; i < 2000 && m['status'] == 'live'; i++) {
        final t = PokerGame.replay(await secret(store, m));
        final hand = ((m['state']! as Map)['hands']! as List).last as Map;
        final open = jsonEncode(hand);
        for (final p in t.hand.players) {
          expect(p.hole, hasLength(5));
          for (final c in p.hole) {
            expect(open, isNot(contains('"$c"')), reason: 'a card in play, in what everyone reads');
          }
        }
        final turn = m['turn']! as int;
        for (final (uid, seat) in [
          for (final (s, uid) in (m['seats']! as List).indexed)
            if (uid == 'luca' || uid == 'sam') (uid, s),
        ]) {
          final at = t.seats.indexOf(seat);
          if (at < 0) continue;
          final mine = (await store.get('matches/$mid/hands/$uid'))!;
          final no = '${((m['state']! as Map)['hands']! as List).length - 1}';
          final p = t.hand.players[at];
          final cards = ((mine['drawn'] as Map?)?[no] ?? (mine['hands']! as Map)[no]) as List;
          expect(cards, [for (final c in p.hole) '$c'], reason: 'the five they hold');
          expect((mine['drawn'] as Map?)?.containsKey(no) ?? false, p.swapped != null);
        }
        final p = (m['seats']! as List)[turn] == 'luca' ? luca : sam;
        Map<String, Object?> move;
        if (t.hand.drawing) {
          await expectLater(
            ref.move(p, mid, m['version']! as int, {'kind': 'fold'}),
            throwsA(isA<RefereeError>()),
          );
          await expectLater(
            ref.move(p, mid, m['version']! as int, {'kind': 'swap', 'amount': 32}),
            throwsA(isA<RefereeError>()),
          );
          move = {'kind': 'swap', 'amount': rng.nextInt(32)};
          swaps++;
        } else {
          await expectLater(
            ref.move(p, mid, m['version']! as int, {'kind': 'swap', 'amount': 1}),
            throwsA(isA<RefereeError>()),
          );
          move = switch (rng.nextInt(8)) {
            0 => {'kind': 'fold'},
            7 => {'kind': 'raise', 'amount': rng.nextInt(900) + 40},
            _ => {'kind': 'call'},
          };
        }
        if (rng.nextInt(12) == 0) {
          now = now.add(const Duration(minutes: 2));
          m = await ref.claimTimeout(p == luca ? sam : luca, mid);
          continue;
        }
        try {
          m = await ref.move(p, mid, m['version']! as int, move);
        } on RefereeError {
          m = await ref
              .move(p, mid, m['version']! as int, {'kind': 'check'})
              .catchError((Object _) => ref.move(p, mid, m['version']! as int, {'kind': 'call'}));
        }
        now = now.add(const Duration(seconds: 3));
      }
      expect(m['status'], 'over');
      expect(swaps, greaterThan(0));
    });
  }

  test('a party tournament of five-card draw plays to its champion; hands in play stay secret', () async {
    final (ref, store, id) = await party(3, withBots: false);
    final people = {'luca': luca, 'sam': sam};
    final rng = Random(5);
    var m = await ref.startMatch(luca, id, 'tourney', options: const {'field': 12, 'game': 'draw'});
    final mid = m['id']! as String;
    Tournament tour(Object? state) =>
        Tournament.fromJson(((state! as Map)['t']! as Map).cast<String, Object?>());
    expect(tour(m['state']).variant.name, 'draw');
    var swaps = 0;
    for (var i = 0; i < 20000 && m['status'] == 'live'; i++) {
      final t = tour(m['state']);
      if (i < 400) {
        final full = tour(await secret(store, m));
        for (final (n, table) in full.tables.indexed) {
          final h = table.hand;
          if (h == null || h.over) continue;
          final open = jsonEncode((((m['state']! as Map)['t']! as Map)['tables']! as List)[n]);
          for (final c in [...?h.holes?.values.expand((x) => x), ...?h.drawn?.values.expand((x) => x)]) {
            expect(open, isNot(contains('"$c"')), reason: 'a card in play, in what everyone reads');
          }
        }
      }
      ({Entrant e, int table, int no, bool drawing})? due;
      for (final (n, tt) in t.tables.indexed) {
        final seat = tt.turn, h = tt.hand;
        final e = seat == null || h == null ? null : t.at(n, seat);
        if (e != null && e.person && !e.away && !e.left) {
          due = (e: e, table: n, no: h!.no, drawing: false);
        }
      }
      if (due != null) {
        final p = people[due.e.id]!;
        Future<Map<String, Object?>> act(String kind, [int amount = 0]) => ref.move(p, mid, 0, {
          'k': 'act',
          'table': due!.table,
          'no': due.no,
          'kind': kind,
          'amount': amount,
        });
        try {
          m = await act('swap', rng.nextInt(32));
          swaps++;
        } on RefereeError {
          m = await act('call');
        }
        continue;
      }
      final d = m['deadline'] as int?;
      if (d != null) now = DateTime.fromMillisecondsSinceEpoch(max(now.millisecondsSinceEpoch, d));
      m = await ref.claimTimeout(luca, mid);
    }
    expect(m['status'], 'over');
    expect(swaps, greaterThan(0));
  });

  test('an older app is told to update for five-card draw, and still plays Hold\'em', () async {
    const old = Player(uid: 'sam', name: 'Sam', version: '1.15.1');
    final ref = Referee(MemoryStore(), rng: Random(1), clock: () => now);
    const host = Player(uid: 'luca', name: 'Luca', version: '1.15.1');
    final p = await ref.createParty(host);
    await ref.joinParty(old, p['code']! as String);
    final id = p['id']! as String;
    for (final game in ['holdem', 'tourney']) {
      await expectLater(
        ref.startMatch(host, id, game, options: const {'game': 'draw'}),
        throwsA(isA<RefereeError>().having((e) => e.message, 'message', contains('need the latest Duel'))),
      );
    }
    expect((await ref.startMatch(host, id, 'holdem'))['status'], 'live');
  });
}
