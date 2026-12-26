import 'dart:math';

import '../difficulty.dart';
import '../thought.dart';
import 'sunk.dart';
import 'sunk_think.dart';

/// How a bot dives.
enum SunkStyle {
  /// Comes up early with a small bag.
  cautious,

  /// Weighs it up.
  steady,

  /// Stays down too long.
  greedy,
}

/// A bot's choice.
class SunkChoice {
  const SunkChoice.dive() : kind = 'dive', drift = null;
  const SunkChoice.surface() : kind = 'surface', drift = null;
  const SunkChoice.pick({required bool this.drift}) : kind = 'pick';

  final String kind;

  /// For a pick: keep the drift card (else the one just flipped).
  final bool? drift;

  Map<String, Object?> toJson() => {'kind': kind, 'drift': ?drift};

  static SunkChoice fromJson(Map<Object?, Object?> m) => switch (m['kind']) {
    'dive' => const SunkChoice.dive(),
    'surface' => const SunkChoice.surface(),
    'pick' => SunkChoice.pick(drift: m['drift'] == true),
    _ => throw StateError('Dive, surface or pick'),
  };
}

/// Plays Sunk.
///
/// Hard counts the sea exactly (the tracker shows it): it dives whenever
/// the drift is a safe fallback, and otherwise when what a blind flip
/// stands to add beats what it risks; it keeps the card worth most to it
/// less the danger it adds (big numbers have many twins still in the sea),
/// and leaves the next diver a card that's no use to them; on the last
/// round it plays for the win. Normal weighs the same things by feel, with
/// a rougher count. Easy comes up once its bag feels big enough and keeps
/// the bigger treasure. Extra Hard plays the round out in its head
/// ([SunkThink]).
class SunkBot {
  SunkBot({required this.me, required this.difficulty, required this.style, Random? rng})
    : _rng = rng ?? Random();

  /// How everyone dives in Extra Hard's head: as Hard does.
  SunkBot.quick({required this.me, required Random rng})
    : difficulty = Difficulty.hard,
      style = SunkStyle.steady,
      _rng = rng;

  final int me;
  final Difficulty difficulty;
  final SunkStyle style;
  final Random _rng;

  double get _nerve => switch (style) {
    SunkStyle.cautious => 0.85,
    SunkStyle.steady => 1.0,
    SunkStyle.greedy => 1.2,
  };

  // Tuned by tool/sunk/simulate.dart.
  /// How much Hard reckons a blind flip is worth beyond the card itself
  /// (the dives it opens up).
  static double hardBold = 2.0;

  /// How heavily Hard weighs the danger a kept number adds.
  static double hardRisk = 6;

  /// Normal's weight on it.
  static double normalRisk = 2;

  /// What Spare Air is worth to Hard, as a share of the bag it may save.
  static double airShare = 0.35;

  /// How much Normal goes by feel rather than the count, and how far its
  /// feel wobbles.
  static double roughWeight = 0.5;
  static double roughNoise = 0.5;

  bool get _hard => difficulty.sharp;
  bool get _easy => difficulty == Difficulty.easy;

  /// Extra Hard's think (the app takes it in steps, see [Thought]).
  Thought<SunkChoice> think(SunkGame g) => SunkThink.think(g, me, _rng);

  SunkChoice decide(SunkGame g) {
    if (difficulty == Difficulty.extraHard) return think(g).finish();
    if (g.offer != null) return SunkChoice.pick(drift: _keepDrift(g));
    return wantsToDive(g) ? const SunkChoice.dive() : const SunkChoice.surface();
  }

  // --- Dive or surface ------------------------------------------------------------

  bool wantsToDive(SunkGame g) {
    final bag = g.worth(me);
    if (bag == 0) return true;
    // A drift we can keep: the dive can't sink us.
    final safe = g.keeps(me, g.drift) || g.air[me] > 0;
    if (_easy) {
      if (safe && _rng.nextBool()) return true;
      final enough = (12 + 2 * min(2, g.players - 2)) * _nerve * (0.75 + _rng.nextDouble() * 0.5);
      return bag < enough;
    }
    final end = _endgame(g, bag);
    if (end != null) return end;
    if (safe) return true;
    final risk = _risk(g);
    final gain = _gain(g);
    var nerve = _nerve;
    final behind = _bestRival(g) - g.scores[me];
    if (behind > 0 && g.round >= g.rounds - 1) nerve *= 1.3;
    if (_hard) {
      // Hard: the exact expected change against surfacing now.
      return (1 - risk) * (gain + hardBold) - risk * _loss(g, bag) > 0;
    }
    return (1 - risk) * (gain + 1.0) * nerve > risk * bag;
  }

  /// On the last round, knowing what everyone has: dive or surface to
  /// win, if that settles it (null: play on as usual).
  bool? _endgame(SunkGame g, int bag) {
    if (g.round < g.rounds) return null;
    final mine = g.scores[me] + bag;
    var best = 0;
    var othersDone = true;
    for (var q = 0; q < g.players; q++) {
      if (q == me) continue;
      final at = g.scores[q] + (g.diving(q) ? g.worth(q) : 0);
      best = max(best, at);
      if (g.diving(q)) othersDone = false;
    }
    if (othersDone) return mine <= best;
    // Still short of what someone else already has: nothing to lose.
    if (mine <= best && _hard) return true;
    return null;
  }

