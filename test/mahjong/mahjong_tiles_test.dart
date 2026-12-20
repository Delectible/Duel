import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/mahjong/ui/mahjong_glyphs.dart';
import 'package:duel/games/mahjong/ui/mahjong_tiles.dart';
import 'package:duel_engine/mahjong/tiles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

/// Every tile at the sizes the table uses (SHOTS=dir: a sheet to look at).
void main() {
  test('every character on the tiles has an outline', () {
    for (final ch in '一二三四五六七八九萬東南西北中發梅蘭菊竹春夏秋冬'.split('')) {
      expect(mahjongGlyphs.containsKey(ch), isTrue, reason: ch);
      expect(glyphPath(ch).getBounds().isEmpty, isFalse, reason: ch);
    }
  });

  for (final dark in [false, true]) {
    testWidgets('the tile sheet (${dark ? 'dark' : 'light'})', (tester) async {
      Toon.dark = dark;
      addTearDown(() => Toon.dark = false);
      useDesktop(tester, const Size(1100, 1000));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: Toon.theme(),
          home: Scaffold(
            backgroundColor: MjColors.felt,
            body: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (w, from, to) in [
                    (58.0, 0, 15),
                    (58.0, 15, 30),
                    (58.0, 30, 42),
                    (40.0, 0, 21),
                    (40.0, 21, 42),
                    (24.0, 0, 42),
                    (16.0, 0, 42),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Wrap(
                        spacing: 3,
                        children: [
                          for (var t = from; t < to; t++) MjTileView(tile: t, width: w),
                          if (to == 42) ...[
                            MjTileView(tile: null, width: w),
                            MjTileView(tile: 4, width: w, turns: 1),
                            MjTileView(tile: 4, width: w, turns: -1),
                            MjTileView(tile: 5, width: w, glow: true),
                            MjTileView(tile: 6, width: w, dim: true),
                          ],
                        ],
                      ),
                    ),
                  Text(tilesCode([for (var t = 0; t < mjAllKinds; t++) t])),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await shot(tester, 'mahjong_tiles_${dark ? 'dark' : 'light'}');
      expect(tester.takeException(), isNull);
    });
  }
}
