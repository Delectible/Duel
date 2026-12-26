import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/auto_skip.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/bank/ui/bank_screen.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/bs/ui/bs_screen.dart';
import 'package:duel/games/crazy_eights/ui/eights_controller.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/farkle/ui/farkle_controller.dart';
import 'package:duel/games/farkle/ui/farkle_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/hearts/ui/hearts_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel/games/sunk/ui/sunk_screen.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

Widget _wrap(Widget home, Account a) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

/// Auto Skip: a switch that stays on, in every game against bots.
void main() {
  tearDown(() => AutoSkip.on = false);

  test('the switch is kept on this device', () {
    final store = MemoryStore();
    Account(store: store).autoSkip = true;
    expect(Account(store: store).autoSkip, isTrue);
  });

  const d = Difficulty.normal;
  final screens = <String, Widget>{
    'bank': const BankScreen(bots: 2, difficulty: d),
    'bs': const BsScreen(bots: 2, difficulty: d),
    'eights': const EightsScreen(bots: 2, difficulty: d),
    'farkle': const FarkleScreen(bots: 2, difficulty: d),
    'row': const RowScreen(difficulty: d),
    'hearts': const HeartsScreen(bots: 3, difficulty: d),
    'liars': const LiarsScreen(bots: 2, difficulty: d),
    'mahjong': const MahjongScreen(difficulty: d),
    'spades': const SpadesScreen(bots: 3, difficulty: d),
    'sunk': const SunkScreen(bots: 2, difficulty: d),
  };
  for (final phone in ['small', 'small_land']) {
    for (final MapEntry(key: name, value: screen) in screens.entries) {
      testWidgets('$name on $phone: Auto Skip, then Stop Skipping, on the strip', (tester) async {
        usePhone(tester, phones[phone]!);
        final a = Account();
        await tester.pumpWidget(_wrap(screen, a));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byKey(const Key('auto skip')), findsOneWidget);
        // (An opening over the table goes first.)
        for (var i = 0; i < 200 && find.byKey(const Key('auto skip')).hitTestable().evaluate().isEmpty; i++) {
          if (find.text('Skip').hitTestable().evaluate().isNotEmpty) await tester.tap(find.text('Skip'));
          await tester.pump(const Duration(milliseconds: 200));
        }
        await shot(tester, 'skip_${name}_${phone}_off');
        await tester.tap(find.byKey(const Key('auto skip')));
        await tester.pump(const Duration(milliseconds: 100));
        expect(a.autoSkip, isTrue);
        expect(AutoSkip.on, isTrue);
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await shot(tester, 'skip_${name}_${phone}_on');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
      });
    }

    testWidgets('Poker on $phone: beside Skip, then in its place', (tester) async {
      usePhone(tester, phones[phone]!);
      final a = Account();
      await tester.pumpWidget(_wrap(const PokerScreen(bots: 5, difficulty: d, seed: 3), a));
      var shown = false;
      for (var i = 0; i < 400 && !shown; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        for (final k in ['fold', 'check']) {
          final f = find.byKey(Key(k)).hitTestable();
          if (f.evaluate().isNotEmpty) await tester.tap(f, warnIfMissed: false);
        }
        shown = find.byKey(const Key('hurry')).evaluate().isNotEmpty;
      }
      expect(shown, isTrue);
      expect(find.text('Auto Skip'), findsOneWidget);
      await shot(tester, 'skip_poker_${phone}_off');
      await tester.tap(find.byKey(const Key('auto skip')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('hurry')), findsNothing);
      expect(find.text('Stop Skipping'), findsOneWidget);
      await shot(tester, 'skip_poker_${phone}_on');
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Stop Skipping'), findsOneWidget, reason: 'always there to stop it');
      await shot(tester, 'skip_poker_${phone}_later');
      await tester.tap(find.byKey(const Key('auto skip')));
      expect(a.autoSkip, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });

    testWidgets('Blackjack on $phone: beside Skip, then in its place', (tester) async {
      usePhone(tester, phones[phone]!);
      final a = Account();
      await tester.pumpWidget(_wrap(BjScreen(table: bjTables.first, bots: 4, difficulty: d, seed: 2), a));
      for (var i = 0; i < 300 && find.byKey(const Key('hurry')).evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        final deal = find.byKey(const Key('deal')).hitTestable();
        if (deal.evaluate().isNotEmpty) await tester.tap(deal);
      }
      expect(find.text('Auto Skip'), findsOneWidget);
      await shot(tester, 'skip_bj_${phone}_off');
      await tester.tap(find.byKey(const Key('auto skip')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('hurry')), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('Stop')).evaluate().isNotEmpty ||
            find.text('Stop Skipping').evaluate().isNotEmpty,
        isTrue,
      );
      await shot(tester, 'skip_bj_${phone}_on');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });
  }

  /// How long the bots take between your turns (you play at once).
  Future<int> eights(WidgetTester tester) async {
    final c = EightsController(bots: 3, difficulty: d, rng: Random(4));
    var waited = 0;
    for (var i = 0; i < 1200 && c.phase != EightsPhase.over; i++) {
      if (c.phase == EightsPhase.pickSuit) {
        c.chooseSuit(c.pendingEight!.suit);
      } else if (c.yourTurn) {
        c.yourPlayable.isNotEmpty
            ? c.play(c.yourPlayable.first)
            : c.game.canDraw
            ? c.draw()
            : c.pass();
      }
      if (c.phase == EightsPhase.playing && !c.yourTurn) waited++;
      await tester.pump(const Duration(milliseconds: 50));
    }
    final turns = c.game.events.length;
    c.dispose();
    return waited * 1000 ~/ turns;
  }

  testWidgets('the bots really are quicker, and a bot’s dice land when its turn says so', (tester) async {
    final slow = await eights(tester);
    AutoSkip.on = true;
    final quick = await eights(tester);
    expect(quick, lessThan(slow ~/ 2), reason: '$quick against $slow');

    final f = FarkleController(bots: 2, difficulty: d, rng: Random(1));
    for (var i = 0; i < 200 && !(f.phase == FarklePhase.tumbling && !f.yours); i++) {
      if (f.canRoll && f.rollId == 0) f.roll();
      if (f.canPick) {
        f.pickBest();
        f.keepAndBank();
      }
      if (f.canBankNow) f.bankNow();
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (f.phase == FarklePhase.tumbling) {
      expect(f.diceMs, lessThan(600));
      await tester.pump(const Duration(milliseconds: 650));
      expect(f.phase, isNot(FarklePhase.tumbling));
    }
    f.dispose();
    await tester.pump(const Duration(seconds: 10));
  });
}
