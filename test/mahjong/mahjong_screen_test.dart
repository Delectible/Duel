import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/mahjong/ui/mahjong_controller.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

Widget app({int seed = 1, int hands = 1, MjOptions? options, double pace = 0}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: Toon.theme(),
  home: MahjongScreen(
    difficulty: Difficulty.normal,
    pace: pace,
    seed: seed,
    hands: hands,
    options: options ?? const MjOptions(),
  ),
);

bool has(Key k) => find.byKey(k).evaluate().isNotEmpty;

MahjongController controllerOf(WidgetTester tester) =>
    // ignore: avoid_dynamic_calls
    (tester.state(find.byType(MahjongScreen)) as dynamic).controller as MahjongController;

/// Your rack's tiles as they stand, left to right, top row first.
List<Finder> rackTiles(WidgetTester tester) {
  final all = find.byWidgetPredicate(
    (w) =>
        w is GestureDetector &&
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('tile '),
  );
  final each = [for (var i = 0; i < all.evaluate().length; i++) all.at(i)];
  each.sort((a, b) {
    final (p, q) = (tester.getTopLeft(a), tester.getTopLeft(b));
    return (p.dy - q.dy).abs() > 8 ? p.dy.compareTo(q.dy) : p.dx.compareTo(q.dx);
  });
  return each;
}

/// Past the walkthrough and the start, to the first thing you do.
Future<void> open(WidgetTester tester) async {
  await tester.pumpAndSettle();
  if (has(const Key('intro ok'))) {
    await tester.tap(find.byKey(const Key('intro ok')));
    await tester.pumpAndSettle();
  }
}

/// A table set by hand: three groups face up at every seat, a pool of
/// discards, your turn with a tile to throw.
void setMidGame(MahjongController c) {
  final g = c.game;
  List<int> t(String s) => parseTiles(s);
  final groups = [
    [t('555d'), t('6666d'), t('77d 0j')],
    [t('111b'), t('222b 0j'), t('3333b')],
    [t('1111z'), t('3333z'), t('555z')],
    [t('999c'), t('8888c'), t('77c 00j')],
  ];
  for (var p = 0; p < 4; p++) {
    g.exposed[p]
      ..clear()
      ..addAll([for (final x in groups[p]) Exposure(kindOf(x.first), x)]);
    g.concealed[p]
      ..clear()
      ..addAll(p == 0 ? t('12f 8d 9d') : t('1d 2d 3d'));
  }
  g.discards
    ..clear()
    ..addAll(
      t(
        '1c 2c 3c 4c 5c 6c 1d 2d 3d 4d 4b 5b 6b 7b 8b 9b 2z 2z 4z 4z 6z 7z 7z 1f 3f 5f 1c 2c 3c 4c 1d 2d 9b 8b 7b 6b 5c 6c',
      ),
    );
  g.discardedBy
    ..clear()
    ..addAll([for (var i = 0; i < g.discards.length; i++) (i + 1) % 4]);
  g.wall.removeRange(0, g.wall.length - 41);
  g.phase = MjPhase.turn;
  g.turn = 0;
  g.drawn = g.concealed[0].last;
  c.refresh(stage: MjStage.playing);
}

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    for (final dark in [false, true]) {
      final tag = '$phone${dark ? '_dark' : ''}';
      testWidgets('Mahjong on $tag: the start, the Charleston, the card, a table mid-game, the win', (
        tester,
      ) async {
        Toon.dark = dark;
        addTearDown(() => Toon.dark = false);
        usePhone(tester, size);
        await tester.pumpWidget(app(seed: 5, pace: 1));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byKey(const Key('intro ok')), findsOneWidget);
        await shot(tester, 'mahjong_intro_$tag');
        for (var page = 0; page < 3; page++) {
          await tester.tap(find.byKey(const Key('intro next')));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await shot(tester, 'mahjong_intro_options_$tag');
        await tester.tap(find.byKey(const Key('intro ok')));
        // The walls go up, the dice roll, the wall breaks, the deal.
        await tester.pump(const Duration(milliseconds: 1000));
        await tester.pump(const Duration(milliseconds: 1100));
        await shot(tester, 'mahjong_dice_$tag');
        await tester.pump(const Duration(milliseconds: 1700));
        await tester.pump(const Duration(milliseconds: 1500));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(milliseconds: 250));
        await shot(tester, 'mahjong_deal_$tag');
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        final c = controllerOf(tester);
        expect(c.stage, MjStage.charleston);
        expect(tester.takeException(), isNull);

        // The Charleston: two picked, one to go.
        final tiles = rackTiles(tester);
        expect(tiles.length, c.rack.length);
        var picked = 0;
        for (final f in tiles) {
          if (picked == 2) break;
          final before = c.picked.length;
          await tester.tap(f);
          await tester.pump(const Duration(milliseconds: 250));
          if (c.picked.length > before) picked++;
        }
        await tester.pumpAndSettle();
        await shot(tester, 'mahjong_charleston_$tag');
        expect(tester.takeException(), isNull);

        // The card, with a line pinned.
        await tester.tap(find.byKey(const Key('card')));
        await tester.pumpAndSettle();
        final first = c.closestLines.first.$1;
        await tester.tap(find.byKey(Key('line ${first.id}')));
        await tester.pumpAndSettle();
        expect(c.pins, [first.id]);
        await shot(tester, 'mahjong_card_$tag');
        await tester.ensureVisible(find.byKey(const Key('card runs')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('card runs')));
        await tester.pumpAndSettle();
        await shot(tester, 'mahjong_card_runs_$tag');
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.byKey(const Key('card runs')))).pop();
        await tester.pumpAndSettle();

        // The options, and the guide with its pictures.
        await tester.tap(find.byKey(const Key('options')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('start quick')), findsOneWidget);
        expect(find.byKey(const Key('hints off')), findsOneWidget);
        await shot(tester, 'mahjong_options_$tag');
        Navigator.of(tester.element(find.byKey(const Key('start quick')))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('guide')));
        await tester.pumpAndSettle();
        expect(find.text('You are here'), findsOneWidget);
        await shot(tester, 'mahjong_guide_$tag');
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(find.text('You are here'))).pop();
        await tester.pumpAndSettle();

        // Mid-game, three groups up at every seat.
        setMidGame(c);
        await tester.pumpAndSettle();
        await shot(tester, 'mahjong_midgame_$tag');
        expect(tester.takeException(), isNull);

        // The win: your last tile makes the line.
        final g = c.game;
        g.exposed[0]
          ..clear()
          ..addAll([Exposure(4, parseTiles('5555d')), Exposure(13, parseTiles('555b 0j'))]);
        g.concealed[0]
          ..clear()
          ..addAll(parseTiles('12f 5555c'));
        g.drawn = g.concealed[0].last;
        c.refresh(stage: MjStage.playing);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('mahjong')), findsOneWidget);
        await tester.tap(find.byKey(const Key('mahjong')));
        await tester.pump(const Duration(milliseconds: 1800));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 3));
        expect(find.byKey(const Key('hand over')), findsOneWidget);
        await shot(tester, 'mahjong_win_$tag');
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const Key('next hand')));
        await tester.pump(const Duration(seconds: 3));
        await shot(tester, 'mahjong_over_$tag');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
