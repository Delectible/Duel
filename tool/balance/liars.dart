// ignore_for_file: avoid_print
// Bot difficulty balance for Liar's Dice: seat 0 is a stand-in for a person.
//
//   dart run tool/balance/liars.dart [games per cell] [dice each] [quick]
//
// `quick` prints only the stand-in rows and the call accuracy.
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/liars/liars.dart';
import 'package:duel_engine/liars/liars_bot.dart';

late Random rng;
var rules = const LiarsRules();
var roundsTotal = 0, bidsTotal = 0, gamesTotal = 0;
final calls = <Difficulty, List<int>>{}; // [liar calls, right, spot on, right]

/// Plays one game; returns each seat's share of the win.
List<double> play(List<Difficulty> levels, {required int first}) {
  final n = levels.length;
  final g = LiarsGame(players: n, rules: rules, first: first);
  // Like the app: one shared memory of who bluffs, a random style each.
  final reads = LiarsReads(n);
  final bots = [
    for (var p = 0; p < n; p++)
      LiarsBot(
        me: p,
        difficulty: levels[p],
        style: LiarsStyle.values[rng.nextInt(3)],
        rng: rng,
        reads: reads,
      ),
  ];
  while (!g.isOver) {
    if (g.needsRoll) {
      g.roll(g.rollFor(rng));
      roundsTotal++;
    }
    final p = g.turn;
    final m = bots[p].decide(g);
    if (m.bid != null) {
      g.raise(p, m.bid!);
      bidsTotal++;
    } else {
      final r = g.challenge(p, m.call!);
      reads.saw(r);
      final c = calls.putIfAbsent(levels[p], () => [0, 0, 0, 0]);
      final spot = r.call == LiarsCall.spotOn;
      c[spot ? 2 : 0]++;
      if (spot ? r.found == r.bid.count : !r.bidStood) c[spot ? 3 : 1]++;
    }
  }
  gamesTotal++;
  return [for (var p = 0; p < n; p++) g.winner == p ? 1.0 : 0.0];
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
  if (args.length > 1) rules = LiarsRules(dice: int.parse(args[1]));
  final quick = args.contains('quick');
  rng = Random(13);
  const e = Difficulty.easy, nm = Difficulty.normal, h = Difficulty.hard;
  print("Liar's Dice (${rules.dice} dice each, ones wild, spot on; $games games per cell)");
  for (final n in [2, 6]) {
    print('$n players (fair ${pc(1 / n)}):');
    for (final me in [nm, e]) {
      final row = [
        for (final them in me == nm ? [e, nm, h] : [e, nm]) '${them.label} ${pc(cell(me, them, n, games))}',
      ];
      print('  seat0 ${me.label.padRight(6)} vs ${row.join('  ')}');
    }
  }
  if (quick) return printCalls();
  print('Head to head (alternating first):');
  for (final (a, b) in [(e, nm), (nm, h), (e, h)]) {
    var won = 0.0;
    for (var i = 0; i < games; i++) {
      won += play([a, b], first: i % 2)[0];
    }
    print('  ${a.label} vs ${b.label}: ${a.label} ${pc(won / games)}');
  }
  print('Seat / first bid (all Normal, seat 0 bids first):');
  for (final n in [2, 6]) {
    final share = List.filled(n, 0.0);
    roundsTotal = bidsTotal = gamesTotal = 0;
    for (var i = 0; i < games; i++) {
      final s = play(List.filled(n, nm), first: 0);
      for (var p = 0; p < n; p++) {
        share[p] += s[p];
      }
    }
    print(
      '  $n players: ${[for (final s in share) pc(s / games)].join(' ')}'
      '  | ${(roundsTotal / gamesTotal).toStringAsFixed(1)} rounds, '
      '${(bidsTotal / gamesTotal).toStringAsFixed(0)} bids a game',
    );
  }
  printCalls();
}

void printCalls() {
  print('Calls (all games): Liar! right / Spot on right, by caller level');
  for (final d in Difficulty.values) {
    final c = calls[d] ?? [0, 0, 0, 0];
    print(
      '  ${d.label.padRight(6)} liar ${pc(c[1] / max(1, c[0]))} of ${c[0]}, '
      'spot on ${pc(c[3] / max(1, c[2]))} of ${c[2]}',
    );
  }
}
