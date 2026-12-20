import 'dart:math';

import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/mahjong/ui/mahjong_controller.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

Widget app({int seed = 1, int hands = 4}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: Toon.theme(),
  home: MahjongScreen(difficulty: Difficulty.normal, pace: 0.05, seed: seed, hands: hands),
);

bool has(Key k) => find.byKey(k).evaluate().isNotEmpty;

Finder _starting(String prefix) => find.byWidgetPredicate(
  (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(prefix),
);

/// Plays to the end card: wins when it can, calls what it's offered, else
/// throws the tile just drawn. [onStep] each frame, with what's up.
Future<void> playGame(WidgetTester tester, {Future<void> Function(int step, String what)? onStep}) async {
  for (var i = 0; i < 40000; i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (has(const Key('again'))) return;
    var what = '';
    if (has(const Key('next hand'))) {
      what = 'hand over';
    } else if (has(const Key('pass'))) {
      what = 'calling';
    } else if (has(const Key('discard'))) {
      what = 'turn';
    }
    await onStep?.call(i, what);
    switch (what) {
      case 'hand over':
        // The card pops in first.
        await tester.pump(const Duration(milliseconds: 450));
        await tester.ensureVisible(find.byKey(const Key('next hand')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('next hand')));
      case 'calling':
        final best = [
          find.byKey(const Key('claim win')),
          find.byKey(const Key('claim kong')),
          find.byKey(const Key('claim pung')),
          _starting('claim chow'),
        ].firstWhere((f) => f.evaluate().isNotEmpty, orElse: () => find.byKey(const Key('pass')));
        await tester.tap(best.first);
      case 'turn':
        if (has(const Key('tsumo'))) {
          await tester.tap(find.byKey(const Key('tsumo')));
        } else {
          // The tile on the right: the one just drawn (or the last after a
          // call). Lift it, then throw.
          final tiles = _starting('tile ').evaluate().length;
          await tester.tap(find.byKey(Key('tile ${tiles - 1}')));
          await tester.pump(const Duration(milliseconds: 5));
          await tester.tap(find.byKey(const Key('discard')));
        }
    }
  }
  fail('game did not end');
}

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('Mahjong on $phone plays an East round to the end', (tester) async {
      usePhone(tester, size);
      await tester.pumpWidget(app(seed: 3));
      await tester.pump(const Duration(milliseconds: 40));
      await shot(tester, 'mahjong_deal_$phone');
      final shots = <String>{};
      var hands = 0;
      await playGame(
        tester,
        onStep: (i, what) async {
          expect(tester.takeException(), isNull);
          if (what == 'hand over') hands++;
          // Pictures: a turn late in the first hand, the first call, the
          // first hand's end.
          final name = switch (what) {
            'turn' when i > 300 => 'turn',
            'calling' => 'calling',
            'hand over' => 'hand',
            _ => null,
          };
          if (name != null && shots.add(name)) {
            // Past the pops and the commentary's fade.
            await tester.pump(Duration(milliseconds: name == 'calling' ? 200 : 400));
            await shot(tester, 'mahjong_${name}_$phone');
          }
        },
      );
      expect(hands, 4, reason: 'four hands, a card after each');
      await tester.pump(const Duration(milliseconds: 600));
      await shot(tester, 'mahjong_over_$phone');
      expect(find.textContaining(RegExp('won|tie')), findsWidgets);
      await tester.tap(find.byKey(const Key('again')));
      await tester.pump(const Duration(milliseconds: 5));
      expect(has(const Key('again')), isFalse);
      expect(find.textContaining('13 tiles each'), findsWidgets);
    });
  }

  testWidgets('One hand, dark mode, on its side', (tester) async {
    usePhone(tester, phones['small_land']!);
    Toon.dark = true;
    addTearDown(() => Toon.dark = false);
    await tester.pumpWidget(app(seed: 5, hands: 1));
    var hands = 0;
    var dark = false;
    await playGame(
      tester,
      onStep: (i, what) async {
        if (what == 'hand over') hands++;
        if (what == 'turn' && i > 40 && !dark) {
          dark = true;
          await tester.pump(const Duration(milliseconds: 400));
          await shot(tester, 'mahjong_dark_small_land');
        }
      },
    );
    expect(hands, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the ? button opens How to play at the current stage', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(app());
    await tester.pump(const Duration(milliseconds: 30));
    await tester.tap(find.byKey(const Key('guide')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('How to play'), findsOneWidget);
    expect(find.text('You are here'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('a saved game picks up where it was and plays on to the end', () {
    final c = MahjongController(difficulty: Difficulty.normal, rng: Random(4), pace: 0);
    // Play a while by hand: you throw what you drew, call nothing.
    final g = c.game;
    var guard = 0;
    while (g.moves.length < 60 && guard++ < 1000) {
      switch (g.phase) {
        case MjPhase.turn when g.turn == 0:
          g.discardTile(0, c.yourTiles.last);
        case MjPhase.turn:
          g.discardTile(g.turn, g.concealed[g.turn].last);
        case MjPhase.claims:
          g.resolve(const {});
        case MjPhase.handOver:
          g.nextHand();
        case MjPhase.over:
          break;
      }
    }
    final saved = c.snapshot()!;
    final again = MahjongController(difficulty: Difficulty.normal, saved: saved, pace: 0);
    expect(again.game.moves.length, g.moves.length);
    expect(again.personas.map((p) => p.name), c.personas.map((p) => p.name));
    for (var p = 0; p < 4; p++) {
      expect(again.game.concealed[p], g.concealed[p]);
      expect(again.game.rivers[p], g.rivers[p]);
    }
    expect(again.game.wall, g.wall);
    c.dispose();
    again.dispose();
  });
}
