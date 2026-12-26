import 'dart:math';

import '../cards.dart';
import '../thought.dart';
import 'blitz.dart';
import 'blitz_bot.dart';

/// Extra Hard's Blitz: makes up the hands and face-down cards it can't see
/// (from the cards nobody has shown), tries its best-looking moves, plays
/// the next few rounds out with everyone playing well, and goes for the
/// move that leaves it best placed.
abstract final class BlitzThink {
  static int budget = 260, budgetMore = 140;

  /// How many turns ahead, for each player still in (two at the table, or more).
  static int rounds = 3, roundsMore = 2;

  /// How many of the best-looking moves are worth trying.
  static int width = 7;

  static Thought<BlitzMove> think(
    Blitz g,
    int me,
    Random rng,
    double Function(Blitz g, int p, BlitzMove m) score,
  ) {
    final all = g.moves(me);
    if (all.length == 1) return Settled(all.single);
    final marks = {for (final m in all) m: score(g, me, m)};
    all.sort((a, b) => marks[b]!.compareTo(marks[a]!));
    // Alike: the same card at any face-down card of the same castle.
    final moves = <BlitzMove>[];
    final had = <Object>{};
    for (final m in all) {
      final same = switch (m) {
        Scout(:final card, :final target) => ('scout', card, target),
        Strike(:final card, :final target, :final index) when !g.castles[target][index].faceUp => (
          'blind',
          card,
          target,
        ),
        _ => m,
      };
      if (had.add(same)) moves.add(m);
      if (moves.length >= width) break;
    }
    if (moves.length == 1) return Settled(moves.single);

    // Every card nobody has shown.
    final count = List.filled(52, Blitz.decksFor(g.players));
    void out(PlayingCard c) {
      if (!c.isHidden) count[c.id]--;
    }

    g.hands[me].forEach(out);
    g.discard.forEach(out);
    var hidden = 0;
    for (final c in g.castles) {
      for (final cc in c) {
        cc.faceUp ? out(cc.card) : hidden++;
      }
    }
    final unseen = [
      for (final c in PlayingCard.fullDeck)
        for (var k = 0; k < count[c.id]; k++) c,
    ];
    final bot = BlitzBot.quick(rng);
    final limit = g.alive.length * (g.players > 2 ? roundsMore : rounds);
    return Playouts<List<PlayingCard>, BlitzMove>(
      moves: moves,
      budget: g.players > 2 ? budgetMore : budget,
      deal: () => [...unseen]..shuffle(rng),
      play: (deck, m) {
        var i = hidden;
        final hands = [
          for (var p = 0; p < g.players; p++)
            if (p == me) [...g.hands[p]] else deck.sublist(i, i += g.hands[p].length),
        ];
        final sim = Blitz.guess(
          g,
          hands: hands,
          hidden: deck.sublist(0, hidden),
          pile: deck.sublist(i),
          rng: rng,
        );
        sim.apply(m);
        final end = g.turns + limit;
        while (!sim.isOver && !sim.isOut(me) && sim.turns < end) {
          sim.apply(bot.decide(sim, sim.turn));
        }
        return _worth(sim, me);
      },
    );
  }

  /// The chance [me] goes on to win, by feel: castles and cards in hand.
  static double _worth(Blitz g, int me) {
    if (g.isOver) return g.winner == me ? 1 : 0;
    if (g.isOut(me)) return 0;
    double strength(int p) {
      final n = g.castles[p].length;
      final up = g.faceUpCount(p);
      final reds = g.hands[p].where((c) => c.suit.isRed).length;
      final suited = max(reds, g.hands[p].length - reds);
      final aces = g.hands[p].where((c) => c.rank == 14).length;
      return pow(n - 0.12 * up + 0.12 * suited + 0.25 * aces + 0.4, 2.2).toDouble();
    }

    var sum = 0.0;
    for (final p in g.alive) {
      sum += strength(p);
    }
    return strength(me) / sum;
  }
}
