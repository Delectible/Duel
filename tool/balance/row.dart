// ignore_for_file: avoid_print
// Four in a Row bot balance: dart run tool/balance/row.dart [games] [hard games]
// Hard searches 7 deep, so rows with a Hard bot play fewer games.
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';

import 'stats.dart';

const e = Difficulty.easy, m = Difficulty.normal, h = Difficulty.hard;

/// Per level: [wins there to take, taken, threats to block, blocked].
final spotted = {
  for (final d in Difficulty.values) d: [0, 0, 0, 0],
};

/// Plays one game; returns (winner or -1 for a draw, moves).
(int, int, String) game(Difficulty a, Difficulty b, int first, int seed) {
  final rng = Random(seed);
  final g = FourInARow(first: first);
  final bots = [RowBot(difficulty: a, rng: rng, me: 0), RowBot(difficulty: b, rng: rng, me: 1)];
  while (!g.isOver) {
    final bot = bots[g.turn];
    final wins = g.winningMoves(g.turn), threats = g.winningMoves(1 - g.turn);
    final col = bot.decide(g);
    final s = spotted[bot.difficulty]!;
    if (wins.isNotEmpty) {
      s[0]++;
      if (wins.contains(col)) s[1]++;
    } else if (threats.length == 1) {
      s[2]++;
      if (threats.contains(col)) s[3]++;
    }
    g.drop(col);
  }
  return (g.winner ?? -1, g.moves.length, '$first${g.moves.join()}');
}

void main(List<String> args) {
  final n = argInt(args, 2000);
  final nh = args.length > 1 ? int.parse(args[1]) : 400;
  var seed = 1;
  print('Four in a Row: $n games per row, $nh with a Hard bot; first move alternates.');
  print('Win = 1, draw = 1/2. W/D/L for the first named; avg moves; distinct games.\n');
  void row(Difficulty a, Difficulty b, {int? firstOnly}) {
    final games = a == h || b == h ? nh : n;
    final t = Tally();
    var w = 0, d = 0, moves = 0;
    final seen = <String>{};
    final sw = Stopwatch()..start();
    for (var i = 0; i < games; i++) {
      final first = firstOnly ?? i % 2;
      final (win, len, key) = game(a, b, first, seed++);
      if (win == 0) w++;
      if (win == -1) d++;
      t.add(win == 0 ? 1 : (win == -1 ? 0.5 : 0));
      moves += len;
      seen.add(key);
    }
    final who = firstOnly == null ? '' : (firstOnly == 0 ? ' (A first)' : ' (B first)');
    print(
      '  ${a.label.padRight(6)} vs ${b.label.padRight(6)}$who: ${t.show(0.5)} x${(t.rate * 2).toStringAsFixed(2)}  '
      'W/D/L ${(100 * w / games).round()}/${(100 * d / games).round()}/${(100 * (games - w - d) / games).round()}%, '
      '${(moves / games).toStringAsFixed(1)} moves, ${seen.length} distinct, '
      '${(sw.elapsedMilliseconds / games).toStringAsFixed(0)} ms/game',
    );
  }

  print('Seat 0 (A) vs bot (B):');
  for (final (a, b) in [(m, e), (m, m), (m, h), (e, e), (e, m), (e, h)]) {
    row(a, b);
  }
  print('\nFirst-move advantage, equal bots:');
  for (final d in [e, m, h]) {
    row(d, d, firstOnly: 0);
  }
  print('\nSpotting (all games above): wins taken, single threats blocked:');
  for (final d in Difficulty.values) {
    final [w, took, t, blocked] = spotted[d]!;
    print(
      '  ${d.label.padRight(6)}: wins ${(100 * took / max(1, w)).round()}% of $w, '
      'blocks ${(100 * blocked / max(1, t)).round()}% of $t',
    );
  }
}
