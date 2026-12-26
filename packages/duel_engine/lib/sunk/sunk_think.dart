import 'dart:math';

import '../thought.dart';
import 'sunk.dart';
import 'sunk_bot.dart';

/// Extra Hard's Sunk: shuffles the cards still in the sea again and again
/// (the tracker shows which), plays the round out from each choice with
/// everyone diving well, and goes for the one that wins the game most
/// often, not the one that brings up most.
abstract final class SunkThink {
  static int budget = 700;

  static Thought<SunkChoice> think(SunkGame g, int me, Random rng) {
    if (g.offer == null && g.worth(me) == 0) return Settled(const SunkChoice.dive());
    final moves = g.offer != null
        ? const [SunkChoice.pick(drift: false), SunkChoice.pick(drift: true)]
        : const [SunkChoice.dive(), SunkChoice.surface()];
    final left = [
      for (final e in g.left.entries)
        for (var k = 0; k < e.value; k++) SunkCard.parse(e.key),
    ];
    final bots = [for (var p = 0; p < g.players; p++) SunkBot.quick(me: p, rng: rng)];
    // What a round brings in on the way: how far apart scores drift.
    return Playouts<List<SunkCard>, SunkChoice>(
      moves: moves,
      budget: budget,
      deal: () => [...left]..shuffle(rng),
      play: (sea, m) {
        final sim = SunkGame.guess(g, sea)..reshuffle = (c) => c.shuffle(rng);
        sunkPlay(sim, m);
        while (!sim.isOver && sim.round == g.round) {
          sunkPlay(sim, bots[sim.turn].decide(sim));
        }
        return _worth(sim, me, g.rounds - g.round);
      },
    );
  }

  /// The chance [me] wins from these scores with [left] rounds to go.
  static double _worth(SunkGame g, int me, int left) {
    if (left == 0) {
      final w = g.winners;
      return w.contains(me) ? 1 / w.length : 0;
    }
    final spread = 14.0 * sqrt(left);
    var sum = 0.0;
    final top = g.scores.reduce(max);
    double w(int p) => exp((g.scores[p] - top) * 1.7 / spread);
    for (var p = 0; p < g.players; p++) {
      sum += w(p);
    }
    return w(me) / sum;
  }
}
