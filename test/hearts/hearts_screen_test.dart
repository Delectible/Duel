import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/cards/card_view.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/hearts/ui/hearts_controller.dart';
import 'package:duel/games/hearts/ui/hearts_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

Widget app(int bots, {int seed = 1, double pace = 0.05}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: Toon.theme(),
  home: HeartsScreen(bots: bots, difficulty: Difficulty.normal, pace: pace, seed: seed),
);

bool has(String key) => find.byKey(Key(key)).evaluate().isNotEmpty;

HeartsController table(WidgetTester tester) =>
    // ignore: avoid_dynamic_calls
    (tester.state(find.byType(HeartsScreen)) as dynamic).controller as HeartsController;

/// Your cards that can be tapped now, left to right.
Finder live() => find.byWidgetPredicate(
  (w) =>
      w is GestureDetector &&
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('card ') &&
      w.onTap != null,
);

/// Lifts the first three cards by tapping them, and passes them.
Future<void> passThree(WidgetTester tester) async {
  final c = table(tester);
  final keys = [for (final e in live().evaluate().take(3)) e.widget.key!];
  for (final k in keys) {
    await tapCard(tester, find.byKey(k));
    await tester.pump(const Duration(milliseconds: 60));
  }
  expect(c.picked, hasLength(3));
  await tester.tap(find.byKey(const Key('pass')));
}

/// Plays to the end by tapping. [onStep] runs every frame.
Future<int> playGame(WidgetTester tester, {Future<void> Function(int i)? onStep}) async {
  var hands = 0;
  for (var i = 0; i < 60000; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await onStep?.call(i);
    if (has('again')) return hands;
    final c = table(tester);
    if (has('next hand')) {
      hands++;
      await tester.tap(find.byKey(const Key('next hand')));
    } else if (c.yourPick) {
      await tester.pump(const Duration(milliseconds: 400));
      await passThree(tester);
    } else if (c.yourPlay && live().evaluate().isNotEmpty) {
      await tapCard(tester, live());
    }
  }
  fail('game did not end');
}

