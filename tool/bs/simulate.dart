// ignore_for_file: avoid_print
// Plays bot-only games of BS and prints how they went, for tuning.
// dart run tool/bs/simulate.dart [games]
import 'dart:math';

import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/difficulty.dart';

void main(List<String> args) {
  final games = args.isEmpty ? 1200 : int.parse(args.first);
  for (final n in [2, 3, 4, 6]) {
    _table(n, games ~/ 4, mixed: false);
  }
  print('--- Hard vs Easy seats');
  for (final n in [2, 3, 4]) {
    _table(n, games ~/ 3, mixed: true);
  }
}

void _table(int n, int games, {required bool mixed}) {
  final rng = Random(7 + n);
  var plays = 0, lies = 0, calls = 0, good = 0, pickups = 0, pickupCards = 0, stuck = 0;
  var lieCalls = 0, fed = 0, books = 0;
  final wins = <Difficulty, int>{}, seats = <Difficulty, int>{};
  final lengths = <int>[];
  final callsBy = <Difficulty, int>{}, goodBy = <Difficulty, int>{}, answersBy = <Difficulty, int>{};
  for (var i = 0; i < games; i++) {
    final g = BsGame.deal(n, BsGame.shuffled(rng), first: rng.nextInt(n));
    final levels = [
      for (var p = 0; p < n; p++)
        mixed ? (p.isEven ? Difficulty.hard : Difficulty.easy) : Difficulty.values[rng.nextInt(3)],
    ];
    if (!mixed) levels.fillRange(0, n, Difficulty.normal);
    final bots = [
      for (var p = 0; p < n; p++)
        BsBot(me: p, difficulty: levels[p], style: BsStyle.values[rng.nextInt(3)], rng: rng),
    ];
    var guard = 0;
    while (!g.isOver && guard++ < 3000) {
      if (g.phase == BsPhase.play) {
        final ghost = g.ghostTurn;
        g.play(g.turn, bots[g.turn].play(g));
        if (ghost) {
          fed++;
          continue;
        }
        if (!g.last!.honest) lies++;
        plays++;
      } else {
        final wasLie = !g.last!.honest;
        for (final p in g.waitingOn) {
          final yes = bots[p].call(g);
          answersBy[levels[p]] = (answersBy[levels[p]] ?? 0) + 1;
          if (yes) {
            callsBy[levels[p]] = (callsBy[levels[p]] ?? 0) + 1;
            if (wasLie) goodBy[levels[p]] = (goodBy[levels[p]] ?? 0) + 1;
          }
          if (g.phase != BsPhase.answer) break;
          g.answer(p, call: yes);
          if (g.phase != BsPhase.answer) break;
        }
        final e = g.events.lastWhere((e) => e is BsResolved) as BsResolved;
        if (e.called) {
          calls++;
          if (e.lied!) good++;
          pickups++;
          pickupCards += e.pile;
        }
        if (wasLie && e.called) lieCalls++;
      }
    }
    lengths.add(g.plays);
    books += g.booked.length;
    if (!g.isOver) {
      stuck++;
      continue;
    }
    for (var p = 0; p < n; p++) {
      seats[levels[p]] = (seats[levels[p]] ?? 0) + 1;
    }
    wins[levels[g.winner!]] = (wins[levels[g.winner!]] ?? 0) + 1;
  }
  String pct(num a, num b) => b == 0 ? '-' : '${(100 * a / b).round()}%';
  print(
    '$n players${mixed ? ' (hard/easy)' : ''}: ${(plays / games).toStringAsFixed(1)} plays/game, '
    'lies ${pct(lies, plays)}, called ${pct(calls, plays)} (right ${pct(good, calls)}), '
    'lies caught ${pct(lieCalls, lies)}, avg pickup ${(pickupCards / max(1, pickups)).toStringAsFixed(1)}, '
    'stuck $stuck, median ${(lengths..sort())[lengths.length ~/ 2]}, p90 ${lengths[lengths.length * 9 ~/ 10]}, '
    'fours ${(books / games).toStringAsFixed(1)}, fed ${(fed / games).toStringAsFixed(1)}',
  );
  for (final d in Difficulty.values) {
    if ((seats[d] ?? 0) == 0) continue;
    print(
      '   ${d.name}: wins ${pct(wins[d] ?? 0, games * (seats[d]! / (games * n)))} of fair-share '
      '${pct(1, n)} → ${pct(wins[d] ?? 0, games)}; calls ${pct(callsBy[d] ?? 0, answersBy[d] ?? 0)} of answers, '
      'right ${pct(goodBy[d] ?? 0, callsBy[d] ?? 0)}',
    );
  }
}
