import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'poker_screen_test.dart' show settleButtons, shuffleAndDeal, yourTurn;

/// The Kitchen Table's house rule: no blinds; everyone's dealt in free and
/// puts in 5 before the flop to play the hand (or raises, or folds).
void main() {
  PokerHand kitchen(List<int> stacks, {int button = 0}) => PokerHand(
    players: [for (var i = 0; i < stacks.length; i++) HandPlayer(seat: i, stack: stacks[i])],
    button: button,
    smallBlind: 5,
    bigBlind: 5,
    toPlay: 5,
    rng: Random(1),
  );

  test('nobody posts; everyone faces 5, starting left of the button; the button speaks last', () {
    final h = kitchen([500, 500, 500, 500], button: 1);
    expect(h.pot, 0);
    expect(h.players.every((p) => p.bet == 0 && p.lastAction == null), isTrue);
    expect(h.toAct, 2);
    final legal = h.legalMoves();
    expect(legal.canCheck, isFalse);
    expect(legal.callAmount, 5);
    expect(legal.minRaiseTo, 10);
    expect(legal.isBet, isFalse);
    h.apply(const Move.call());
    expect(h.players[2].stack, 495);
    h.apply(const Move.fold());
    h.apply(const Move.raiseTo(20));
    expect(h.toAct, 1, reason: 'the button acts last');
    h.apply(const Move.call());
    expect(h.toAct, 2, reason: 'back to the first caller, facing the raise');
    h.apply(const Move.call());
    expect(h.toAct, isNull);
    h.nextStreet();
    expect(h.board, hasLength(3));
    expect(h.toAct, 2, reason: 'after the flop, the first left of the button still in');
    expect(h.legalMoves().canCheck, isTrue);
    expect(h.legalMoves().minRaiseTo, 5);
  });

  test('the lone stayer takes their 5 back', () {
    final h = kitchen([500, 500, 500]);
    h.apply(const Move.call()); // 1 plays
    h.apply(const Move.fold()); // 2
    h.apply(const Move.fold()); // the button
    final r = h.result!;
    expect(r.showdown, isFalse);
    expect(r.winnings, {1: 5});
    expect([for (final p in h.players) p.stack], [500, 500, 500]);
  });

  test('everyone folds to the button before it pays: an empty pot, nothing lost', () {
    final h = kitchen([500, 500, 500]);
    h.apply(const Move.fold());
    h.apply(const Move.fold());
    final r = h.result!;
    expect(r.pots.single.amount, 0);
    expect(r.pots.single.winners, [0]);
    expect([for (final p in h.players) p.stack], [500, 500, 500]);
  });

  test('heads-up: the player left of the button first, the button last', () {
    final h = kitchen([500, 500], button: 0);
    expect(h.toAct, 1);
    h.apply(const Move.call());
    expect(h.toAct, 0);
    expect(h.legalMoves().canCheck, isFalse, reason: 'the button pays to play too');
  });

  test('short of 5: playing is all in', () {
    final h = kitchen([500, 3, 500]);
    h.apply(const Move.call());
    expect(h.players[1].allIn, isTrue);
    expect(h.players[1].bet, 3);
  });

  test('the Kitchen Table deals with no blinds; the other tables keep theirs', () {
    final g = CashGame(stake: CashStake.kitchen, rng: Random(2), button: 0);
    for (var i = 0; i < 4; i++) {
      g.sit(i, 'p$i', 800);
    }
    final h = g.startHand();
    expect(h.toPlay, 5);
    expect(h.pot, 0);
    expect(CashStake.kitchen.minBuyIn, 500, reason: 'the buy-ins stay as they were');
    expect(CashStake.kitchen.maxBuyIn, 1000);
    final b = CashGame(stake: CashStake.backRoom, rng: Random(2), button: 0);
    for (var i = 0; i < 4; i++) {
      b.sit(i, 'p$i', 4000);
    }
    expect(b.startHand().pot, 75);
    expect(CashStake.kitchen.rulesSince, lessThanOrEqualTo(cashRules));
    expect(CashStake.backRoom.rulesSince, 0);
  });

  for (final d in Difficulty.values) {
    test('${d.label} bots play it like a kitchen game: most hands see a flop, raises now and then', () {
      final rng = Random(5);
      final g = CashGame(stake: CashStake.kitchen, rng: rng, button: 0);
      final styles = [
        for (var i = 0; i < 6; i++) BotStyle.values[(i * 5 + d.index) % BotStyle.values.length],
      ];
      for (var i = 0; i < 6; i++) {
        g.sit(i, 'b$i', 800);
      }
      final reads = TableReads(6);
      const hands = 150;
      var flops = 0, staying = 0, raised = 0;
      for (var n = 0; n < hands; n++) {
        for (final p in g.players) {
          if (p.stack < 200) p.stack = 800;
        }
        final h = g.startHand();
        reads.startHand(h, g.handSeats);
        var sawRaise = false;
        while (h.result == null) {
          if (h.toAct == null) {
            if (h.street == Street.preflop) {
              flops++;
              staying += h.players.where((p) => !p.folded).length;
            }
            h.nextStreet();
            continue;
          }
          final i = h.toAct!;
          final m = PokerBot(
            style: styles[g.handSeats[i]],
            difficulty: d,
            rng: rng,
          ).decide(h, reads: reads, seats: g.handSeats);
          if (h.street == Street.preflop && m.kind == MoveKind.raise) sawRaise = true;
          reads.observe(h, g.handSeats, m);
          h.apply(m);
        }
        if (sawRaise) raised++;
        reads.endHand(h, g.handSeats, number: n);
        g.finishHand();
      }
      expect(flops / hands, greaterThan(0.45), reason: 'a cheap flop: people stay in');
      expect(staying / max(1, flops), greaterThan(2.2), reason: 'several players see a flop');
      expect(raised / hands, inInclusiveRange(0.2, 0.75), reason: 'raises happen, but not every hand');
    });
  }

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: at the Kitchen Table you play for 5, no blinds', (tester) async {
      usePhone(tester, size);
      final account = Account()
        ..cashIn(0)
        ..bonus('test', 2000);
      await tester.pumpWidget(
        AccountScope(
          account: account,
          child: PlaySetupScope(
            setup: PlaySetup(),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: Toon.theme(),
              home: const CashLobbyScreen(pace: 0.05),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('No blinds · 5 to play'), findsOneWidget);
      await tester.tap(find.byKey(const Key('table kitchen')));
      await tester.pumpAndSettle();
      await pickSeat(tester);
      expect(find.textContaining('No blinds · 5 to play'), findsWidgets);
      await shot(tester, 'kitchen_buy_in_$phone');
      await tester.tap(find.byKey(const Key('buy in go')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(CashScreen), findsOneWidget);
      var played = false, banner = false;
      for (var i = 0; i < 600 && !played; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('No blinds: 5 to play').evaluate().isNotEmpty) banner = true;
        if (await shuffleAndDeal(tester)) continue;
        if (!yourTurn()) continue;
        await settleButtons(tester);
        if (find.text('Play 5').evaluate().isNotEmpty) {
          await shot(tester, 'kitchen_your_turn_$phone');
          await tester.tap(find.byKey(const Key('call')));
          played = true;
        } else {
          // Facing a raise: let this one go.
          await tester.tap(find.byKey(const Key('fold')));
        }
      }
      expect(banner, isTrue, reason: 'the house rule is said as you sit down');
      expect(played, isTrue);
      expect(find.text('5 to play'), findsOneWidget, reason: 'the top bar says it');
      await tester.pump(const Duration(milliseconds: 300));
      await shot(tester, 'kitchen_played_$phone');
      await tester.tap(find.byKey(const Key('leave')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const Key('cash out')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  }
}
