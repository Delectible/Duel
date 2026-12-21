import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/store/cosmetics.dart';
import 'package:duel/core/store/shop.dart';
import 'package:duel/core/theme/context_menu.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/core/web/desktop.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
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
    expect(tester.widget<PopupMenuItem<int>>(find.byKey(const Key('menu off'))).enabled, isFalse);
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
}
