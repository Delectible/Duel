// ignore_for_file: avoid_print
// Plays bot-only hands of American Mahjong and prints how they went, for
// tuning the card and the bots.
// dart run tool/mahjong/simulate.dart [hands] [easy|normal|hard|mix] [full|quick|none]
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';

void main(List<String> args) {
  final n = args.isNotEmpty ? int.parse(args[0]) : 500;
  final level = args.length > 1 ? args[1] : 'mix';
  final charleston = Charleston.values.byName(args.length > 2 ? args[2] : 'full');
  var walls = 0, self = 0, turns = 0, calls = 0, swaps = 0, jokerless = 0, second = 0, discardsAtWin = 0;
  final wins = <Difficulty, int>{}, seats = <Difficulty, int>{};
  final lines = <String, int>{};
  final watch = Stopwatch()..start();
  for (var h = 0; h < n; h++) {
    final rng = Random(h);
    final levels = [
      for (var p = 0; p < 4; p++)
        level == 'mix' ? Difficulty.values[(h + p) % 3] : Difficulty.values.byName(level),
    ];
    final bots = [for (final l in levels) MahjongBot(difficulty: l, rng: rng)];
    final g = Mahjong(
      seed: h,
      rules: MahjongRules(hands: 1, charleston: charleston),
    );
    var steps = 0;
    while (!g.isOver) {
      if (g.phase == MjPhase.turn) turns++;
      if (!botStep(g, bots) || steps++ > 2000) throw StateError('stuck in game $h at ${g.phase}');
      if (g.tilesInPlay != mjSetSize) throw StateError('${g.tilesInPlay} tiles in game $h');
    }
    for (final e in g.events) {
      if (e is Called) calls++;
      if (e is Exchanged) swaps++;
      if (e is Voted && e.stoppedBy.isEmpty) second++;
    }
    for (final l in levels) {
      seats[l] = (seats[l] ?? 0) + 1;
    }
    final r = g.lastResult!;
    if (r.wallGame) {
      walls++;
      continue;
    }
    wins[levels[r.winner!]] = (wins[levels[r.winner!]] ?? 0) + 1;
    if (r.selfDrawn) self++;
    if (r.jokerless) jokerless++;
    discardsAtWin += g.discards.length;
    lines[r.made!.line.id] = (lines[r.made!.line.id] ?? 0) + 1;
  }
  final won = n - walls;
  print('$n hands ($level, ${charleston.name}) in ${watch.elapsedMilliseconds} ms');
  print(
    'wins ${(100 * won / n).toStringAsFixed(1)}%, wall games ${(100 * walls / n).toStringAsFixed(1)}%, '
    '${(turns / n).toStringAsFixed(1)} turns a hand, ${(discardsAtWin / max(1, won)).toStringAsFixed(1)} discards '
    'out at a win',
  );
  print(
    'self-drawn ${(100 * self / max(1, won)).toStringAsFixed(0)}% of wins, jokerless $jokerless, '
    '${(calls / n).toStringAsFixed(2)} calls and ${(swaps / n).toStringAsFixed(2)} joker swaps a hand, '
    'second Charleston in ${(100 * second / n).toStringAsFixed(0)}%',
  );
  print(
    'wins per seat by level: ${[for (final l in Difficulty.values) if (seats[l] != null) '${l.name} ${(100 * (wins[l] ?? 0) / seats[l]!).toStringAsFixed(1)}%'].join(', ')}',
  );
  for (final s in CardSection.values) {
    print(
      '${s.title.padRight(18)} ${[for (final l in duelCard.section(s)) '${l.id.split('.').last}:${lines[l.id] ?? 0}'].join('  ')}',
    );
  }
  final never = [
    for (final l in duelCard.lines)
      if (!lines.containsKey(l.id)) l.id,
  ];
  print('never won: ${never.isEmpty ? 'none' : never.join(', ')}');
  print('${duelCard.lines.length} lines, ${duelCard.instances.length} ways to fill them in');
  final wrong = duelCard.problems();
  if (wrong.isNotEmpty) print('CARD PROBLEMS:\n${wrong.join('\n')}');
}
