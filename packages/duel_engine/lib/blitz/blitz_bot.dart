import 'dart:math';

import '../cards.dart';
import '../difficulty.dart';
import '../thought.dart';
import 'blitz.dart';
import 'blitz_think.dart';

/// How a bot plays: knobs per difficulty (open for the balance tools).
class BlitzSkill {
  const BlitzSkill({required this.noise, this.slip = 0, this.crowd = 0, this.sharp = false});

  /// Randomness added to every move's score (the scores run about 0..150).
  final double noise;

  /// Chance of not thinking at all: any legal move, an attack half the time
  /// when there is one.
  final double slip;

  /// More slips (or fewer, below 0) for each player past two: a crowded
  /// table is harder to follow, or where Hard's eye counts most.
  final double crowd;

  /// Hard's eye: always at the leader, hoards a colour for its next Blitz,
  /// saves its Aces.
  final bool sharp;

  static BlitzSkill of(Difficulty d) => switch (d) {
    Difficulty.easy => const BlitzSkill(noise: 30, slip: 0.35, crowd: 0.1),
    Difficulty.normal => const BlitzSkill(noise: 12),
    Difficulty.hard ||
    Difficulty.extraHard => const BlitzSkill(noise: 3, slip: 0.1, crowd: -0.025, sharp: true),
  };
}

/// Plays Blitz for a bot.
///
/// Every move is scored: a Blitz on the castle with the most face-up cards,
/// then knocking out a castle's last card, pairs (free cards and another
/// go), strikes on the biggest castle, fortifying when low, and scouting
/// with the card it needs least. Easy often doesn't think (any move; an
/// attack when it sees one, half the time), more so at a crowded table, and
/// judges loosely; Normal a little loosely; Hard aims harder (always at the
/// leader), hoards a colour for its next Blitz and saves its Aces, but now
/// and then slips too. Extra Hard plays the next rounds out in its head
/// ([BlitzThink]).
class BlitzBot {
  BlitzBot({required this.difficulty, required this.rng, BlitzSkill? skill})
    : skill = skill ?? BlitzSkill.of(difficulty);

  /// How everyone plays in Extra Hard's head: Hard without the slips.
  BlitzBot.quick(this.rng) : difficulty = Difficulty.hard, skill = const BlitzSkill(noise: 6, sharp: true);

  final Difficulty difficulty;
  final Random rng;
  final BlitzSkill skill;

  /// Extra Hard's think (the app takes it in steps, see [Thought]).
  Thought<BlitzMove> think(Blitz g, int me) =>
      BlitzThink.think(g, me, rng, (g, p, m) => _score(g, p, m, true));

  /// [decide], as a think the app can spread over the wait.
  Thought<BlitzMove> thought(Blitz g, int me) => difficulty == Difficulty.extraHard && g.moves(me).length > 1
      ? think(g, me)
      : OnTheSpot(() => decide(g, me));

  BlitzMove decide(Blitz g, int me) {
    final moves = g.moves(me);
    if (moves.length == 1) return moves.single;
    if (difficulty == Difficulty.extraHard) return think(g, me).finish();
    if (rng.nextDouble() < skill.slip + skill.crowd * (g.players - 2)) {
      final attacks = moves.where((m) => m is Strike || m is BlitzAttack).toList();
      if (attacks.isNotEmpty && rng.nextBool()) return attacks[rng.nextInt(attacks.length)];
      final calm = moves.where((m) => m is! Scout).toList();
      final pool = calm.isNotEmpty && rng.nextBool() ? calm : moves;
      return pool[rng.nextInt(pool.length)];
    }
    final hard = skill.sharp;
    BlitzMove? best;
    var bestScore = -1e9;
    for (final m in moves) {
      final s = _score(g, me, m, hard) + rng.nextDouble() * skill.noise;
      if (s > bestScore) {
        bestScore = s;
        best = m;
      }
    }
    return best!;
  }

  double _score(Blitz g, int me, BlitzMove m, bool hard) {
    final hand = g.hands[me];
    final mine = g.castles[me].length;
    final leader = g.alive.where((p) => p != me).map((p) => g.castles[p].length).fold(0, max);
    // A bigger castle is a bigger threat; Hard always goes for the leader.
    double threat(int q) => g.castles[q].length / max(1, leader) * (hard ? 20 : 8);
    final red = hand.where((c) => c.suit.isRed).length;
    final black = hand.length - red;
    final hoard = red >= black; // the colour Hard is saving for a Blitz
    final counts = <int, int>{};
    for (final c in hand) {
      counts[c.rank] = (counts[c.rank] ?? 0) + 1;
    }
    // What a hand card is worth keeping.
    double keep(PlayingCard c) {
      var v = c.rank / 14;
      if (c.rank == 14) v += hard ? 30 : 12;
      if ((counts[c.rank] ?? 0) >= 2) v += 10;
      if (hard && c.suit.isRed == hoard && max(red, black) >= 3) v += 6;
      return v;
    }

    switch (m) {
      case BlitzAttack(:final target):
        final up = g.faceUpCount(target);
        final kills = up == g.castles[target].length;
        return 90 + up * 12 + (kills ? 40 : 0) + threat(target);
      case Strike(:final card, :final target, :final index):
        final castle = g.castles[target];
        final blind = !castle[index].faceUp;
        var s = (blind ? 52 : 60) + threat(target) - keep(card);
        if (castle.length == 1) s += 35; // knocks them out
        return s;
      case Pair(:final rank):
        return 68 - (rank == 14 ? (hard ? 40 : 15) : 0);
      case Fortify(:final card):
        return (mine <= 2 ? 72 : (mine <= 4 ? 58 : 40)) - keep(card);
      case Scout(:final card, :final target):
        // Scouting a castle we could then hit (a matching card in hand).
        return 20 + threat(target) * 0.5 - keep(card) * 1.5;
      case Discard(:final card):
        // Throw away the card worth least to keep.
        return -50 - keep(card);
      case PassTurn():
        return -100;
    }
  }
}
