import 'dart:math';

import '../difficulty.dart';
import 'bank.dart';

/// How a bot plays the bank.
enum BankStyle {
  /// Banks early and often.
  chicken,

  /// Waits for a decent bank.
  steady,

  /// Rides it as long as it dares.
  daredevil,
}

/// Decides after each roll whether to bank. Each round it picks a target
/// (from its style, plus some luck). Easy banks at it, give or take a
/// wobble, whatever the scores. Normal shifts it by the scores (behind
/// the leader with few rounds left it pushes harder, ahead it plays safe),
/// waits a little longer while others are in, and when it's the last one
/// in, banks as soon as that puts it top. Hard plays for the win: it
/// works out its chances roll by roll and waits the others out, banking
/// first only when the bank's big.
class BankBot {
  BankBot({required this.me, required this.style, required this.difficulty, Random? rng})
    : _rng = rng ?? Random();

  final int me;
  final BankStyle style;
  final Difficulty difficulty;
  final Random _rng;

  int _round = 0;
  double _target = 0;

  double _base() => switch (style) {
    BankStyle.chicken => 110,
    BankStyle.steady => 180,
    BankStyle.daredevil => 320,
  };

  /// Should it bank now? Only asked while it's still in and can bank.
  bool wantsToBank(BankGame g) {
    if (!g.canBank(me)) return false;
    if (g.round != _round) {
      _round = g.round;
      // Luck of the round: a bit lower or higher.
      _target = _base() * (0.7 + _rng.nextDouble() * 0.7);
    }
    final alone = g.stillIn.length == 1;
    if (difficulty == Difficulty.hard) {
      // A big bank while others are still in: take it (the bigger the
      // table, the bigger it waits for).
      final big = _target * (1.45 + min(0.65, max(0, g.players - 3) * 0.4));
      if (!alone && !g.safe && g.bank >= big) return true;
      return _hardBanks(g);
    }
    if (difficulty == Difficulty.normal && alone && !g.safe) {
      // The last one in: bank once it puts us top; in the last round,
      // nothing less will do.
      final best = [
        for (var p = 0; p < g.players; p++)
          if (p != me) g.scores[p],
      ].fold(0, max);
      if (g.scores[me] + g.bank > best) return true;
      if (g.round == g.rounds) return false;
    }
    // Never bank on the safe rolls unless it's a lot already.
    if (g.safe && g.bank < _target * 0.9) return false;
    final leader = [
      for (var p = 0; p < g.players; p++)
        if (p != me) g.scores[p],
    ].fold(0, max);
    final gap = leader - g.scores[me];
    final left = g.rounds - g.round + 1;
    var target = _target;
    if (difficulty != Difficulty.easy) {
      if (gap > 0) target += gap / left * 0.5;
      if (gap < 0) target *= 0.85;
      // Others still in: no hurry, see who blinks first.
      if (!alone) target *= 1.3 - 0.05 * (g.players - 2);
    }
    // Each roll past the safe ones, a little more nervous.
    final nerves = max(0, g.rolls - bankSafeRolls) * (style == BankStyle.daredevil ? 0.02 : 0.05);
    target *= (1 - nerves).clamp(0.4, 1.0);
    // Easy bots wobble.
    if (difficulty == Difficulty.easy) target *= 0.6 + _rng.nextDouble() * 0.8;
    return g.bank >= target;
  }

  // --- Hard: plays for the win --------------------------------------------------

  /// Hard weighs its chance of winning the game: banked players' totals are
  /// fixed, anyone still in rides the same bank (so a bust costs nothing
  /// against them), and with the rounds left a lead is worth less the
  /// longer the game. It looks ahead roll by roll (the odds of a 7,
  /// doubles and the rest) and banks only when that's worth more than
  /// rolling on, which means it waits out anyone still in.
  bool _hardBanks(BankGame g) {
    final left = g.rounds - g.round;
    // Nobody yet (literals: on the web `1 << 40` is 0, shifts are 32-bit).
    var banked = -1099511627776, still = -1099511627776;
    for (var p = 0; p < g.players; p++) {
      if (p == me) continue;
      if (g.banked[p]) {
        banked = max(banked, g.scores[p]);
      } else {
        still = max(still, g.scores[p]);
      }
    }
    final mine = g.scores[me];
    final sigma = 180 * sqrt(max(1, left));
    double win(int d) {
      if (left == 0) return d > 0 ? 1 : (d == 0 ? 0.5 : 0);
      return _phi(d / sigma);
    }

    // What banking with [x] this round is worth (those still in get it too).
    double bankAt(int x) => win(mine + x - max(banked, still + x));
    final bust = bankAt(0);
    // The best we can do from a bank of b after the safe rolls, worked out
    // from the top down (past [top] it just banks).
    final gap = banked < -549755813888 ? 0 : (banked - mine).abs();
    final lo = g.bank, top = max(lo, min(6000, max(2 * lo, lo + 400 + 2 * gap)));
    final after = List<double>.filled(top - lo + 1, 0);
    double at(int b) => b > top ? bankAt(b) : after[b - lo];
    for (var b = top; b >= lo; b--) {
      var on = 6 * bust + 6 * at(2 * b);
      for (final (s, ways) in _sums) {
        on += ways * at(b + s);
      }
      after[b - lo] = max(bankAt(b), on / 36);
    }
    // The safe rolls: no 7 to fear (it adds 70), doubles just add.
    double value(int b, int r) {
      if (r >= bankSafeRolls) return at(b);
      var on = 0.0;
      for (var s = 2; s <= 12; s++) {
        on += (6 - (s - 7).abs()) * value(b + (s == 7 ? bankSafeSeven : s), r + 1);
      }
      return max(bankAt(b), on / 36);
    }

    final now = bankAt(g.bank);
    double on;
    if (g.safe) {
      on = 0;
      for (var s = 2; s <= 12; s++) {
        on += (6 - (s - 7).abs()) * value(g.bank + (s == 7 ? bankSafeSeven : s), g.rolls + 1);
      }
      on /= 36;
    } else {
      on = 6 * bust + 6 * at(2 * g.bank);
      for (final (s, ways) in _sums) {
        on += ways * at(g.bank + s);
      }
      on /= 36;
    }
    // Level pegging: wait while anyone's still in, else take it.
    if ((now - on).abs() < 1e-9) return still < -549755813888;
    return now > on;
  }

  /// After the safe rolls, the rolls that add (not a 7, not doubles):
  /// (total, ways out of 36).
  static const _sums = [(3, 2), (4, 2), (5, 4), (6, 4), (8, 4), (9, 4), (10, 2), (11, 2)];

  /// The standard normal CDF.
  static double _phi(double x) {
    // Abramowitz and Stegun 7.1.26.
    final t = 1 / (1 + 0.3275911 * x.abs() / sqrt2);
    final y =
        1 -
        (((((1.061405429 * t - 1.453152027) * t) + 1.421413741) * t - 0.284496736) * t + 0.254829592) *
            t *
            exp(-x * x / 2);
    return x >= 0 ? (1 + y) / 2 : (1 - y) / 2;
  }
}