  int _bestRival(SunkGame g) => [
    for (var q = 0; q < g.players; q++)
      if (q != me) g.scores[q],
  ].fold(0, max);

  /// The chance a blind flip sinks us, as this bot sees it.
  double _risk(SunkGame g) {
    if (g.air[me] > 0) return 0;
    final exact = g.repeatChance(me);
    if (_hard) return exact;
    // A rough feel: as if the sea were full, half remembered.
    var full = 0;
    for (final c in g.bags[me]) {
      full += c.value;
    }
    final rough = full / _fullSea;
    final feel = roughWeight * rough + (1 - roughWeight) * exact;
    return (feel * (1 + (_rng.nextDouble() - 0.5) * roughNoise)).clamp(0.0, 1.0);
  }

  static final _fullSea = sunkDeck().where((c) => c.kind != SunkKind.boo).length;

  /// What a card that can be kept adds on average (a haul counts its bonus).
  double _gain(SunkGame g) {
    var sum = 0.0, n = 0;
    final kinds = g.kinds(me);
    g.left.forEach((id, k) {
      if (k <= 0 || id == 'boo') return;
      final c = SunkCard.parse(id);
      if (!g.keeps(me, c)) return;
      var v = c.isTreasure ? c.value.toDouble() : _airWorth(g);
      if (c.isTreasure && kinds + 1 >= sunkHaulSize) v += sunkHaulBonus;
      sum += v * k;
      n += k;
    });
    return n == 0 ? 0 : sum / n;
  }

  double _airWorth(SunkGame g) => 1 + airShare * g.worth(me);

  /// What sinking costs: the bag (with Spare Air, the air instead).
  double _loss(SunkGame g, int bag) => g.air[me] > 0 ? _airWorth(g) : bag.toDouble();

  // --- Which to keep -------------------------------------------------------------

  /// Keep the drift card rather than the one just flipped?
  bool _keepDrift(SunkGame g) {
    final c = g.offer!, d = g.drift!;
    if (_easy) {
      // The bigger treasure (Spare Air once the bag's worth guarding).
      double v(SunkCard x) => x.isTreasure ? x.value.toDouble() : (g.worth(me) >= 10 ? 9 : 0);
      return v(d) > v(c) || (v(d) == v(c) && _rng.nextBool());
    }
    final keepD = _value(g, d) - _leaveCost(g, c);
    final keepC = _value(g, c) - _leaveCost(g, d);
    return keepD > keepC;
  }

  /// What keeping [c] is worth to us: its points, less the danger it adds
  /// (each twin left in the sea is a card we can't keep).
  double _value(SunkGame g, SunkCard c) {
    if (!c.isTreasure) return _airWorth(g);
    var v = c.value.toDouble();
    final kinds = g.kinds(me);
    if (kinds + 1 >= sunkHaulSize) return v + sunkHaulBonus + 100;
    final total = max(1, g.seaSize - (g.left['boo'] ?? 0));
    final twins = (g.left[c.id] ?? 0) / total;
    final weight = _hard ? hardRisk : normalRisk;
    v -= weight * twins * (g.worth(me) + c.value + 4);
    // Normal half sees it.
    if (!_hard) v += (_rng.nextDouble() - 0.5) * 2;
    return v;
  }

  /// What leaving [l] face up costs us: a gift to the next diver if they
  /// can keep it, a blind flip for them if not. Next to dive is us again
  /// when we're the only one down. Normal only thinks of itself.
  double _leaveCost(SunkGame g, SunkCard l) {
    if (!_hard) return 0;
    int? next;
    for (var i = 1; i <= g.players; i++) {
      final q = (me + i) % g.players;
      if (g.diving(q)) {
        next = q;
        break;
      }
    }
    if (next == null) return 0;
    if (next == me) return g.keeps(me, l) ? -0.5 * (l.isTreasure ? l.value : 2) : 0;
    final share = 1 / max(1, g.players - 1);
    if (g.keeps(next, l)) return share * (l.isTreasure ? l.value + 1 : 3);
    return -share * g.repeatChance(next) * g.worth(next) * 0.5;
  }

  /// How long it seems to think (0..1): longer on close calls.
  double tempo(SunkGame g) {
    final r = g.offer != null ? 0.25 : g.bustChance(me);
    return (0.3 + (0.5 - (r - 0.25).abs()) * 0.8 + _rng.nextDouble() * 0.2).clamp(0.0, 1.0);
  }
}

/// Plays one move for whoever's turn it is.
void sunkPlay(SunkGame g, SunkChoice c) {
  final p = g.turn;
  switch (c.kind) {
    case 'dive':
      g.dive(p);
    case 'surface':
      g.surface(p);
    case 'pick':
      g.pick(p, fromDrift: c.drift!);
  }
}
