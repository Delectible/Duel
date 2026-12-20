// ignore_for_file: avoid_print
// Plays bot-only hands of Mahjong and prints how they went, for tuning.
// dart run tool/mahjong/simulate.dart [hands] [easy|normal|hard]
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';

/// Plays bot-only Mahjong hands for tuning:
/// `dart run tool/mahjong/simulate.dart [hands] [easy|normal|hard]`
/// (seat 0 plays at the level given, the others at Normal).
void main(List<String> args) {
  final n = args.isNotEmpty ? int.parse(args[0]) : 200;
  final level = Difficulty.values.byName(args.length > 1 ? args[1] : 'normal');
  final rng = Random(1);
  final bots = [
    MahjongBot(difficulty: level, rng: rng),
    for (var i = 0; i < 3; i++) MahjongBot(difficulty: Difficulty.normal, rng: rng),
  ];
  var draws = 0, self = 0, turns = 0;
  final wins = [0, 0, 0, 0], points = [0, 0, 0, 0];
  final fans = <String, int>{};
  final watch = Stopwatch()..start();
  for (var h = 0; h < n; h++) {
    final g = Mahjong(seed: h, rules: const MahjongRules(hands: 1));
    while (!g.isOver) {
      if (g.phase == MjPhase.turn) {
        turns++;
        g.apply(bots[g.turn].turn(g, g.turn));
      } else if (g.phase == MjPhase.claims) {
        g.resolve({
          for (var p = 0; p < 4; p++)
            if (p != g.discarder) p: ?bots[p].claim(g, p),
        });
      }
    }
    final r = g.lastResult!;
    if (r.drawn) {
      draws++;
      continue;
    }
    wins[r.winner!]++;
    if (r.selfDrawn) self++;
    for (var p = 0; p < 4; p++) {
      points[p] += r.payments[p];
    }
    for (final f in r.fans) {
      fans[f.name] = (fans[f.name] ?? 0) + 1;
    }
  }
  print('$n hands in ${watch.elapsedMilliseconds} ms; ${(turns / n).toStringAsFixed(1)} turns a hand');
  print('draws $draws, self-drawn $self, wins by seat $wins, points $points');
  print(
    (fans.entries.toList()..sort((a, b) => b.value - a.value)).map((e) => '${e.key} ${e.value}').join(', '),
  );
}
