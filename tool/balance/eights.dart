// ignore_for_file: avoid_print
// Crazy Eights bot balance: dart run tool/balance/eights.dart [games per row]
import 'dart:math';

import 'package:duel_engine/crazy_eights/crazy_eights.dart';
import 'package:duel_engine/crazy_eights/eights_bot.dart';
import 'package:duel_engine/difficulty.dart';

import 'stats.dart';

const e = Difficulty.easy, m = Difficulty.normal, h = Difficulty.hard;
var blocked = 0, turns = 0, played = 0;

/// Plays one game; returns the winner.
int game(List<Difficulty> levels, int seed, {int? dealer}) {
  final rng = Random(seed);
  final g = CrazyEights(players: levels.length, rng: rng, dealer: dealer);
  final bots = [for (final d in levels) EightsBot(difficulty: d, rng: rng)];
  var t = 0;
  while (!g.isOver) {
    final p = g.turn;
    switch (bots[p].decide(g, p)) {
      case PlayCard(:final card, :final suit):
        g.play(p, card, chose: suit);
      case DrawCard():
        g.draw(p);
      case PassTurn():
        g.pass(p);
    }
    if (++t > 100000) throw StateError('stalled');
  }
  played++;
  turns += t;
  if (g.events.last case Won(blocked: true)) blocked++;
  return g.winner!;
}

void main(List<String> args) {
  final n = argInt(args, 4000);
  var seed = 1;
  print('Crazy Eights, $n games per row (random dealer)\n');
  print('Seat 0 vs opponents (win rate of seat 0):');
  for (final players in [2, 3, 4]) {
    for (final me in [m, e]) {
      for (final opp in me == m ? [e, m, h] : [e, m]) {
        final t = Tally();
        for (var i = 0; i < n; i++) {
          t.add(game([me, for (var k = 1; k < players; k++) opp], seed++) == 0 ? 1 : 0);
        }
        print('  ${players}p  ${me.label.padRight(6)} vs ${opp.label.padRight(6)}: ${t.show(1 / players)}');
      }
    }
  }
  print('\nHead-to-head, 2 players (first named; start alternates):');
  for (final (a, b) in [(e, m), (m, h), (e, h)]) {
    final t = Tally();
    for (var i = 0; i < n; i++) {
      // dealer 1 -> seat 0 starts; dealer 0 -> seat 1 starts.
      t.add(game([a, b], seed++, dealer: i.isEven ? 1 : 0) == 0 ? 1 : 0);
    }
    print('  ${a.label} vs ${b.label}: ${t.show(0.5)}');
  }
  print('\nSeat advantage, equal Normal bots (win rate by turn order, 1st = plays first):');
  for (final players in [2, 3, 4]) {
    final wins = List.filled(players, 0);
    for (var i = 0; i < n; i++) {
      // dealer = last seat, so seat 0 plays first.
      wins[game([for (var k = 0; k < players; k++) m], seed++, dealer: players - 1)]++;
    }
    print(
      '  ${players}p: ${[for (final w in wins) '${(100 * w / n).toStringAsFixed(1)}%'].join(' / ')} (fair ${(100 / players).toStringAsFixed(1)}%)',
    );
  }
  print(
    '\nAll games: ${(turns / played).toStringAsFixed(1)} turns/game, blocked (fewest cards) ${(100 * blocked / played).toStringAsFixed(2)}%',
  );
}
