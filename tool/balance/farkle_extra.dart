// ignore_for_file: avoid_print
// Farkle's Extra Hard against Hard: one of it among Hard bots, and one Hard
// among it, by how many play.
//
//   dart run tool/balance/farkle_extra.dart [games] [target] [seed] [players]
import 'dart:math';

import 'package:duel_engine/difficulty.dart';

import 'farkle.dart' as farkle;

void main(List<String> args) {
  final games = args.isNotEmpty ? int.parse(args[0]) : 4000;
  if (args.length > 1) farkle.target = int.parse(args[1]);
  farkle.rng = Random(args.length > 2 ? int.parse(args[2]) : 1);
  const h = Difficulty.hard, x = Difficulty.extraHard;
  for (final n in args.length > 3 ? [int.parse(args[3])] : [2, 3, 4, 6]) {
    final a = farkle.cell(x, h, n, games), b = farkle.cell(h, x, n, games ~/ 4);
    print(
      '$n players (fair ${farkle.pc(1 / n)}, give or take ${farkle.pc(2 * sqrt((1 / n) * (1 - 1 / n) / games))}): '
      'one Extra Hard ${farkle.pc(a)}   one Hard ${farkle.pc(b)}',
    );
  }
}
