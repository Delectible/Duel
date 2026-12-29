import 'dart:math';

import '../difficulty.dart';
import '../study.dart';
import '../thought.dart';
import 'goofspiel.dart';
import 'gops_think.dart';

/// How a bot bids: knobs per difficulty (open for the balance tools).
class GopsSkill {
  const GopsSkill({
    required this.noise,
    this.cost = 0,
    this.temper = 1,
    this.blunder = 0,
    this.reads = false,
    this.lean = 0,
  });

  /// The rough way (Easy, and anyone's blunders): bid the prize's place
  /// among what's left in hand, give or take this much.
  final double noise;

  /// What a card is worth keeping, as a share of the prize it could win
  /// later. 0 = never weighs bids up: always the rough way.
  final double cost;

  /// Randomness in the choice, in points (small = nearly always the
  /// best-looking bid): keeps bids hard to guess.
  final double temper;

  /// Now and then just bids the rough way, without thinking.
  final double blunder;

  /// Expects each player to bid the way they have so far (high, low, wild)
  /// rather than the rough way.
  final bool reads;

  /// With three players, each seat's own temperament (thrifty or spendy, by
  /// this share), so two bots don't bid alike and tie each other.
  final double lean;

  static GopsSkill of(Difficulty d) => switch (d) {
    // Mostly the rough way; otherwise weighs bids up, loosely.
    Difficulty.easy => const GopsSkill(noise: 0.4, cost: 0.8, temper: 3, blunder: 0.6),
    Difficulty.normal => const GopsSkill(noise: 0.18, cost: 0.8, temper: 1, blunder: 0.05),
    Difficulty.hard ||
    Difficulty.extraHard => const GopsSkill(noise: 0.08, cost: 0.9, temper: 0.7, reads: true, lean: 0.15),
  };
}

/// Picks a bid. Easy: mostly roughly matches the prize's place among what's
/// left, often off, else weighs it up loosely. Normal and Hard weigh every
/// card up: how likely it is to win
/// the pot outright against what the others have left (a tie wins nothing:
/// the pot carries on), against what it could win later. Hard also reads how
/// each player has been bidding, and with three players each Hard seat has
/// its own temperament. Only public things are used: the prizes and the
/// cards each player has left (every bid is shown once all are in). Extra
/// Hard plays each bid on to the end in its head ([GopsThink]).
class GopsBot {
  GopsBot({
    required this.me,
    required this.difficulty,
    Random? rng,
    GopsSkill? skill,
    this.study,
    this.studied = 0,
  }) : skill = skill ?? GopsSkill.of(difficulty),
       _rng = rng ?? Random();

  final int me;
  final Difficulty difficulty;
  final GopsSkill skill;
  final Random _rng;

  /// Extra Hard: what's known of how seat [studied] bids, from games before
  /// this one.
  final StudyNotes? study;
  final int studied;

  /// How a pot ranks against the prizes still to come (0 low .. 1 high).
  static double place(Goofspiel g, int worth) {
    final rest = [...g.unseen, worth]..sort();
    return rest.length == 1 ? 1.0 : rest.indexOf(worth) / (rest.length - 1);
  }

  /// Extra Hard's think (the app takes it in steps, see [Thought]).
  Thought<int> think(Goofspiel g) => GopsThink.think(g, me, _rng, study: study, studied: studied);

  /// [decide], as a think the app can spread over the wait.
  Thought<int> thought(Goofspiel g) =>
      difficulty == Difficulty.extraHard ? think(g) : OnTheSpot(() => decide(g));

  /// How likely [me] is to bid each card of its hand (low to high).
  List<double> mix(Goofspiel g) {
    final hand = g.hands[me].toList()..sort();
    return hand.length == 1 ? const [1] : _chances(g, hand, place(g, g.potWorth));
  }

