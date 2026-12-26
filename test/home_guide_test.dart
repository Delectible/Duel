import 'package:duel/core/help/home_guide.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/tabletop/tools/card_dealer.dart';
import 'package:duel/features/tabletop/tools/chip_bank.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// Scrolls the steps down to the Next / Done button.
Future<void> toNext(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const Key('home next')),
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

void main() {
  test('every game has a play-at-home guide: what you need, setup, gameplay, winning', () {
    for (final g in games) {
      final h = g.atHome;
      expect(h.needs, isNotEmpty, reason: g.name);
      // Says how many players.
      expect(h.needs.any((n) => n.$2.contains('player')), isTrue, reason: g.name);
      for (final part in h.parts) {
        expect(part, isNotEmpty, reason: g.name);
      }
      // Handy helpers: the Table Helper tools it uses, each once.
      expect(h.helpers, isNotEmpty, reason: g.name);
      expect(h.helpers.toSet(), hasLength(h.helpers.length), reason: g.name);
    }
    expect(games.firstWhere((g) => g.id == 'holdem').atHome.helpers, [HomeHelper.cards, HomeHelper.chips]);
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('Handy helpers open the tools ($phone)', (tester) async {
      usePhone(tester, size);
      await tester.pumpWidget(DuelApp(setup: PlaySetup()..botCount = 1));
      await tester.pumpAndSettle();
      final holdem = games.firstWhere((g) => g.id == 'holdem');
      Navigator.of(tester.element(find.byType(HomeScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => HomeGuideScreen(name: holdem.name, color: holdem.color, guide: holdem.atHome),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Handy helpers'), findsOneWidget);
      expect(find.byKey(const Key('helper cards')), findsOneWidget);
      expect(find.byKey(const Key('helper chips')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('handy helpers')));
      await tester.pumpAndSettle();
      await shot(tester, 'at_home_helpers_$phone');
      await tester.tap(find.byKey(const Key('helper chips')));
      await tester.pumpAndSettle();
      expect(find.byType(ChipBank), findsOneWidget);
      Navigator.of(tester.element(find.byType(ChipBank))).pop();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('helper cards')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('helper cards')));
      await tester.pumpAndSettle();
      expect(find.byType(CardDealer), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final game in games) {
      testWidgets('${game.name}: Play at home on $phone', (tester) async {
        usePhone(tester, size);
        await tester.pumpWidget(DuelApp(setup: PlaySetup()..botCount = 1));
        await openFromHome(tester, game.id, game.name);
        // Blackjack's floor: the corner is further down one of its lists.
        final home = find.byKey(const Key('play at home')).hitTestable();
        final lists = find.descendant(
          of: find.byKey(const Key('bj lobby')),
          matching: find.byType(Scrollable),
        );
        for (var i = 0; i < lists.evaluate().length && home.evaluate().isEmpty; i++) {
          for (var k = 0; k < 15 && home.evaluate().isEmpty; k++) {
            await tester.drag(lists.at(i), const Offset(0, -250), warnIfMissed: false);
            await tester.pumpAndSettle();
          }
        }
        if (home.evaluate().isEmpty) await reveal(tester, find.byKey(const Key('play at home')));
        await tester.tap(find.byKey(const Key('play at home')));
        await tester.pumpAndSettle();
        // Bank! asks first: the dice-and-scores helper or the rules.
        if (game.companion != null) {
          await shot(tester, 'at_home_choice_$phone');
          await tester.tap(find.byKey(const Key('home rules')));
          await tester.pumpAndSettle();
        }
        expect(find.text('What you need'), findsOneWidget);
        expect(find.text(game.atHome.setup.first), findsOneWidget);
        if (game.id == 'holdem') await shot(tester, 'at_home_setup_$phone');
        // Next walks through Gameplay and Winning, then Done goes back.
        for (final part in [game.atHome.play, game.atHome.win]) {
          await toNext(tester);
          await tester.tap(find.byKey(const Key('home next')));
          await tester.pumpAndSettle();
          expect(find.text(part.first), findsOneWidget);
        }
        if (game.id == 'gofish') await shot(tester, 'at_home_win_$phone');
        await toNext(tester);
        await tester.tap(find.byKey(const Key('home next')));
        await tester.pumpAndSettle();
        expect(find.text('Play at home'), findsOneWidget); // the preview's button
        expect(find.text('What you need'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
