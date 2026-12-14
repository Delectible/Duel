import 'dart:math';

import 'package:duel/games/spades/spades_notes.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/spades/spades.dart';
import 'package:duel_engine/spades/spades_bot.dart';
import 'package:flutter_test/flutter_test.dart';

TeamResult result(
  int team, {
  required int bid,
  required int tricks,
  List<(int, bool)> nils = const [],
  int penalty = 0,
}) => TeamResult(
  team: team,
  bid: bid,
  tricks: tricks,
  nils: nils,
  contractPoints: 0,
  bags: 0,
  bagPenalty: penalty,
  total: 0,
  score: 0,
);

void main() {
  test('traits: bids against tricks, nils, bags and sets, hand by hand', () {
    final g = Spades(players: 4, rng: Random(1));
    g.events
      ..clear()
      ..addAll([
        const BidMade(0, 3),
        const BidMade(1, 0),
        const BidMade(2, 4),
        const BidMade(3, 5),
        for (final p in [0, 0, 0, 0, 0, 2, 2, 2, 3, 3, 3, 3, 1]) TrickWon(p, const [], 1),
        HandScored([
          result(0, bid: 7, tricks: 8),
          result(1, bid: 5, tricks: 4, nils: [(1, false)]),
        ]),
        const BidMade(0, 0),
        const BidMade(1, 3),
        const BidMade(2, 6),
        const BidMade(3, 3),
        for (final p in [2, 2, 2, 2, 2, 2, 1, 1, 1, 3, 3, 3, 3]) TrickWon(p, const [], 1),
        HandScored([
          result(0, bid: 6, tricks: 6, nils: [(0, true)]),
          result(1, bid: 6, tricks: 7, penalty: -100),
        ]),
      ]);
    final t = spadesTraits(g);
    expect([t[0]['hands'], t[0]['bidHands'], t[0]['over'], t[0]['nils'], t[0]['nilsMade']], [2, 1, 2, 1, 1]);
    expect([t[1]['nils'], t[1]['nilsMade'], t[1]['exact']], [1, null, 1]);
    expect([t[2]['under'], t[2]['exact'], t[2]['made']], [1, 1, 2]);
    expect([t[3]['sets'], t[3]['bagHits'], t[3]['over']], [1, 1, 1]);
    final tips = const SpadesNotes().tips(t[0], players: 4, won: true).map((c) => c.title);
    expect(tips, containsAll(['Nil made', 'Mind the bags']));
    expect(
      const SpadesNotes().tips(t[1], players: 4, won: false).map((c) => c.title),
      contains('Nil needs low cards'),
    );
  });

  test('a whole game with bots: one hand per player per hand played', () {
    final rng = Random(7);
    final g = Spades(players: 2, target: 150, rng: rng);
    final bots = [for (var p = 0; p < 2; p++) SpadesBot(difficulty: Difficulty.normal, rng: rng)];
    while (!g.isOver) {
      final p = g.turn;
      switch (g.phase) {
        case SpadesPhase.draw:
          g.draw(p, keep: bots[p].keep(g, p, g.offered!));
        case SpadesPhase.bid:
          g.bid(p, bots[p].bid(g, p));
        case SpadesPhase.play:
          g.play(p, bots[p].play(g, p));
        case SpadesPhase.handOver:
          g.nextHand();
        case SpadesPhase.gameOver:
          break;
      }
    }
    final t = spadesTraits(g);
    for (final p in t) {
      expect(p['hands'], g.handNumber);
      expect((p['bidHands'] ?? 0) + (p['nils'] ?? 0), g.handNumber);
    }
    expect(t[g.winner!]['wins'], 1);
  });
}
