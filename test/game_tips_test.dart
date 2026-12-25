import 'package:duel/core/account/account.dart';
import 'package:duel/core/help/first_tips.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel/games/goofspiel/ui/gops_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/hearts/ui/hearts_screen.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// The tips of a first game (Hold'em, Spades, Hearts, Liar's Dice, Goofspiel,
/// Mahjong; the other three are in first_game_test.dart).
Widget _wrap(Widget home, Account a) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

void main() {
  final screens = <String, Widget>{
    'holdem': const PokerScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2),
    'spades': const SpadesScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2),
    'hearts': const HeartsScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2),
    'liars': const LiarsScreen(bots: 3, pace: 0.2, seed: 2),
    'gops': const GopsScreen(bots: 2, difficulty: Difficulty.normal, pace: 0.2, seed: 2),
    'mahjong': const MahjongScreen(difficulty: Difficulty.normal, pace: 0.2, seed: 2),
  };

  Future<void> run(WidgetTester tester, int ms) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Past Mahjong's opening cards.
  Future<void> pastIntro(WidgetTester tester) async {
    for (final key in ['intro skip', 'intro ok']) {
      final f = find.byKey(Key(key));
      if (f.evaluate().isNotEmpty) {
        await tester.tap(f);
        await run(tester, 500);
        return;
      }
    }
    if (find.text('Skip').evaluate().isNotEmpty) {
      await tester.tap(find.text('Skip'));
      await run(tester, 500);
    }
  }

  Future<bool> untilTip(WidgetTester tester) async {
    for (var i = 0; i < 300; i++) {
      if (find.byKey(const Key('first tip')).evaluate().isNotEmpty) return true;
      if (i % 20 == 19) await pastIntro(tester);
      await tester.pump(const Duration(milliseconds: 50));
    }
    return false;
  }

  for (final MapEntry(key: id, value: screen) in screens.entries) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('$id, $phone: a tip in the first game, whole, and only once', (tester) async {
        usePhone(tester, size);
        final account = Account();
        await tester.pumpWidget(_wrap(screen, account));
        expect(await untilTip(tester), isTrue);
        await run(tester, 600);
        await shot(tester, 'tip_${id}_$phone');
        final tips = tester.widget<FirstTips>(find.byType(FirstTips));
        // Kept under the game's own name: "played it before" is asked by it.
        expect(tips.game, id);
        expect(games.any((g) => g.id == tips.game), isTrue);
        expect(tips.tips.length, inInclusiveRange(3, 4));
        final tip = find.byKey(const Key('first tip'));
        final shown = tips.tips.where(
          (t) => find.descendant(of: tip, matching: find.text(t.text)).evaluate().isNotEmpty,
        );
        expect(shown, hasLength(1));
        expect(account.sawTip('first.$id.${shown.single.id}'), isTrue);
        // Read in a glance.
        for (final t in tips.tips) {
          expect(t.text.length, lessThanOrEqualTo(80), reason: t.text);
        }
        // On the screen, all of it.
        final box = tester.getRect(tip);
        expect((Offset.zero & size).contains(box.topLeft), isTrue);
        expect((Offset.zero & size).contains(box.bottomRight), isTrue);
        expect(tester.takeException(), isNull);
        final first = shown.single.text;
        await tester.pumpWidget(const SizedBox());

        // Again, having seen it: not that one.
        await tester.pumpWidget(_wrap(screen, account));
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (i % 20 == 19) await pastIntro(tester);
          expect(find.descendant(of: tip, matching: find.text(first)), findsNothing);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
