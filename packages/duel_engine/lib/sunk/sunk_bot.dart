import 'dart:math';

import '../difficulty.dart';
import 'sunk.dart';

/// How a bot dives.
enum SunkStyle {
  /// Comes up early with a small bag.
  cautious,

  /// Weighs it up.
  steady,

  /// Stays down far too long.
  greedy,
}

/// A bot's choice.
class SunkChoice {
  const SunkChoice.draw() : kind = 'draw', target = null, take = null;
  const SunkChoice.surface() : kind = 'surface', target = null, take = null;
  const SunkChoice.aim(int this.target) : kind = 'aim', take = null;
  const SunkChoice.chart({required bool this.take}) : kind = 'chart', target = null;

  final String kind;
  final int? target;
  final bool? take;

  Map<String, Object?> toJson() => {'kind': kind, 'target': ?target, 'take': ?take};
}

/// Plays Sunk. Normal draws while what it stands to gain beats what it
/// risks (counting the sea), pushes harder when behind and near the end,
/// aims Hooks and Cut Lines at whoever hurts most, and reads Maps. Easy
/// comes up once its bag feels big enough, whatever the sea holds, and
/// aims anywhere. Hard weighs every card left in the sea, the others'
/// specials while it stays down, and passes a Map's card that would sink
/// the next diver.
class SunkBot {
  SunkBot({required this.me, required this.difficulty, required this.style, Random? rng})
    : _rng = rng ?? Random();

  final int me;
  final Difficulty difficulty;
  final SunkStyle style;
  final Random _rng;

  double get _nerve => switch (style) {
    SunkStyle.cautious => 0.8,
    SunkStyle.steady => 1.0,
    SunkStyle.greedy => 1.3,
  };

  /// The chance the next card busts us, as this bot sees it.
  double _risk(SunkGame g) {
    if (g.air[me] > 0) return 0;
    final exact = g.bustChance(me);
    if (difficulty == Difficulty.hard) return exact;
    // Normal plays like most people: a rough feel for the sea, not a
    // count. It half remembers what's gone and guesses the rest as if the
    // sea were full, give or take.
    var full = 0;
    for (final c in g.bags[me]) {
      full += sunkTreasureCounts[c.value] ?? 0;
    }
    final rough = full / _seaSize;
    final feel = roughWeight * rough + (1 - roughWeight) * exact;
    return (feel * (1 + (_rng.nextDouble() - 0.5) * roughNoise)).clamp(0.0, 1.0);
  }

  /// How much Normal goes by feel rather than the count, and how far its
  /// feel wobbles (tuned by tool/balance/sunk.dart).
  static const roughWeight = 0.6;
  static const roughNoise = 0.5;

  /// How much bolder Hard dives for each player past two.
  static const hardBold = 1.0;

  static final _seaSize = sunkDeck().length;

  bool wantsToDraw(SunkGame g) {
    final bag = g.worth(me);
    if (bag == 0) return true;
    if (difficulty == Difficulty.hard) return _hardDraws(g, bag);
    // What a safe draw adds, on average.
    var gain = 4.0;
    // Close to five different (the haul bonus) or a run: the next card's worth more.
    final kinds = {for (final c in g.bags[me]) c.value}.length;
    if (kinds == sunkHaulSize - 1) gain += sunkHaulBonus * 0.8;
    if (!g.hasRun(me) && kinds >= 2) gain += 2;
    final leader = [
      for (var q = 0; q < g.players; q++)
        if (q != me) g.scores[q],
    ].fold(0, max);
    var nerve = _nerve;
    if (difficulty != Difficulty.easy) {
      final behind = leader - g.scores[me];
      // Someone's about to win: dive deep.
      if (leader >= g.target * 0.85 && behind > 0) nerve *= 1.5;
      if (behind > 40) nerve *= 1.15;
      // We'd win by surfacing now.
      if (g.scores[me] + bag >= g.target && g.scores[me] + bag > leader) return false;
    }
    if (difficulty == Difficulty.easy) {
      // Easy comes up once the bag feels big enough (more at a bigger
      // table, to keep up), whatever the sea holds.
      var enough = min(23, 11 + 4 * (g.players - 2)) * nerve * (0.7 + _rng.nextDouble() * 0.6);
      if (kinds == sunkHaulSize - 1) enough += 8;
      return bag < enough;
    }
    // Draw if what we'd add beats what we'd lose.
    final risk = _risk(g);
    return (1 - risk) * gain * nerve > risk * bag;
  }

  /// What Spare Air is worth to Hard (a bust it won't suffer).
  static const _airWorth = 3.0;

