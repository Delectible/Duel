// ignore_for_file: avoid_print
// Hearts bot balance: dart run tool/balance/hearts.dart [games per row] [target]
// One seat of a level against a table of another (a fair share is one in
// the number of players), seats and the deal turning round by game.
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/hearts/hearts.dart';
import 'package:duel_engine/hearts/hearts_bot.dart';

import 'stats.dart';

const e = Difficulty.easy, m = Difficulty.normal, h = Difficulty.hard;
var target = 50;
var hands = 0, games = 0, moons = 0;

/// Seat [me]'s share of the win.
double game(List<Difficulty> levels, int me, int seed, int dealer) {
  final rng = Random(seed);
  final g = Hearts(players: levels.length, target: target, rng: rng, dealer: dealer);
  final bots = [for (final d in levels) HeartsBot(difficulty: d, rng: rng)];
  while (!g.isOver) {
    switch (g.phase) {
      case HeartsPhase.pass:
        g.swap([
          if (g.passBy != 0)
            for (final (p, b) in bots.indexed) b.pass(g, p),
        ]);
      case HeartsPhase.play:
        g.play(g.turn, bots[g.turn].play(g, g.turn));
      case HeartsPhase.handOver:
        g.nextHand();
      case HeartsPhase.gameOver:
        break;
    }
  }
  games++;
  hands += g.handNumber;
  moons += g.events.whereType<HandScored>().where((s) => s.moon != null).length;
  return g.winners!.contains(me) ? 1 / g.winners!.length : 0;
}

void main(List<String> args) {
  final n = argInt(args, 2000);
  if (args.length > 1) target = int.parse(args[1]);
  var seed = 1;
  for (final players in [4, 3]) {
    print('$players players to $target, $n games a row (fair: ${(100 / players).toStringAsFixed(1)}%)');
    for (final (me, them) in [(h, e), (h, m), (m, e), (e, m), (e, h), (m, h)]) {
      final t = Tally();
      for (var i = 0; i < n; i++) {
        final seat = i % players;
        final levels = [for (var p = 0; p < players; p++) p == seat ? me : them];
        t.add(game(levels, seat, seed++, i ~/ players % players));
      }
      print('  ${me.label.padRight(6)} at a table of ${them.label.padRight(6)}: ${t.show(1 / players)}');
    }
    print(
      '  ${(hands / games).toStringAsFixed(1)} hands a game, a moon every ${(hands / max(1, moons)).toStringAsFixed(1)} hands',
    );
    hands = games = moons = 0;
  }
}
