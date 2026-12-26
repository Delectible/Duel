import 'dart:math';

import '../difficulty.dart';
import 'farkle.dart';
import 'farkle_think.dart';

/// How a bot pushes its luck.
enum FarkleStyle { careful, steady, reckless }

/// A bot's choice after a roll: which dice to keep, and whether to roll on.
class FarkleChoice {
  const FarkleChoice(this.keep, {required this.rollOn});
  final List<int> keep;
  final bool rollOn;
}

/// Picks dice and decides when to stop. Normal banks once the turn's
/// points pass a line that depends on how many dice it would roll (the
/// fewer, the likelier a Farkle: 1 die 67%, 2 dice 44%, 3 dice 28%, 4 dice
/// 16%, 5 dice 8%, 6 dice 2%), leaning by style, and keeps every scoring
/// die. Easy just wants a big turn, however few dice are left. Hard plays
/// the lines straight, keeps fewer dice to roll more when it pays, chases
/// the leader, and reaching the target, rolls on until its lead is safe
/// enough (everyone else gets one last turn to beat it). Extra Hard works
/// the odds out exactly ([FarkleTable]).
class FarkleBot {
  FarkleBot({required this.me, required this.difficulty, required this.style, Random? rng})
    : _rng = rng ?? Random();

  final int me;
  final Difficulty difficulty;
  final FarkleStyle style;
  final Random _rng;

  static const _line = {1: 300, 2: 300, 3: 400, 4: 700, 5: 2000, 6: 1 << 30};

  /// Hard plays the lines as they are; the others lean by style.
  double get _nerve => difficulty.sharp
      ? 1.0
      : switch (style) {
          FarkleStyle.careful => 0.7,
          FarkleStyle.steady => 1.0,
          FarkleStyle.reckless => 1.6,
        };

  bool _rollsOn(FarkleGame g, int points, int dice) {
    final score = g.scores[me];
    if (score == 0 && points < g.entry) return true;
    final beat = g.toBeat;
    if (beat != null && g.closer != me) return score + points <= beat;
    var line = _line[dice]! * _nerve;
    if (difficulty.sharp) {
      // Behind: push; near the target: take it.
      final leader = [
        for (var p = 0; p < g.players; p++)
          if (p != me) g.scores[p],
      ].fold(0, max);
      if (leader - score > 2000) line *= 1.3;
      if (score + points >= g.target) return _closesOn(g, score + points, dice);
    }
    if (difficulty == Difficulty.easy) {
      // Easy wants a big turn, however few dice are left.
      final flat = switch (style) {
        FarkleStyle.careful => 600,
        FarkleStyle.steady => 900,
        FarkleStyle.reckless => 1300,
      };
      if (dice < 6) line = flat * (0.7 + _rng.nextDouble() * 0.6);
    }
    return points < line;
  }

  /// Farkle chances by dice rolled, and what a roll that scores adds on
  /// average (roughly).
  static const _farkle = {1: 0.667, 2: 0.444, 3: 0.278, 4: 0.157, 5: 0.077, 6: 0.023};
  static const _adds = {1: 75, 2: 100, 3: 170, 4: 250, 5: 350, 6: 450};

  /// The chance someone with one last turn beats a lead of [m].
  static double _catches(int m) {
    if (m < 0) return 1;
    // Fitted to simulated last turns: 0.98 at 0, 0.48 at 500, 0.28 at
    // 1000, 0.085 at 2000, 0.01 at 4000.
    return 0.98 * exp(-m / 900.0 * (m < 500 ? 0.8 : 1.0));
  }

  /// Our chance to win if we stop with [total] (everyone else gets a last
  /// turn to beat it).
  double _winsAt(FarkleGame g, int total) {
    var w = 1.0;
    for (var p = 0; p < g.players; p++) {
      if (p != me) w *= 1 - _catches(total - g.scores[p]);
    }
    return w;
  }

  /// Reaching the target with [total]: stop, or roll on for a safer lead?
  bool _closesOn(FarkleGame g, int total, int dice) {
    final stop = _winsAt(g, total);
    // A Farkle leaves us where we were, still ahead of the field (roughly
    // our share, more when we lead).
    var back = 1.0;
    for (var p = 0; p < g.players; p++) {
      if (p != me) back *= 1 / (1 + exp(-(g.scores[me] - g.scores[p]) / 1000));
    }
    final f = _farkle[dice]!;
    final on = (1 - f) * _winsAt(g, total + _adds[dice]!) + f * back;
    return on > stop;
  }

  FarkleChoice decide(FarkleGame g) {
    final dice = g.rolled;
    if (difficulty == Difficulty.extraHard) {
      final (keep, rollOn) = FarkleTable(g, me).choose(dice);
      return FarkleChoice(keep, rollOn: rollOn);
    }
    final (best, bestScore) = farkleBestKeep(dice);
    final left = dice.length - best.length;
    // Hot dice: keep everything, roll six again (unless the line is passed).
    if (left == 0) {
      return FarkleChoice(best, rollOn: _rollsOn(g, g.turnPoints + bestScore, 6));
    }
    final rollOn = _rollsOn(g, g.turnPoints + bestScore, left);
    if (rollOn && difficulty.sharp) {
      // Rolling on: keep fewer dice when the points given up are small.
      final (few, fewScore) = farkleBestKeep(dice, fewest: true);
      final extra = best.length - few.length;
      if (extra > 0 && bestScore - fewScore <= 50 * extra + 50) {
        return FarkleChoice(few, rollOn: true);
      }
    }
    return FarkleChoice(best, rollOn: rollOn);
  }
}
