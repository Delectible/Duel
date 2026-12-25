import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/hand_eval.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/sit_and_go.dart';
import 'package:flutter_test/flutter_test.dart';

/// Five-card draw: the hand itself (two rounds, a swap between them), and
/// the bots at it.
void main() {
  PokerHand hand(int n, {String top = '', int stack = 1000, int seed = 1, List<int>? stacks}) => PokerHand(
    players: [for (var i = 0; i < n; i++) HandPlayer(seat: i, stack: stacks?[i] ?? stack)],
    button: 0,
    smallBlind: 10,
    bigBlind: 20,
    rng: Random(seed),
    deck: top.isEmpty ? null : Deck.stacked(PlayingCard.parseAll(top)),
    variant: PokerVariant.draw,
  );

  void checkRound(PokerHand h) {
    while (h.toAct != null && !h.drawing) {
      h.apply(h.legalMoves().canCheck ? const Move.check() : const Move.call());
    }
  }

  test('five each, a round, a swap in turn, a round, and a showdown', () {
    // Dealt from the button's left: player 1, 2, 0 …
    final h = hand(3, top: 'As 2c Kd Ah 3c Kh 7d 4d Qs 8c 5h 9s 2h 9d 4c Ac Ad Kc Ks 2d');
    expect(h.players.every((p) => p.hole.length == 5), isTrue);
    expect([for (final c in h.players[1].hole) '$c'], ['As', 'Ah', '7d', '8c', '2h']);
    checkRound(h);
    expect(h.toAct, isNull);
    h.nextStreet();
    expect((h.drawing, h.toAct, h.street), (true, 1, Street.preflop));
    expect(h.legalMoves().swap, isTrue);
    expect(() => h.apply(const Move.raiseTo(50)), throwsArgumentError);
    expect(() => h.apply(const Move.fold()), throwsArgumentError);
    // Player 1 keeps the aces: the new cards land in the same places.
    h.apply(Move.swapAt([2, 3, 4]));
    expect([for (final c in h.players[1].hole) '$c'], ['As', 'Ah', 'Ac', 'Ad', 'Kc']);
    expect((h.players[1].swapped, h.players[1].lastAction!.label), (3, ActionLabel.swap));
    expect((h.drawing, h.toAct), (true, 2));
    h.apply(const Move.check()); // keeps them all
    expect(h.players[2].swapped, 0);
    h.apply(const Move.swap(1 << 4));
    expect((h.drawing, h.street, h.toAct), (false, Street.river, 1));
    checkRound(h);
    h.nextStreet();
    expect(h.result!.shown[1]!.category, HandCategory.quads);
    expect(h.result!.winnings, {1: 60});
    expect(h.board, isEmpty);
  });

  test('all in before the swap: everyone still swaps, nobody bets', () {
    final h = hand(2);
    h.apply(const Move.raiseTo(1000));
    h.apply(const Move.call());
    expect(h.isAllInRunout, isFalse, reason: 'the cards stay down: there is a swap to come');
    h.nextStreet();
    expect(h.drawing, isTrue);
    h.apply(const Move.swap(31));
    h.apply(const Move.swap(3));
    expect((h.drawing, h.toAct), (false, null));
    h.nextStreet();
    expect(h.result!.showdown, isTrue);
    expect(h.muckable, isEmpty, reason: 'all in: the cards go up');
  });

  test('six players swapping all five: the thrown cards come back round', () {
    for (var seed = 0; seed < 200; seed++) {
      final h = hand(6, seed: seed);
      checkRound(h);
      h.nextStreet();
      while (h.drawing) {
        final i = h.toAct!;
        final had = [...h.players[i].hole];
        h.apply(const Move.swap(31));
        expect(h.players[i].hole.toSet().intersection(had.toSet()), isEmpty, reason: 'never your own back');
      }
      final all = [for (final p in h.players) ...p.hole];
      expect(all.toSet(), hasLength(30), reason: 'no card twice');
    }
  });

  test('what to keep', () {
    String kept(String s) {
      final h = PlayingCard.parseAll(s);
      final m = bestSwap(h);
      return [
        for (var k = 0; k < 5; k++)
          if (m & (1 << k) == 0) '${h[k]}',
      ].join(' ');
    }

    expect(kept('As Kd 7c 7h 2s'), '7c 7h');
    expect(kept('As Ad 7c 7h 2s'), 'As Ad 7c 7h');
    expect(kept('7s Ad 7c 7h 2s'), '7s 7c 7h');
    expect(kept('5s 6d 7c 8h 9s'), '5s 6d 7c 8h 9s');
    expect(kept('5s 6d 7c 8h Ks'), '5s 6d 7c 8h');
    expect(kept('2s 6s 9s Ks Kd'), 'Ks Kd');
    expect(kept('2s 6s 9s Ks 6d'), '2s 6s 9s Ks');
    expect(kept('As Td 7c 5h 2s'), 'As');
    expect(kept('Ts 8d 7c 5h 2s'), '');
  });

  test('drawRank: the best hands first, and about right for a share of all hands', () {
    final rng = Random(3);
    var in20 = 0, in50 = 0;
    for (var k = 0; k < 6000; k++) {
      final d = Deck.shuffled(rng);
      final r = drawRank([for (var i = 0; i < 5; i++) d.draw()]);
      if (r <= 0.2) in20++;
      if (r <= 0.5) in50++;
    }
    expect(in20 / 6000, closeTo(0.2, 0.03));
    expect(in50 / 6000, closeTo(0.55, 0.05), reason: 'the draws come on top');
  });

  test('a bot reads the swap: one pair looks worse against someone who stood pat', () {
    final aces = PlayingCard.parseAll('As Ad 7c 5h 2s');
    double eq(int? n) =>
        drawEquity(aces, [DrawRead(swapped: n)], done: true, rng: Random(2), simulations: 4000).eq;
    expect(eq(0), lessThan(0.2));
    expect(eq(3), inInclusiveRange(0.6, 0.85));
    expect(eq(5), greaterThan(0.8));
    expect(eq(2), lessThan(eq(3)));
    // … and yours before the swap.
    final before = drawEquity(aces, [const DrawRead()], done: false, rng: Random(2), simulations: 4000).eq;
    expect(before, inInclusiveRange(0.7, 0.9));
  });

  for (final (players, runs) in const [(2, 14), (4, 8), (6, 6)]) {
    test('bots play whole Sit & Gos, $players at the table: every chip accounted for', () {
      final rng = Random(players);
      for (var t = 0; t < runs; t++) {
        final g = SitAndGo(
          names: List.filled(players, ''),
          config: SitAndGoConfig.forPlayers(players),
          rng: rng,
          variant: PokerVariant.draw,
        );
        final total = g.players.fold(0, (s, p) => s + p.stack);
        final bots = [
          for (var i = 0; i < players; i++)
            PokerBot(
              style: BotStyle.values[(t * players + i) % 13],
              difficulty: Difficulty.values[t % 3],
              rng: rng,
            ),
        ];
        final reads = TableReads(players);
        while (!g.isOver && g.handsPlayed < 400) {
          final h = g.startHand();
          reads.startHand(h, g.handSeats);
          while (h.result == null) {
            if (h.toAct == null) {
              h.nextStreet();
              continue;
            }
            final m = bots[g.handSeats[h.toAct!]].decide(h, reads: reads, seats: g.handSeats);
            reads.observe(h, g.handSeats, m);
            h.apply(m);
          }
          reads.endHand(h, g.handSeats, number: g.handsPlayed);
          g.finishHand();
          expect(g.players.fold(0, (s, p) => s + p.stack), total);
        }
        expect(g.isOver, isTrue);
      }
    });
  }
}
