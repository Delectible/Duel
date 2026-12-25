import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:flutter_test/flutter_test.dart';

/// Four phones following a table by its log: each sees what it should, and
/// nothing else.
void main() {
  test('phones follow the referee, move for move', () {
    var calls = 0, wins = 0, walls = 0, swaps = 0, selfDrawn = 0;
    for (var seed = 0; seed < 40; seed++) {
      final rng = Random(seed);
      final charleston = Charleston.values[seed % 3];
      final rules = MahjongRules(hands: 2, charleston: charleston);
      final g = Mahjong(seed: seed, rules: rules);
      final bots = [
        for (var p = 0; p < 4; p++) MahjongBot(difficulty: Difficulty.values[(p + seed) % 3], rng: rng),
      ];
      final phones = [for (var p = 0; p < 4; p++) MjPhone(me: p, first: g.firstDealer, rules: rules)];
      final gets = [for (var p = 0; p < 4; p++) <List<int>>[]],
          gave = [for (var p = 0; p < 4; p++) <List<int>>[]];

      void tell(MjTold told) {
        for (final (p, phone) in phones.indexed) {
          phone
            ..gets = gets[p]
            ..gave = gave[p];
          if (told.gets.containsKey(p)) expect(phone.ready(told.entry), isFalse, reason: told.entry);
          if (told.gets[p] case final t?) gets[p].add(t);
          if (told.gave[p] case final t?) gave[p].add(t);
          expect(phone.ready(told.entry), isTrue, reason: told.entry);
          phone.hear(told.entry);
          final its = phone.game;
          int real(int local) => (local + p) % 4;
          expect(its.phase, g.phase, reason: '$seed ${told.entry}');
          expect(its.concealed[0]..sort(), [...g.concealed[p]]..sort(), reason: '$seed ${told.entry}');
          expect(its.wall.length, g.wall.length);
          expect(its.wall.every((t) => t == mjHidden), isTrue);
          expect(its.discards, g.discards);
          if (!g.isOver && g.phase != MjPhase.handOver) expect(real(its.turn), g.turn);
          expect(its.discard, g.discard);
          expect(real(its.dealer), g.dealer);
          expect(its.passNo, g.passNo);
          expect(its.tilesInPlay, g.tilesInPlay);
          for (var q = 0; q < 4; q++) {
            expect(its.scores[q], g.scores[real(q)]);
            expect(its.concealed[q].length, g.concealed[real(q)].length);
            expect(
              [for (final e in its.exposed[q]) e.tiles.join('.')],
              [for (final e in g.exposed[real(q)]) e.tiles.join('.')],
            );
            // Only a winner's rack is ever seen.
            if (q > 0 && g.lastResult?.winner != real(q)) {
              expect(its.concealed[q].every((t) => t == mjHidden), isTrue, reason: '$seed ${told.entry}');
            }
          }
          if (its.phase == MjPhase.turn && its.turn == 0) expect(its.canDeclare(0), g.canDeclare(p));
          if (its.phase == MjPhase.claims) expect(its.claimOptions(0), g.claimOptions(p));
        }
      }

      tell(mjDealt(g));
      while (!g.isOver) {
        // The same bots' choices, caught on the way in.
        final copy = _Next(g, bots);
        final m = copy.move();
        if (m['k'] == 'j') {
          m['r'] = phones[m['p']! as int].game.concealed[0].firstWhere(
            (t) => kindOf(t) == g.exposed[m['s']! as int][m['e']! as int].kind,
          );
        }
        final own = '${m['k']}' == 'd' || '${m['k']}' == 'j' || '${m['k']}' == 'w';
        final said = own ? phones[m['p']! as int].entryFor(_local(m, m['p']! as int)) : null;
        final told = mjTell(g, m);
        if (said != null) expect(_sorted(said), _sorted(told.entry), reason: 'as its own phone says it');
        tell(told);
      }
      for (final phone in phones) {
        expect(phone.game.events.length, g.events.length);
      }
      calls += g.events.whereType<Called>().length;
      swaps += g.events.whereType<Exchanged>().length;
      wins += g.results.where((r) => !r.wallGame).length;
      walls += g.results.where((r) => r.wallGame).length;
      selfDrawn += g.results.where((r) => r.selfDrawn).length;
    }
    expect(
      [calls, wins, walls, swaps, selfDrawn].every((n) => n > 0),
      isTrue,
      reason: '$calls $wins $walls $swaps $selfDrawn',
    );
  });
}

/// A winning rack in any order.
String _sorted(String e) {
  if (e[0] != 'w') return e;
  final parts = e.split('.');
  return [...parts.take(3), ...parts.skip(3).toList()..sort()].join('.');
}

/// A seat's own move as its phone knows it: seat 0, others counted from
/// there.
Map<String, Object?> _local(Map<String, Object?> m, int me) => {
  ...m,
  'p': 0,
  if (m['s'] case final int s) 's': (s - me) % 4,
};

class _Next {
  _Next(this.g, this.bots);
  final Mahjong g;
  final List<MahjongBot> bots;

  Map<String, Object?> move() {
    switch (g.phase) {
      case MjPhase.passing:
        return {
          'k': 'x',
          't': [for (var p = 0; p < 4; p++) bots[p].passTiles(g, p)],
        };
      case MjPhase.voting:
        return {
          'k': 'v',
          's': [for (var p = 0; p < 4; p++) bots[p].goOn(g, p) ? 1 : 0],
        };
      case MjPhase.courtesy:
        return {
          'k': 'q',
          'n': [for (var p = 0; p < 4; p++) bots[p].courtesyWant(g, p)],
        };
      case MjPhase.courtesyPass:
        return {
          'k': 'y',
          't': [for (var p = 0; p < 4; p++) bots[p].courtesyTiles(g, p)],
        };
      case MjPhase.turn:
        return bots[g.turn].turn(g, g.turn);
      case MjPhase.claims:
        final c = {
          for (var p = 0; p < 4; p++)
            if (p != g.discarder) p: ?bots[p].claim(g, p),
        };
        return {
          'k': 'c',
          'c': {for (final e in c.entries) '${e.key}': e.value.code},
        };
      default:
        return {'k': 'n'};
    }
  }
}
