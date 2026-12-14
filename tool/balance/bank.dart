// ignore_for_file: avoid_print
// Bot difficulty balance for Bank!: seat 0 is a stand-in for a person.
//
//   dart run tool/balance/bank.dart [games per cell] [rounds]
import 'dart:math';

import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/bank/bank_bot.dart';
import 'package:duel_engine/difficulty.dart';

late Random rng;
int rounds = 15;
var rollsTotal = 0, gamesTotal = 0;

/// Plays one game; returns each seat's share of the win (ties split).
List<double> play(List<Difficulty> levels, {required int first}) {
  final n = levels.length;
  final g = BankGame(players: n, rounds: rounds, firstRoller: first);
  // Like the app: a random style per bot.
  final bots = [
    for (var p = 0; p < n; p++)
      BankBot(me: p, style: BankStyle.values[rng.nextInt(3)], difficulty: levels[p], rng: rng),
  ];
  while (true) {
    g.roll(1 + rng.nextInt(6), 1 + rng.nextInt(6));
    rollsTotal++;
    if (!g.roundOver) {
      // Like the app: everyone still in gets their moment, in random order.
      for (final p in [...g.stillIn]..shuffle(rng)) {
        if (g.roundOver) break;
        if (g.canBank(p) && bots[p].wantsToBank(g)) g.bankFor(p);
      }
    }
    if (g.roundOver) {
      if (g.isOver) break;
      g.nextRound();
    }
  }
  gamesTotal++;
  final w = g.winners;
  return [for (var p = 0; p < n; p++) w.contains(p) ? 1 / w.length : 0];
}

/// Seat 0's win rate with [me] against [them] at [n] players, random first.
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
  if (args.length > 1) rounds = int.parse(args[1]);
  rng = Random(11);
  const e = Difficulty.easy, nm = Difficulty.normal, h = Difficulty.hard;
  print('Bank! ($rounds rounds, $games games per cell, ties split)');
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
  print('Seat / first roller (all Normal, seat 0 rolls first):');
  for (final n in [2, 6]) {
    final share = List.filled(n, 0.0);
    rollsTotal = gamesTotal = 0;
    for (var i = 0; i < games; i++) {
      final s = play(List.filled(n, nm), first: 0);
      for (var p = 0; p < n; p++) {
        share[p] += s[p];
      }
    }
    print('  $n players: ${[for (final s in share) pc(s / games)].join(' ')}'
        '  | ${(rollsTotal / gamesTotal).toStringAsFixed(1)} rolls a game');
  }
}
