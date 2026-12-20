// ignore_for_file: avoid_print
// Plays bot-only games of Sunk and prints how they went, for tuning.
// dart run tool/sunk/simulate.dart [games]
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:duel_engine/sunk/sunk_bot.dart';

/// One game: [levels] per seat; returns the game.
SunkGame play(List<Difficulty> levels, Random rng, {int first = 0, int rounds = sunkRounds}) {
  final n = levels.length;
  final g = SunkGame(players: n, sea: sunkDeck()..shuffle(rng), first: first, rounds: rounds)
    ..reshuffle = (c) => c.shuffle(rng);
  final bots = [
    for (var p = 0; p < n; p++)
      SunkBot(me: p, difficulty: levels[p], style: SunkStyle.values[rng.nextInt(3)], rng: rng),
  ];
  for (var guard = 0; guard < 5000 && !g.isOver; guard++) {
    sunkPlay(g, bots[g.turn].decide(g));
  }
  if (!g.isOver) throw StateError('stuck');
  return g;
}

/// Seat 0 at [strong] against [weak] bots: seat 0's share of wins (ties split).
double share(Difficulty strong, Difficulty weak, int players, int games, Random rng) {
  var w = 0.0;
  for (var i = 0; i < games; i++) {
    final g = play([strong, for (var p = 1; p < players; p++) weak], rng, first: i % players);
    if (g.winners.contains(0)) w += 1 / g.winners.length;
  }
  return w / games;
}

void main(List<String> args) {
  final games = args.isEmpty ? 2000 : int.parse(args.first);
  final rng = Random(1);
  print('Sunk: $games games per line, $sunkRounds rounds');
  for (var n = 2; n <= 6; n++) {
    var flips = 0, busts = 0, surfaces = 0, banked = 0, hauls = 0, boos = 0, picks = 0;
    var firstWins = 0.0, margin = 0;
    for (var i = 0; i < games; i++) {
      final g = play(List.filled(n, Difficulty.normal), rng, first: i % n);
      for (final e in g.events) {
        switch (e) {
          case SunkFlipped(:final player, :final scared) when player >= 0 && !scared:
            flips++;
          case SunkBusted():
            busts++;
          case SunkSurfaced(:final points, :final haul):
            surfaces++;
            banked += points;
            if (haul) hauls++;
          case SunkBoo():
            boos++;
          case SunkChoosing():
            picks++;
          default:
        }
      }
      if (g.winners.contains(i % n)) firstWins += 1 / g.winners.length;
      final s = [...g.scores]..sort();
      margin += s.last - s[s.length - 2];
    }
    // A move on the table: ~2.2 s (a bot thinks 0.6-2.2 s, the card shows 0.9 s).
    final turns = (flips + surfaces) / games;
    print(
      '$n players: ${turns.toStringAsFixed(0)} turns (~${(turns * 2.2 / 60).toStringAsFixed(1)} min), '
      'sunk ${(100 * busts / (busts + surfaces)).toStringAsFixed(0)}%, '
      'banked ${(banked / surfaces).toStringAsFixed(1)}, hauls ${(100 * hauls / surfaces).toStringAsFixed(0)}%, '
      'choices ${(100 * picks / flips).toStringAsFixed(0)}% of dives, boo ${(boos / games).toStringAsFixed(1)}/game, '
      'first player ${(100 * firstWins / games).toStringAsFixed(0)}% (fair ${(100 / n).toStringAsFixed(0)}%), '
      'margin ${(margin / games).toStringAsFixed(1)}',
    );
  }
  for (final n in [2, 4]) {
    final fair = 100 / n;
    String pct(double x) => '${(100 * x).toStringAsFixed(0)}%';
    print(
      '$n players (fair ${fair.toStringAsFixed(0)}%): '
      'hard vs easy ${pct(share(Difficulty.hard, Difficulty.easy, n, games, rng))}, '
      'hard vs normal ${pct(share(Difficulty.hard, Difficulty.normal, n, games, rng))}, '
      'normal vs easy ${pct(share(Difficulty.normal, Difficulty.easy, n, games, rng))}, '
      'easy vs hard ${pct(share(Difficulty.easy, Difficulty.hard, n, games, rng))}',
    );
  }
}
