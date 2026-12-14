// ignore_for_file: avoid_print
// Go Fish bot balance: dart run tool/balance/fish.dart [games per row]
// A tied win counts as 1/k of a win, so fair share is exactly 1/n.
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/go_fish/fish_bot.dart';
import 'package:duel_engine/go_fish/go_fish.dart';

import 'stats.dart';

const e = Difficulty.easy, m = Difficulty.normal, h = Difficulty.hard;
var played = 0, asks = 0, ties = 0;

/// Plays one game; returns the winners.
List<int> game(List<Difficulty> levels, int seed, {int? dealer}) {
  final rng = Random(seed);
  final g = GoFish(players: levels.length, rng: rng, dealer: dealer);
  final bots = [for (var p = 0; p < levels.length; p++) FishBot(me: p, difficulty: levels[p], rng: rng)];
  var t = 0;
  while (!g.isOver) {
    final p = g.turn;
    if (g.mustFish) {
      g.fish(p);
    } else {
      final (target, rank) = bots[p].decide(g);
      g.ask(p, target, rank);
      t++;
    }
    if (t > 100000) throw StateError('stalled');
  }
  played++;
  asks += t;
  if (g.winners!.length > 1) ties++;
  return g.winners!;
}

double share(List<int> w, int p) => w.contains(p) ? 1 / w.length : 0;

void main(List<String> args) {
  final n = argInt(args, 4000);
  var seed = 1;
  print('Go Fish, $n games per row (random dealer)\n');
  print('Seat 0 vs opponents (win share of seat 0):');
  for (final players in [2, 4, 6]) {
    for (final me in [m, e]) {
      for (final opp in me == m ? [e, m, h] : [e, m]) {
        final t = Tally();
        for (var i = 0; i < n; i++) {
          t.add(share(game([me, for (var k = 1; k < players; k++) opp], seed++), 0));
        }
        print('  ${players}p  ${me.label.padRight(6)} vs ${opp.label.padRight(6)}: ${t.show(1 / players)}');
      }
    }
  }
  print('\nHead-to-head, 2 players (first named; start alternates):');
  for (final (a, b) in [(e, m), (m, h), (e, h)]) {
    final t = Tally();
    for (var i = 0; i < n; i++) {
      t.add(share(game([a, b], seed++, dealer: i.isEven ? 1 : 0), 0));
    }
    print('  ${a.label} vs ${b.label}: ${t.show(0.5)}');
  }
  print('\nSeat advantage, equal Normal bots (win share by turn order, 1st = asks first):');
  for (final players in [2, 4, 6]) {
    final wins = List.filled(players, 0.0);
    for (var i = 0; i < n; i++) {
      final w = game([for (var k = 0; k < players; k++) m], seed++, dealer: players - 1);
      for (final p in w) {
        wins[p] += 1 / w.length;
      }
    }
    print('  ${players}p: ${[for (final w in wins) '${(100 * w / n).toStringAsFixed(1)}%'].join(' / ')} (fair ${(100 / players).toStringAsFixed(1)}%)');
  }
  print('\nAll games: ${(asks / played).toStringAsFixed(1)} asks/game, ties ${(100 * ties / played).toStringAsFixed(1)}%');
}
