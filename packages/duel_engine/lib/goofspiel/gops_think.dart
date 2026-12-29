import 'dart:math';
import 'dart:typed_data';

import '../difficulty.dart';
import '../study.dart';
import '../thought.dart';
import 'goofspiel.dart';
import 'gops_bot.dart';
import 'gops_study.dart';

/// Extra Hard's Goofspiel: puts itself in the others' seats (what a good
/// player would bid there, and how each has bid so far), and plays each of
/// its own bids on to the last prize against that, again and again.
abstract final class GopsThink {
  static int budget = 6000;

  /// ([study]: what's known of how seat [studied] bids, from before.)
  static Thought<int> think(Goofspiel g, int me, Random rng, {StudyNotes? study, int studied = 0}) {
    final hand = g.hands[me].toList()..sort();
    if (hand.length == 1) return Settled(hand.single);
    final n = g.players;
    final hands = [for (var p = 0; p < n; p++) g.hands[p].toList()..sort()];
    final mixes = [for (var p = 0; p < n; p++) p == me ? const <double>[] : guess(g, p, hands[p], rng)];
    final unseen = g.unseen, pot = g.potWorth;
    if (study != null && studied != me) {
      mixes[studied] = GopsStudy.mix(
        study,
        hands[studied],
        GopsStudy.place(unseen, pot),
        mixes[studied],
        opening: g.history.isEmpty,
      );
    }
    return Playouts<(List<int>, List<int>), int>(
      moves: hand,
      budget: budget,
      deal: () => (
        [...unseen]..shuffle(rng),
        [
          for (var p = 0; p < n; p++)
            if (p == me) 0 else _pick(hands[p], mixes[p], rng),
        ],
      ),
      play: (world, card) {
        final (prizes, bids) = world;
        return _play(
          g,
          me,
          hands,
          prizes,
          pot,
          [for (var p = 0; p < n; p++) p == me ? card : bids[p]],
          rng,
          study,
          studied,
        );
      },
    );
  }

  /// What seat [p] may bid: partly what a sharp player would, partly the plain
  /// way (the prize's place among those left, give or take), as people do.
  static List<double> guess(Goofspiel g, int p, List<int> hand, Random rng) {
    final sharp = GopsBot(me: p, difficulty: Difficulty.hard, rng: rng).mix(g);
    if (hand.length < 2) return sharp;
    final q = GopsStudy.place(g.unseen, g.potWorth);
    final w = [for (var i = 0; i < hand.length; i++) exp(-pow((i / (hand.length - 1) - q) / 0.22, 2) / 2)];
    final sum = w.reduce((a, b) => a + b);
    return [for (var i = 0; i < hand.length; i++) (1 - plain) * sharp[i] + plain * w[i] / sum];
  }

  static const plain = 0.6;

  static int _pick(List<int> hand, List<double> mix, Random rng) {
    // Now and then something else: nobody's that easy to read.
    if (rng.nextDouble() < 0.12) return hand[rng.nextInt(hand.length)];
    var r = rng.nextDouble();
    for (var i = 0; i < hand.length; i++) {
      r -= mix[i];
      if (r <= 0) return hand[i];
    }
    return hand.last;
  }

  static double _play(
    Goofspiel g,
    int me,
    List<List<int>> start,
    List<int> prizes,
    int pot,
    List<int> bids,
    Random rng,
    StudyNotes? study,
    int studied,
  ) {
    final n = g.players;
    final scores = Int32List.fromList(g.scores);
    final hands = [
      for (var p = 0; p < n; p++) [...start[p]],
    ];
    var at = 0;
    for (;;) {
      var top = 0, who = -1;
      for (var p = 0; p < n; p++) {
        hands[p].remove(bids[p]);
        if (bids[p] > top) {
          top = bids[p];
          who = p;
        } else if (bids[p] == top) {
          who = -1;
        }
      }
      if (who >= 0) {
        scores[who] += pot;
        pot = 0;
      }
      if (at == prizes.length) break;
      pot += prizes[at++];
      // Everyone bids the prize's place among what's left, give or take.
      var under = 0;
      for (var i = at; i < prizes.length; i++) {
        if (prizes[i] < pot) under++;
      }
      final q = at == prizes.length ? 1.0 : under / (prizes.length - at);
      for (var p = 0; p < n; p++) {
        final h = hands[p];
        final known = study != null && p == studied && p != me ? GopsStudy.draw(study, q, rng) : null;
        final f = known ?? (q + (rng.nextDouble() + rng.nextDouble() - 1) * 0.35).clamp(0.0, 1.0);
        bids[p] = h[(f * (h.length - 1)).round()];
      }
    }
    var best = -1, second = -1;
    for (var p = 0; p < n; p++) {
      if (p != me) second = max(second, scores[p]);
      best = max(best, scores[p]);
    }
    final share = scores[me] < best ? 0.0 : (second == best ? 0.5 : 1.0);
    return share + 0.004 * (scores[me] - second).clamp(-30, 30);
  }
}
