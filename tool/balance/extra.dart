// ignore_for_file: avoid_print
// Extra Hard against Hard, game by game: seat 0's win rate at a table of
// the other level, and how long its decisions take.
//
//   dart run tool/balance/extra.dart [game,game|all] [games] [me:them] [players]
import 'dart:isolate';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';

import 'duels.dart';

(double, double, int, int, int) run(String name, int n, int from, int to, Difficulty me, Difficulty them) {
  final play = duels[name]!.$1;
  Clock.reset();
  var sum = 0.0, sq = 0.0;
  for (var i = from; i < to; i++) {
    final s = play([me, for (var p = 1; p < n; p++) them], i % n, Random(7000 + i));
    sum += s;
    sq += s * s;
  }
  return (sum, sq, Clock.n, Clock.total, Clock.worst);
}

Future<void> main(List<String> args) async {
  final names = args.isEmpty || args[0] == 'all' ? duels.keys.toList() : args[0].split(',');
  final games = args.length > 1 ? int.parse(args[1]) : 400;
  final pair = (args.length > 2 ? args[2] : 'extraHard:hard')
      .split(':')
      .map(Difficulty.values.byName)
      .toList();
  final only = args.length > 3 ? int.parse(args[3]) : null;
  const cores = 3;
  for (final name in names) {
    for (final n in duels[name]!.$2) {
      if (only != null && n != only) continue;
      final watch = Stopwatch()..start();
      final me = pair[0], them = pair[1];
      final parts = await Future.wait([
        for (var c = 0; c < cores; c++)
          () {
            final a = games * c ~/ cores, b = games * (c + 1) ~/ cores;
            return Isolate.run(() => run(name, n, a, b, me, them));
          }(),
      ]);
      var sum = 0.0, sq = 0.0, k = 0, total = 0, worst = 0;
      for (final p in parts) {
        sum += p.$1;
        sq += p.$2;
        k += p.$3;
        total += p.$4;
        worst = max(worst, p.$5);
      }
      final rate = sum / games;
      final ci = 1.96 * sqrt(max(0, sq / games - rate * rate) / games);
      final fair = name == 'spades' ? 0.5 : 1 / n;
      print(
        '${name.padRight(10)} n=$n  ${(100 * rate).toStringAsFixed(1).padLeft(5)}% ±${(100 * ci).toStringAsFixed(1)}'
        '  fair ${(100 * fair).toStringAsFixed(0)}%  x${(rate / fair).toStringAsFixed(2)}'
        '  avg ${(total / max(1, k) / 1000).toStringAsFixed(2)} ms  worst ${(worst / 1000).toStringAsFixed(1)} ms'
        '  (${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} s)',
      );
    }
  }
}
