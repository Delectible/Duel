// Five-card draw at the table: your five cards, the swap, showdown; both
// ways round, two to six players.
import 'package:duel/core/account/account.dart';
import 'package:duel/core/cards/card_view.dart';
import 'package:duel/core/session/bot_game_save.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'poker_screen_test.dart' show settleButtons, shuffleAndDeal, yourTurn;

Widget _app(int bots, {int? seed}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: Toon.theme(),
  home: PokerScreen(
    bots: bots,
    difficulty: Difficulty.easy,
    pace: 0.05,
    seed: seed ?? bots,
    variant: PokerVariant.draw,
  ),
);

bool _swapping() => find.byKey(const Key('keep all')).evaluate().isNotEmpty;

/// Calls (and keeps, or swaps the first two) until [done].
Future<void> _until(WidgetTester tester, bool Function() done, {bool swap = true, String? shotAs}) async {
  for (var i = 0; i < 20000 && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (done()) return;
    if (await shuffleAndDeal(tester)) continue;
    if (_swapping()) {
      await settleButtons(tester);
      if (swap) {
        await tester.tap(find.byKey(const Key('swap card 0')));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(find.byKey(const Key('swap card 1')));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Swap 2'), findsOneWidget);
        await tester.tap(find.byKey(const Key('swap')));
        await tester.pump(const Duration(milliseconds: 260));
        if (shotAs != null) await shot(tester, shotAs);
      } else {
        await tester.tap(find.byKey(const Key('keep all')));
      }
      await tester.pump();
    } else if (yourTurn()) {
      await settleButtons(tester);
      await tester.tap(find.byKey(const Key('call')));
    }
  }
  expect(done(), isTrue);
}

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final bots in [1, 3, 5]) {
      testWidgets('$phone, ${bots + 1} players: a hand of five-card draw', (tester) async {
        usePhone(tester, size);
        await tester.pumpWidget(_app(bots));
        await _until(tester, yourTurn);
        await settleButtons(tester);
        await shot(tester, 'draw_first_${phone}_$bots');
        final table = tester.getRect(find.byType(TableView));
        for (var k = 0; k < 5; k++) {
          final r = tester.getRect(find.byKey(Key('swap card $k')));
          expect(r.left, greaterThanOrEqualTo(table.left - 1));
          expect(r.right, lessThanOrEqualTo(table.right + 1));
          expect(r.bottom, lessThanOrEqualTo(table.bottom + 1));
        }
        await _until(tester, _swapping);
        await settleButtons(tester);
        expect(find.byKey(const Key('swap hint')), findsOneWidget);
        await tester.tap(find.byKey(const Key('swap card 1')));
        await tester.tap(find.byKey(const Key('swap card 4')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Swap'), findsNWidgets(2));
        await shot(tester, 'draw_swap_${phone}_$bots');
        await tester.tap(find.byKey(const Key('swap card 1')));
        await tester.tap(find.byKey(const Key('swap card 4')));
        await tester.pump(const Duration(milliseconds: 300));
        final before = [
          for (var k = 0; k < 5; k++)
            tester
                .widget<CardView>(
                  find.descendant(of: find.byKey(Key('swap card $k')), matching: find.byType(CardView)).first,
                )
                .card,
        ];
        expect(before.toSet().length, 5);
        await _until(
          tester,
          () => find.byKey(const Key('next hand')).evaluate().isNotEmpty,
          shotAs: 'draw_fly_${phone}_$bots',
        );
        await tester.pump(const Duration(milliseconds: 1500));
        await shot(tester, 'draw_show_${phone}_$bots');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }

  testWidgets('keeping every card: the hand carries on with the same five', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(_app(2));
    List<Object?> yours() => [
      for (var k = 0; k < 5; k++)
        tester
            .widget<CardView>(
              find.descendant(of: find.byKey(Key('swap card $k')), matching: find.byType(CardView)).first,
            )
            .card,
    ];
    await _until(tester, _swapping);
    await settleButtons(tester);
    await tester.pump(const Duration(seconds: 1));
    final before = yours();
    await tester.tap(find.byKey(const Key('keep all')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(_swapping(), isFalse);
    expect(yours(), before);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a five-card game is saved as one and picks up as one', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account();
    BotGameSlot slot([Map<String, Object?>? resume]) => BotGameSlot(
      account: account,
      game: 'holdem',
      bots: 2,
      difficulty: Difficulty.easy,
      choice: 1,
      resume: resume,
    );
    Widget app(BotGameSlot s, PokerVariant v) => AccountScope(
      account: account,
      child: MaterialApp(
        theme: Toon.theme(),
        home: BotGameScope(
          slot: s,
          child: PokerScreen(bots: 2, difficulty: Difficulty.easy, pace: 0.05, seed: 2, variant: v),
        ),
      ),
    );
    await tester.pumpWidget(app(slot(), PokerVariant.draw));
    await tester.pump();
    final save = account.botGame!;
    expect(((save['data']! as Map)['table']! as Map)['game'], 'draw');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    // (Whatever it's opened as, the save knows.)
    await tester.pumpWidget(app(slot((save['data']! as Map).cast<String, Object?>()), PokerVariant.holdem));
    await tester.pump();
    expect(find.text('Five-card draw'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