  /// Hard plays for the win: it weighs every card that could come up (by
  /// what's left in the sea, which everyone can count): treasure, a bust
  /// (Spare Air spends instead), the run and six-different bonuses,
  /// specials (good for us, or bad for a rival still under), the risk of
  /// the others' Hooks, Cut Lines and Boo!s while we stay down; at the end
  /// it must beat whoever has already got there.
  bool _hardDraws(SunkGame g, int bag) {
    final my = g.scores[me];
    // Who's already up this round with enough to win, and with how much.
    var mustBeat = -1, best = 0;
    for (var q = 0; q < g.players; q++) {
      if (q == me) continue;
      best = max(best, g.scores[q]);
      if (!g.diving(q) && g.scores[q] >= g.target) mustBeat = max(mustBeat, g.scores[q]);
    }
    if (mustBeat >= 0) {
      // Short of it, surfacing loses: dive on. Past it, take it.
      return my + bag <= mustBeat;
    }
    // Surfacing now gets there first: take it.
    if (my + bag >= g.target && my + bag > best) return false;
    final left = g.unseen();
    final total = left.values.fold(0, (a, b) => a + max(0, b));
    if (total == 0) return false;
    final held = {for (final c in g.bags[me]) c.value};
    final run = g.hasRun(me);
    // Hurting one rival is worth a share of what it's worth to us.
    final rivals = [
      for (var q = 0; q < g.players; q++)
        if (q != me && g.diving(q)) q,
    ];
    final share = 1 / max(1, g.players - 1);
    int bestOf(int q, {bool notHeld = false}) =>
        g.bags[q].where((c) => !notHeld || !held.contains(c.value)).fold(0, (a, c) => max(a, c.value));
    var hookGain = 0.0, cutGain = 0.0, booGain = 0.0;
    for (final q in rivals) {
      final v = bestOf(q, notHeld: true);
      hookGain = max(hookGain, v * (1 + share));
      cutGain = max(cutGain, bestOf(q) * share);
      booGain += g.bustChance(q) * g.worth(q) * share;
    }
    double p(String id) => max(0, left[id] ?? 0) / total;
    var ev = 0.0;
    left.forEach((id, n) {
      if (n <= 0 || !id.startsWith('t')) return;
      final v = int.parse(id.substring(1));
      if (held.contains(v)) {
        ev -= p(id) * (g.air[me] > 0 ? _airWorth : bag);
      } else {
        final more = {...held, v};
        var add = v.toDouble();
        if (!run && more.any((x) => more.contains(x + 1) && more.contains(x + 2))) add += sunkRunBonus;
        if (more.length >= sunkHaulSize) add += sunkHaulBonus;
        ev += p(id) * add;
      }
    });
    ev +=
        p('air') * _airWorth + p('hook') * hookGain + p('cut') * cutGain + p('boo') * booGain + p('map') * 2;
    // Staying under: the others still down draw before our next turn; each
    // Hook or Cut Line finds one of the divers, a Boo! makes us draw.
    if (rivals.isNotEmpty) {
      ev -= (p('hook') + p('cut')) * bestOf(me) + rivals.length * p('boo') * g.bustChance(me) * bag;
    }
    // Behind with the end in sight: worth more risk.
    if (best >= g.target * 0.8 && best > my) ev += bag * 0.15;
    // A touch bold: one card's worth undersells the draws that may follow,
    // and at a bigger table only a big haul beats everyone.
    return ev > -1.5 - hardBold * (g.players - 2);
  }

  SunkChoice decide(SunkGame g) {
    switch (g.pending) {
      case SunkKind.hook || SunkKind.cut:
        final ts = g.targets;
        // The one with the most to lose (Easy: anyone), the leader first.
        final pick = difficulty == Difficulty.easy
            ? ts[_rng.nextInt(ts.length)]
            : (ts..sort((a, b) => (g.worth(b) + g.scores[b] ~/ 4).compareTo(g.worth(a) + g.scores[a] ~/ 4)))
                  .first;
        return SunkChoice.aim(pick);
      case SunkKind.map:
        final c = g.peeked;
        if (c == null) return const SunkChoice.chart(take: false);
        final bad = c.isTreasure && g.holds(me, c.value) && g.air[me] == 0;
        if (bad || difficulty != Difficulty.hard || !c.isTreasure) return SunkChoice.chart(take: !bad);
        // Hard leaves a treasure on top when it'd sink the next diver and
        // that's worth more than having it.
        final next = [
          for (var i = 1; i < g.players; i++)
            if (g.diving((me + i) % g.players)) (me + i) % g.players,
        ].firstOrNull;
        final sinks = next != null && g.holds(next, c.value) && g.air[next] == 0;
        return SunkChoice.chart(take: !(sinks && g.worth(next) / max(1, g.players - 1) > c.value));
      default:
        return wantsToDraw(g) ? const SunkChoice.draw() : const SunkChoice.surface();
    }
  }

  /// How long it seems to think (0..1): longer on close calls.
  double tempo(SunkGame g) {
    final r = g.bustChance(me);
    return (0.3 + (0.5 - (r - 0.25).abs()) * 0.8 + _rng.nextDouble() * 0.2).clamp(0.0, 1.0);
  }
}

/// Plays one move for whoever's turn it is.
void sunkPlay(SunkGame g, SunkChoice c) {
  final p = g.turn;
  switch (c.kind) {
    case 'draw':
      g.draw(p);
    case 'surface':
      g.surface(p);
    case 'aim':
      g.aim(p, c.target!);
    case 'chart':
      g.chart(p, take: c.take!);
  }
}
