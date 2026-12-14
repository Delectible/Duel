import 'dart:math';

import '../cards.dart';
import '../difficulty.dart';
import 'spades.dart';
import 'spades_bot.dart';

/// Hard's bidding: deal the cards it can't see at random (only from what
/// it knows: its own hand and, two-handed, the cards it threw away) and
/// play the hand out quickly with Normal bots a few times, counting the
/// tricks it takes. Then bid what scores best on average. It never looks
/// at anyone else's cards.
class SpadesBidSim {
  SpadesBidSim({required this.rng, this.samples = 12});

  final Random rng;
  final int samples;

  /// A bid for [me] (1..13; Nil is decided elsewhere), [dead] = cards
  /// known to be out of play.
  int bid(Spades g, int me, Set<PlayingCard> dead) {
    final mine = g.hands[me];
    final partner = g.partner(me);
    final known = {...mine, ...dead};
    final unseen = PlayingCard.fullDeck.where((c) => !known.contains(c)).toList();
    final tricks = <int>[];
    for (var s = 0; s < samples; s++) {
      final hands = _deal(g, me, unseen);
      final sim = Spades(players: g.players, target: 1 << 20, rng: rng, dealer: g.dealer);
      sim.hands = hands;
      sim.bids = [
        for (var p = 0; p < g.players; p++)
          p == me ? 1 : (g.bids[p] ?? SpadesBot.suggest(hands[p], g.players)),
      ];
      sim.phase = SpadesPhase.play;
      sim.leader = sim.turn = (g.dealer + 1) % g.players;
      final bots = [for (var p = 0; p < g.players; p++) SpadesBot(difficulty: Difficulty.normal, rng: rng)];
      while (sim.phase == SpadesPhase.play) {
        sim.play(sim.turn, bots[sim.turn].play(sim, sim.turn));
      }
      tricks.add(sim.tricksWon[me]);
    }
    if (partner != null) {
      // With a partner: a little under what it expects to take (each of
      // the two shading their bid keeps the team's contract safe).
      final mean = tricks.fold(0, (a, t) => a + t) / tricks.length;
      return (mean - 0.6).round().clamp(1, 13);
    }
    // Two-handed: the bid that scores best on average.
    final bags = g.bagCount[g.team(me)];
    var best = 1;
    var bestValue = double.negativeInfinity;
    for (var b = 1; b <= 13; b++) {
      var value = 0.0;
      for (final got in tricks) {
        if (got >= b) {
          final extra = got - b;
          // Bags cost a tenth of 100 each, more as the count nears 10.
          value += 10 * b + extra - extra * (bags >= 6 ? 12 : 7);
        } else {
          value -= 10 * b;
        }
      }
      if (value > bestValue) {
        bestValue = value;
        best = b;
      }
    }
    return best;
  }

  /// Everyone else's hand, guessed. Two-handed, the other player kept the
  /// cards worth keeping more often (spades, high cards).
  List<List<PlayingCard>> _deal(Spades g, int me, List<PlayingCard> unseen) {
    final hands = [for (var p = 0; p < g.players; p++) <PlayingCard>[]];
    hands[me] = [...g.hands[me]];
    if (g.players == 2) {
      double weight(PlayingCard c) => (c.suit == Suit.spades && c.rank >= 8) || c.rank >= 12 ? 3 : 1;
      final keyed = [for (final c in unseen) (pow(rng.nextDouble(), 1 / weight(c)).toDouble(), c)]
        ..sort((a, b) => b.$1.compareTo(a.$1));
      hands[1 - me] = [for (final k in keyed.take(13)) k.$2];
      return hands;
    }
    final pool = [...unseen]..shuffle(rng);
    var i = 0;
    for (var p = 0; p < g.players; p++) {
      if (p == me) continue;
      hands[p] = pool.sublist(i, i + 13);
      i += 13;
    }
    return hands;
  }
}