  int decide(Goofspiel g) {
    if (difficulty == Difficulty.extraHard) return think(g).finish();
    final hand = g.hands[me].toList()..sort();
    if (hand.length == 1) return hand.single;
    final q = place(g, g.potWorth);
    if (skill.cost == 0 || _rng.nextDouble() < skill.blunder) {
      final f = (q + (_rng.nextDouble() * 2 - 1) * skill.noise).clamp(0.0, 1.0);
      return hand[(f * (hand.length - 1)).round()];
    }
    final mix = _chances(g, hand, q);
    var r = _rng.nextDouble();
    for (var i = 0; i < hand.length; i++) {
      r -= mix[i];
      if (r <= 0) return hand[i];
    }
    return hand.last;
  }

  /// The chances of bidding each card in [hand] (sorted low to high).
  List<double> _chances(Goofspiel g, List<int> hand, double q) {
    final n = g.players;
    final worth = g.potWorth;
    // What each other player might bid: the rough way, or with reads, the
    // way they have so far (how far their bids strayed from each prize's
    // place).
    final misses = skill.reads ? _misses(g) : null;
    final below = <List<double>>[], atMost = <List<double>>[];
    for (var p = 0; p < n; p++) {
      if (p == me) continue;
      final cards = g.hands[p].toList()..sort();
      final w = [
        for (var i = 0; i < cards.length; i++)
          if (cards.length == 1)
            1.0
          else
            () {
              final f = i / (cards.length - 1);
              var x = 3 * _bump(f - q, 0.2) + 0.1;
              for (final m in misses?[p] ?? const <double>[]) {
                x += _bump(f - q - m, 0.12);
              }
              return x;
            }(),
      ];
      final sum = w.fold(0.0, (a, b) => a + b);
      // Chance they bid under v, and at most v.
      final lt = List.filled(15, 0.0), le = List.filled(15, 0.0);
      for (var v = 1; v <= 14; v++) {
        for (var i = 0; i < cards.length; i++) {
          if (cards[i] < v) lt[v] += w[i] / sum;
          if (cards[i] <= v) le[v] += w[i] / sum;
        }
      }
      below.add(lt);
      atMost.add(le);
    }
    // What card i could win later: matched against the prizes to come.
    final future = g.unseen..sort();
    double later(int i) {
      if (future.isEmpty) return 0;
      final x = i / (hand.length - 1) * (future.length - 1);
      final lo = x.floor(), hi = min(lo + 1, future.length - 1);
      return future[lo] + (future[hi] - future[lo]) * (x - lo);
    }

    final keep = skill.cost * (n > 2 ? 1 + skill.lean * const [0, -1, 1][me % 3] : 1);
    final value = [
      for (var i = 0; i < hand.length; i++)
        () {
          var win = 1.0, tie = 1.0;
          for (var o = 0; o < below.length; o++) {
            win *= below[o][hand[i]];
            tie *= atMost[o][hand[i]];
          }
          // Winning outright; a tie at the top carries the pot on (worth a
          // little: someone takes it later).
          return worth * (win + (tie - win) / n) - keep * later(i);
        }(),
    ];
    // The best-looking bid most often, the others now and then.
    final top = value.reduce(max);
    final t = max(0.05, skill.temper);
    final w = [for (final v in value) exp((v - top) / t)];
    final sum = w.fold(0.0, (a, b) => a + b);
    return [for (final x in w) x / sum];
  }

  static double _bump(double d, double s) => exp(-d * d / (2 * s * s));

  /// Per player, how far each bid so far strayed from the prize's place
  /// (the bid's place in their hand minus the prize's place among those
  /// left).
  static List<List<double>> _misses(Goofspiel g) {
    final out = [for (var p = 0; p < g.players; p++) <double>[]];
    final hands = [
      for (var p = 0; p < g.players; p++) {for (var v = 1; v <= 13; v++) v},
    ];
    final unseen = {for (var v = 1; v <= 13; v++) v};
    for (final r in g.history) {
      unseen.remove(r.prizes.last);
      final rest = [...unseen, r.worth]..sort();
      final q = rest.length == 1 ? 1.0 : rest.indexOf(r.worth) / (rest.length - 1);
      for (var p = 0; p < g.players; p++) {
        final h = hands[p].toList()..sort();
        if (h.length > 1) out[p].add(h.indexOf(r.bids[p]) / (h.length - 1) - q);
        hands[p].remove(r.bids[p]);
      }
    }
    return out;
  }
}
