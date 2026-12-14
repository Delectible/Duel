// ignore_for_file: avoid_print
// Bot difficulty balance for Farkle: seat 0 is a stand-in for a person.
//
//   dart run tool/balance/farkle.dart [games per cell] [target]
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/farkle/farkle.dart';
import 'package:duel_engine/farkle/farkle_bot.dart';

late Random rng;
int target = 10000;
var turnsTotal = 0, gamesTotal = 0;

/// Plays one game; returns each seat's share of the win (ties split).
List<double> play(List<Difficulty> levels, {required int first}) {
  final n = levels.length;
  final g = FarkleGame(players: n, target: target, first: first);
  final bots = [
    for (var p = 0; p < n; p++)
      FarkleBot(me: p, difficulty: levels[p], style: FarkleStyle.values[rng.nextInt(3)], rng: rng),
  ];
  while (!g.isOver) {
    g.roll(g.rollFor(rng));
    if (g.farkled) {
      g.pass();
      continue;
    }
    // Like the app: keep, then roll on unless the bot banks (and may).
    final c = bots[g.turn].decide(g);
    g.keep(c.keep);
    if (!c.rollOn && g.canBank) g.bank();
  }
  turnsTotal += g.history.length;
  gamesTotal++;
  final w = g.winners;
  return [for (var p = 0; p < n; p++) w.contains(p) ? 1 / w.length : 0];
}

double cell(Difficulty me, Difficulty them, int n, int games) {
  var won = 0.0;
  for (var i = 0; i < games; i++) {
    won += play([me, for (var p = 1; p < n; p++) them], first: rng.nextInt(n))[0];
  }
  return won / games;
}

String pc(double x) => '${(100 * x).toStringAsFixed(1)}%'.padLeft(6);

void main(List<String> args) {
  final games = args.isNotEmpty ? int.parse(args[0]) : 8000;
  if (args.length > 1) target = int.parse(args[1]);
  rng = Random(12);
  const e = Difficulty.easy, nm = Difficulty.normal, h = Difficulty.hard;
  print('Farkle (to $target, $games games per cell, ties split)');
  for (final n in [2, 6]) {
    print('$n players (fair ${pc(1 / n)}):');
    for (final me in [nm, e]) {
      final row = [
        for (final them in me == nm ? [e, nm, h] : [e, nm]) '${them.label} ${pc(cell(me, them, n, games))}',
      ];
      print('  seat0 ${me.label.padRight(6)} vs ${row.join('  ')}');
    }
  }
  print('Head to head (alternating first):');
  for (final (a, b) in [(e, nm), (nm, h), (e, h)]) {
    var won = 0.0;
    for (var i = 0; i < games; i++) {
      won += play([a, b], first: i % 2)[0];
    }
    print('  ${a.label} vs ${b.label}: ${a.label} ${pc(won / games)}');
  }
  print('Seat / first move (all Normal, seat 0 starts):');
  for (final n in [2, 6]) {
    final share = List.filled(n, 0.0);
    turnsTotal = gamesTotal = 0;
    for (var i = 0; i < games; i++) {
      final s = play(List.filled(n, nm), first: 0);
      for (var p = 0; p < n; p++) {
        share[p] += s[p];
      }
    }
    print('  $n players: ${[for (final s in share) pc(s / games)].join(' ')}'
        '  | ${(turnsTotal / gamesTotal).toStringAsFixed(1)} turns a game '
        '(${(turnsTotal / gamesTotal / n).toStringAsFixed(1)} each)');
  }
}
