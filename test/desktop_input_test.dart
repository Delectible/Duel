import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/store/cosmetics.dart';
import 'package:duel/core/store/shop.dart';
import 'package:duel/core/theme/context_menu.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/core/web/desktop.dart';
import 'package:duel/core/cards/card_view.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/games/bs/ui/bs_screen.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/farkle/ui/farkle_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/go_fish/ui/fish_screen.dart';
import 'package:duel/games/goofspiel/ui/gops_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// A mouse and a keyboard (Duel in a desktop browser): right clicks, keys.
Widget _app(Widget home, {Account? account}) => AccountScope(
  account: account ?? Account(),
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

Future<void> _rightClick(WidgetTester tester, Finder f) =>
    tester.tap(f, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);

/// Your hand's cards (their tap detectors), left to right; [live]: only
/// those that can (or can't) be clicked now.
List<Finder> _cards(WidgetTester tester, {bool? live}) {
  final all = find.byWidgetPredicate(
    (w) =>
        w is GestureDetector &&
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('card ') &&
        (live == null || (w.onTap != null) == live),
  );
  final each = [for (final e in all.evaluate()) find.byKey(e.widget.key!)];
  each.sort((a, b) => tester.getRect(a).left.compareTo(tester.getRect(b).left));
  return each;
}

/// Pumps until some card of your hand can be clicked, and it has settled.
Future<void> _untilCards(WidgetTester tester) async {
  for (var i = 0; i < 3000 && _cards(tester, live: true).isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    final ok = find.byKey(const Key('intro ok'));
    if (ok.evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(ok);
    }
  }
  await tester.pump(const Duration(milliseconds: 1500));
  expect(_cards(tester, live: true), isNotEmpty);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Whether [card] glows (picked).
bool _glows(WidgetTester tester, Finder card) =>
    tester.widget<CardView>(find.descendant(of: card, matching: find.byType(CardView))).glow;

void main() {
  tearDown(() {
    Desktop.debugHints = null;
    CardBack.chosen = CardBack.classic;
    TableFelt.chosen = TableFelt.classic;
  });

  test('touch words read for a mouse on a desktop, unchanged on a phone', () {
    const hints = {
      'Tap a card to bid it': 'Click a card to bid it',
      'Swipe up to roll': 'Click to roll',
      'Swipe up or tap to roll': 'Click to roll',
      'Tap the coin (or swipe it up) to flip': 'Click the coin to flip',
      'Tap or flick the wheel': 'Click the wheel',
      'Tap or swipe the deck to shuffle': 'Click the deck to shuffle',
      'On your turn, swipe up on the tray (or tap it) to roll six dice.':
          'On your turn, click the tray to roll six dice.',
      'roll your own dice and tap in the total': 'roll your own dice and enter the total',
      'A tapped card; two taps': 'A clicked card; two clicks',
      // Words that only contain "tap" stay.
      'Tape and tapas': 'Tape and tapas',
    };
    for (final MapEntry(key: touch, value: mouse) in hints.entries) {
      expect(Desktop.mouseWords(touch), mouse);
      Desktop.debugHints = true;
      expect(Desktop.words(touch), mouse);
      Desktop.debugHints = false;
      expect(Desktop.words(touch), touch);
    }
  });

  testWidgets('a right click on a button does what holding it does', (tester) async {
    var held = 0, pressed = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: ToonButton(
            key: const Key('b'),
            onPressed: () => pressed++,
            onLongPress: () => held++,
            child: const Text('Hi'),
          ),
        ),
      ),
    );
    await _rightClick(tester, find.byKey(const Key('b')));
    await tester.pump();
    expect((held, pressed), (1, 0));
  });

  testWidgets('Tab reaches a button; Enter and Space press it', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      _app(
        Center(
          child: ToonButton(key: const Key('b'), onPressed: () => pressed++, child: const Text('Hi')),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(pressed, 2);
  });

  testWidgets('a context menu: right click, pick, it runs', (tester) async {
    var picked = '';
    await tester.pumpWidget(
      _app(
        Center(
          child: ContextMenuRegion(
            items: () => [
              ContextItem('Invite', key: const Key('menu invite'), onTap: () => picked = 'invite'),
              const ContextItem('Not now', key: Key('menu off')),
            ],
            child: Container(key: const Key('tile'), width: 200, height: 80, color: Colors.white),
          ),
        ),
      ),
    );
    // A plain click opens nothing.
    await tester.tap(find.byKey(const Key('tile')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('menu invite')), findsNothing);
    await _rightClick(tester, find.byKey(const Key('tile')));
    await tester.pumpAndSettle();
    expect(find.text('Invite'), findsOneWidget);
    await tester.tap(find.byKey(const Key('menu off')));
    await tester.pumpAndSettle();
    expect(find.text('Invite'), findsOneWidget, reason: 'a greyed line does nothing');
    await tester.tap(find.byKey(const Key('menu invite')));
    await tester.pumpAndSettle();
    expect(picked, 'invite');
    expect(find.text('Invite'), findsNothing);
  });

  testWidgets('the store: right-click an item to buy it', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account()..setBalance(100000);
    final item = Shop.all.firstWhere((i) => i.kind == ItemKind.back && i.price > 0);
    await tester.pumpWidget(_app(const StoreScreen(), account: account));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('store backs')));
    await tester.pumpAndSettle();
    final tile = find.byKey(Key('item ${item.id}'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await _rightClick(tester, tile);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('menu buy')));
    await tester.pumpAndSettle();
    expect(account.owns(item), isTrue);
    expect(account.balance, 100000 - item.price);
  });

  testWidgets('Four in a Row: the number keys drop a disc', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(_app(const RowScreen(difficulty: Difficulty.easy, pace: 0.05, seed: 1)));
    bool live(int col) => tester.widget<GestureDetector>(find.byKey(Key('col $col'))).onTap != null;
    for (var i = 0; i < 200 && !live(3); i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(live(3), isTrue);
    // Typing with Ctrl held isn't a move (the browser's shortcuts stay).
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(live(3), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.pump();
    // Your disc is in: the bot's turn.
    expect(live(3), isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets("Liar's Dice: 1–6 pick the face, ↑ raises the count, Enter bids", (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(
      _app(const LiarsScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1)),
    );
    ToonButton bid() => tester.widget<ToonButton>(find.byKey(const Key('bid')));
    bool yours() => find.byKey(const Key('bid')).evaluate().isNotEmpty && bid().onPressed != null;
    for (var i = 0; i < 400 && !yours(); i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(yours(), isTrue);
    String words() => tester
        .widget<Text>(find.descendant(of: find.byKey(const Key('bid')), matching: find.byType(Text)))
        .data!;
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await tester.pump();
    expect(words(), contains('6'));
    final before = words();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(words(), isNot(before));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    // Your bid is in: the bot's turn.
    expect(yours(), isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Farkle: Space rolls, A picks what scores', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(
      _app(const FarkleScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1)),
    );
    for (var i = 0; i < 400 && find.text('Your roll').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Your roll'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(find.text('Your roll'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('poker: R opens the raise, Esc shuts it, C calls; F folds', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    Desktop.debugHints = true;
    await tester.pumpWidget(
      _app(const PokerScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1)),
    );
    final fold = find.byKey(const Key('fold'));
    Future<void> untilYourTurn() async {
      for (var i = 0; i < 20000 && fold.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (find.byKey(const Key('next hand')).evaluate().isNotEmpty) {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else if (find.byKey(const Key('deck')).evaluate().isNotEmpty) {
          await tester.tap(find.byKey(const Key('deck')));
          await tester.pump(const Duration(milliseconds: 800));
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        }
      }
      await tester.pump(const Duration(milliseconds: 250));
      expect(fold, findsOneWidget);
    }

    await untilYourTurn();
    // The keys show on a desktop, in the buttons' tooltips.
    expect(tester.widget<ToonButton>(fold).tooltip, 'F');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    expect(find.byKey(const Key('confirm raise')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byKey(const Key('confirm raise')), findsNothing);
    expect(fold, findsOneWidget, reason: 'Esc shut the panel, not the table');
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.pump();
    expect(fold, findsNothing);

    await untilYourTurn();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(fold, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Goofspiel: ← → walk the hand (the card lifts like a hover), Enter lifts it, then bids', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    Desktop.debugHints = true;
    await tester.pumpWidget(
      _app(const GopsScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1)),
    );
    await _untilCards(tester);
    final cards = _cards(tester);
    final rest = [for (final c in cards) tester.getRect(c)];
    Matcher up(int i, double by) => rectMoreOrLessEquals(rest[i].shift(Offset(0, -by)), epsilon: 0.01);
    // The first → starts at the left end, the next moves along.
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.getRect(cards[0]), up(0, 8));
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.getRect(cards[0]), up(0, 0));
    expect(tester.getRect(cards[1]), up(1, 8));
    // ← from the left end comes round to the right end.
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    await _key(tester, LogicalKeyboardKey.arrowLeft);
    expect(tester.getRect(cards[1]), up(1, 0));
    expect(tester.getRect(cards[12]), up(12, 8));
    expect(find.byKey(const Key('bid')), findsNothing);
    // Enter lifts it, as a click does.
    await _key(tester, LogicalKeyboardKey.enter);
    // Lifted (18 up) and still under the keyboard (8 more).
    expect(tester.getRect(cards[12]), up(12, 26));
    expect(_glows(tester, cards[12]), isTrue);
    expect(tester.widget<ToonButton>(find.byKey(const Key('bid'))).tooltip, contains('← →'));
    // Space on another card lifts that one instead.
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(find.byKey(const Key('bid')), findsOneWidget);
    await _key(tester, LogicalKeyboardKey.space);
    expect(_glows(tester, cards[0]), isTrue);
    expect(_glows(tester, cards[12]), isFalse);
    // Enter on the lifted card bids it.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.byKey(const Key('bid')), findsNothing);
    expect(_cards(tester, live: true), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('BS: ← → walk the hand, Space picks a card or puts it back, Enter picks then plays', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    Desktop.debugHints = true;
    await tester.pumpWidget(_app(const BsScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1)));
    await _untilCards(tester);
    final cards = _cards(tester);
    int picked() => cards.where((c) => c.evaluate().isNotEmpty && _glows(tester, c)).length;
    ToonButton play() => tester.widget<ToonButton>(find.byKey(const Key('play')));
    // Nothing picked to start with (a hint may have picked one: put it back).
    for (final c in cards.where((c) => _glows(tester, c)).toList()) {
      await tester.tapAt(tester.getTopLeft(c) + const Offset(8, 30));
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(picked(), 0);
    expect(play().onPressed, isNull);
    expect(play().tooltip, contains('Space'));
    final rest = tester.getRect(cards[0]);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.getRect(cards[0]), rectMoreOrLessEquals(rest.shift(const Offset(0, -8)), epsilon: 0.01));
    await _key(tester, LogicalKeyboardKey.space);
    expect(_glows(tester, cards[0]), isTrue);
    // Picked and still under the keyboard: 18 + 8.
    expect(tester.getRect(cards[0]), rectMoreOrLessEquals(rest.shift(const Offset(0, -26)), epsilon: 0.01));
    await _key(tester, LogicalKeyboardKey.space);
    expect(picked(), 0);
    // Enter on a card that isn't picked picks it; it doesn't play yet.
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_glows(tester, cards[1]), isTrue);
    expect(picked(), 1);
    expect(_cards(tester).length, cards.length);
    // Enter again plays it.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_cards(tester).length, cards.length - 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Go Fish: ← → and Enter pick a rank, a number key asks that player', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    Desktop.debugHints = true;
    await tester.pumpWidget(_app(const FishScreen(bots: 3, difficulty: Difficulty.easy, pace: 0.3, seed: 9)));
    await _untilCards(tester);
    final cards = _cards(tester);
    final rest = tester.getRect(cards[0]);
    // A number does nothing before a rank is picked.
    await _key(tester, LogicalKeyboardKey.digit1);
    expect(_cards(tester, live: true).length, cards.length);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    expect(tester.getRect(cards[0]), rectMoreOrLessEquals(rest.shift(const Offset(0, -8)), epsilon: 0.01));
    expect(find.byKey(const Key('cancel ask')), findsNothing);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(find.byKey(const Key('cancel ask')), findsOneWidget);
    expect(_glows(tester, cards[0]), isTrue);
    // Each player you can ask shows their key.
    expect(find.text('Ask · 1'), findsOneWidget);
    expect(find.text('Ask · 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const Key('cancel ask')), findsNothing);
    expect(_cards(tester, live: true), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets("Crazy Eights: ← → skip the cards that don't fit; Enter plays the one it's on", (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(
      _app(const EightsScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1)),
    );
    for (var i = 0; i < 2000; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      final fits = _cards(tester, live: true);
      if (fits.isEmpty) continue;
      if (_cards(tester, live: false).isNotEmpty && fits.length > 1) break;
      await tester.tapAt(tester.getTopLeft(fits.first) + const Offset(8, 30));
    }
    await tester.pump(const Duration(milliseconds: 1500));
    final fits = _cards(tester, live: true), all = _cards(tester);
    expect(fits.length, greaterThan(1));
    final rest = [for (final c in all) tester.getRect(c)];
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    // On the second card that fits; nothing else has moved.
    final at = all.indexWhere((c) => tester.widget(c) == tester.widget(fits[1]));
    for (final (i, c) in all.indexed) {
      expect(
        tester.getRect(c),
        rectMoreOrLessEquals(rest[i].shift(Offset(0, i == at ? -8 : 0)), epsilon: 0.01),
        reason: 'card $i',
      );
    }
    final key = tester.widget(fits[1]).key!;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(key), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
