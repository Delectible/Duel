import 'package:duel/core/account/account.dart';
import 'package:duel/core/recap/mastery_view.dart';
import 'package:duel/core/recap/player_card.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/blitz/ui/blitz_screen.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/go_fish/ui/fish_screen.dart';
import 'package:duel/games/hearts/ui/hearts_screen.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'progress.dart';

/// Tapping a face at the card games' tables and Mahjong's: who they are,
/// or, on yourself, your three tasks. A tap that is a move stays one.
Widget _app(Widget home, Account a) => AccountScope(
  account: a,
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
);

const _d = Difficulty.normal;
final _tables = <String, ({Widget Function() open, int others, bool you})>{
  'spades': (
    open: () => const SpadesScreen(bots: 3, difficulty: _d, pace: 0.05, seed: 2),
    others: 3,
    you: true,
  ),
  'spades2': (
    open: () => const SpadesScreen(bots: 1, difficulty: _d, pace: 0.05, seed: 2),
    others: 1,
    you: true,
  ),
  'hearts': (
    open: () => const HeartsScreen(bots: 3, difficulty: _d, pace: 0.05, seed: 2),
    others: 3,
    you: true,
  ),
  'gofish': (
    open: () => const FishScreen(bots: 5, difficulty: _d, pace: 0.05, seed: 2),
    others: 5,
    you: false,
  ),
  'crazy8': (
    open: () => const EightsScreen(bots: 3, difficulty: _d, pace: 0.05, seed: 2),
    others: 3,
    you: false,
  ),
  'blitz': (
    open: () => const BlitzScreen(bots: 3, difficulty: _d, pace: 0.05, seed: 2),
    others: 3,
    you: true,
  ),
  'mahjong': (open: () => const MahjongScreen(difficulty: _d, pace: 0.05, seed: 2), others: 3, you: false),
};

Finder _faces({required bool you}) => find.byWidgetPredicate((w) => w is PlayerTap && w.you == you);

Future<void> _wait(WidgetTester tester, [int steps = 30]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _close(WidgetTester tester) async {
  Navigator.of(tester.element(find.byKey(const Key('player card')))).pop();
  await _wait(tester, 12);
  expect(find.byKey(const Key('player card')), findsNothing);
}

void main() {
  tearDown(() => Toon.dark = false);

  for (final MapEntry(key: name, value: table) in _tables.entries) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('$name on $phone: every face opens who it is, yours your tasks', (tester) async {
        usePhone(tester, size);
        Toon.dark = phone.startsWith('small');
        final a = seasoned(ranks: true)..tipShown('mahjong.intro');
        await tester.pumpWidget(_app(table.open(), a));
        await _wait(tester);
        final others = _faces(you: false);
        expect(others, findsNWidgets(table.others));
        for (var i = 0; i < table.others; i++) {
          final tap = tester.widget<PlayerTap>(others.at(i));
          expect(tap.table.color, gameOf(tap.table.gameId).color);
          expect(tap.table.title, gameOf(tap.table.gameId).name);
          await tester.tap(others.at(i));
          await _wait(tester, 12);
          final card = find.byKey(const Key('player card'));
          expect(card, findsOneWidget, reason: tap.who.name);
          expect(find.descendant(of: card, matching: find.text(tap.who.name)), findsOneWidget);
          expect(find.descendant(of: card, matching: find.byKey(const Key('player rank'))), findsOneWidget);
          expect(find.descendant(of: card, matching: find.byType(TaskLine)), findsNothing);
          if (i == 0) await shot(tester, 'face_${name}_$phone');
          await _close(tester);
        }
        expect(_faces(you: true), table.you ? findsOneWidget : findsNothing);
        if (table.you) {
          await tester.tap(_faces(you: true));
          await _wait(tester, 12);
          expect(find.byKey(const Key('mastery tasks')), findsOneWidget);
          expect(find.byType(TaskLine), findsNWidgets(3));
          await shot(tester, 'face_${name}_you_$phone');
          await _close(tester);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the card at the largest text, upright and on its side', (tester) async {
    for (final phone in ['small', 'small_land']) {
      usePhone(tester, phones[phone]!);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app(_tables['hearts']!.open(), seasoned(ranks: true)));
      await _wait(tester);
      await tester.tap(_faces(you: true));
      await _wait(tester, 12);
      expect(find.byType(TaskLine), findsNWidgets(3));
      await shot(tester, 'face_large_$phone');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }
  });

  testWidgets('Go Fish: with a rank picked, a tap on a player asks them; without one it says who they are', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(_app(const FishScreen(bots: 3, difficulty: _d, pace: 0.3, seed: 9), seasoned()));
    Finder live(String prefix) => find.byWidgetPredicate(
      (w) =>
          w is GestureDetector &&
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith(prefix) &&
          w.onTap != null,
    );
    for (var i = 0; i < 2000 && live('card ').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    // Your turn, nothing picked: who they are.
    await tester.tap(find.byKey(const Key('ask 1')));
    await _wait(tester, 12);
    await _close(tester);
    await tapCard(tester, live('card '));
    await tester.pump(const Duration(milliseconds: 60));
    expect(live('ask '), findsWidgets);
    await tester.tap(live('ask ').first);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.textContaining('got any'), findsWidgets);
    await _wait(tester, 4);
    expect(find.byKey(const Key('player card')), findsNothing);
  });

  testWidgets('Blitz: with a Blitz to aim, a tap on a face aims it', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    var aimed = false;
    for (var seed = 1; seed < 300 && !aimed; seed++) {
      await tester.pumpWidget(
        _app(BlitzScreen(key: ValueKey(seed), bots: 2, difficulty: _d, pace: 0.05, seed: seed), seasoned()),
      );
      for (var i = 0; i < 50 && !aimed; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final blitz = find.byWidgetPredicate(
          (w) => w is ToonButton && '${w.key}'.contains('blitz') && w.onPressed != null,
        );
        if (blitz.evaluate().isEmpty) continue;
        await tester.tap(blitz.first);
        await tester.pump(const Duration(milliseconds: 300));
        final off = find.byWidgetPredicate((w) => w is PlayerTap && !w.on);
        if (off.evaluate().isEmpty) break;
        await tester.tap(off.first);
        await _wait(tester, 4);
        expect(find.byKey(const Key('player card')), findsNothing);
        expect(find.byWidgetPredicate((w) => w is PlayerTap && !w.on), findsNothing, reason: 'it was aimed');
        aimed = true;
      }
    }
    expect(aimed, isTrue);
  });
}