void main() {
  for (final bots in [2, 3]) {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      testWidgets('Hearts with $bots bots on $phone plays to the end', (tester) async {
        usePhone(tester, size);
        await tester.pumpWidget(app(bots, seed: bots));
        var shotPlay = false;
        final hands = await playGame(
          tester,
          onStep: (i) async {
            if (!shotPlay && find.textContaining('took').evaluate().isNotEmpty) {
              shotPlay = true;
              await shot(tester, 'hearts_${bots}bots_play_$phone');
            }
          },
        );
        expect(hands, greaterThan(0));
        await tester.pump(const Duration(milliseconds: 800));
        await shot(tester, 'hearts_${bots}bots_over_$phone');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('passing: three cards and no more, then the new ones are up; the scores wait for you', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(app(3, seed: 4));
    final c = table(tester);
    for (var i = 0; i < 4000 && !c.yourPick; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Pick three cards to pass left to ${c.personas[1].name}'), findsOneWidget);
    // Not yet: the button says why.
    await tester.tap(find.byKey(const Key('pass')), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Tap three cards in your hand first'), findsOneWidget);
    expect(c.yourPick, isTrue);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100)); // the note goes
    }
    final hand = [for (final e in live().evaluate()) e.widget.key!];
    for (final k in hand.take(4)) {
      final f = find.byKey(k);
      await tapCard(tester, f);
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(c.picked, hasLength(3), reason: 'a fourth stays down');
    await tapCard(tester, find.byKey(hand.first));
    await tester.pump(const Duration(milliseconds: 60));
    expect(c.picked, hasLength(2), reason: 'put back');
    await tapCard(tester, find.byKey(hand.first));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('Pass to ${c.personas[1].name}'), findsOneWidget);
    final gave = [...c.picked];
    await tester.tap(find.byKey(const Key('pass')));
    await tester.pump();
    expect(c.stage, HeartsStage.swapping);
    expect(find.textContaining('${c.personas[3].name} passed you the'), findsOneWidget);
    expect(find.byType(FlyingCards), findsNWidgets(4));
    expect(c.game.hands[1], containsAll(gave));
    for (var i = 0; i < 20000 && !has('next hand'); i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (c.yourPlay && live().evaluate().isNotEmpty) await tapCard(tester, live());
    }
    expect(
      find.text('Hand 1').evaluate().length + find.textContaining('shot the moon!').evaluate().length,
      1,
    );
    await tester.pump(const Duration(milliseconds: 500));
    await shot(tester, 'hearts_hand_result');
    await tester.pump(const Duration(seconds: 10));
    expect(has('next hand'), isTrue, reason: 'against bots it waits for you');
  });

  testWidgets('the keyboard: arrows and Space pick, Enter passes, then plays', (tester) async {
    useDesktop(tester, desktops['laptop']!);
    await tester.pumpWidget(app(3, seed: 6));
    final c = table(tester);
    for (var i = 0; i < 4000 && !c.yourPick; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    for (var k = 0; k < 3; k++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(c.picked, hasLength(3));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(c.stage, HeartsStage.swapping);
    for (var i = 0; i < 4000 && !c.yourPlay; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    final n = c.game.hands[0].length;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(c.game.hands[0].length, n - 1);
  });

  for (final bots in [2, 3]) {
    for (final MapEntry(key: phone, value: size) in {...phones, 'laptop': desktops['laptop']!}.entries) {
      testWidgets('$bots bots on $phone: a word never covers a card or a face', (t) async {
        usePhone(t, size);
        await t.pumpWidget(app(bots, seed: 5, pace: 1));
        final c = table(t);
        Rect rect(Element e) => t.getRect(find.byElementPredicate((x) => x == e));
        var checked = 0, shown = 0;
        for (var i = 0; i < 9000 && checked < 14; i++) {
          await t.pump(const Duration(milliseconds: 40));
          if (c.yourPick) {
            c.game.hands[0].take(3).toList().forEach(c.toggle);
            c.pass();
          }
          if (c.yourPlay) c.play(c.yourPlayable.first);
          if (c.stage != HeartsStage.trickDone || c.sweeping) continue;
          checked++;
          for (var p = 1; p <= bots; p++) {
            c.say(p, 'She was getting heavy.');
            await t.pump();
            if (find.byType(SpeechBubble).evaluate().isEmpty) continue;
            shown++;
            final bubble = t.getRect(find.byType(SpeechBubble)).deflate(2);
            for (final w in [CardView, Face]) {
              for (final e in find.byType(w).evaluate()) {
                expect(bubble.overlaps(rect(e).deflate(2)), isFalse, reason: '${e.widget} at ${rect(e)}');
              }
            }
            expect(bubble.overlaps(t.getRect(find.byKey(const Key('your tag')))), isFalse);
          }
        }
        expect(checked, greaterThan(3));
        // (Three players on the smallest phone: no room, so nothing's said.)
        if (bots != 2 || phone != 'small') expect(shown, greaterThan(0), reason: 'there is room for it');
      });
    }
  }

  // At real speed: picking, the pass, where the trick lands.
  for (final bots in [2, 3]) {
    for (final phone in ['small', 'pixel9pro', 'small_land', 'pixel9pro_land']) {
      testWidgets('the table at real speed, $bots bots on $phone', (tester) async {
        usePhone(tester, phones[phone]!);
        await tester.pumpWidget(app(bots, seed: 9, pace: 1));
        final c = table(tester);
        var took = 0;
        for (var i = 0; i < 6000 && took < 2; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (c.yourPick) {
            await tester.pump(const Duration(milliseconds: 400));
            final keys = [for (final e in live().evaluate().take(3)) e.widget.key!];
            for (final k in keys.take(2)) {
              await tapCard(tester, find.byKey(k));
            }
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            await shot(tester, 'hearts_${bots}bots_pass_$phone');
            await tapCard(tester, find.byKey(keys.last));
            await tester.pump(const Duration(milliseconds: 100));
            await tester.tap(find.byKey(const Key('pass')));
            for (var k = 0; k < 6; k++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            await shot(tester, 'hearts_${bots}bots_swap_$phone');
            for (var k = 0; k < 20; k++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            await shot(tester, 'hearts_${bots}bots_got_$phone');
          }
          if (c.yourPlay && live().evaluate().isNotEmpty) {
            await tester.pump(const Duration(milliseconds: 400));
            if (took == 1) await shot(tester, 'hearts_${bots}bots_turn_$phone');
            await tapCard(tester, live());
            for (var k = 0; k < 80 && c.stage != HeartsStage.trickDone; k++) {
              await tester.pump(const Duration(milliseconds: 50));
            }
            await tester.pump(const Duration(milliseconds: 400));
            await shot(tester, 'hearts_${bots}bots_trick${took}_$phone');
            took++;
          }
        }
        expect(took, 2);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
