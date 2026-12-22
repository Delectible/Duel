import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/mahjong/ui/mahjong_art.dart';
import 'package:duel/games/mahjong/ui/mahjong_card.dart';
import 'package:duel/games/mahjong/ui/mahjong_controller.dart';
import 'package:duel/games/mahjong/ui/mahjong_glyphs.dart';
import 'package:duel/games/mahjong/ui/mahjong_tiles.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

/// Every tile at the sizes the table uses, and the card's little tiles
/// (SHOTS=dir: sheets to look at).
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
      useDesktop(tester, const Size(1150, 1000));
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
                    (58.0, 30, mjTiles),
                    (42.0, 0, 22),
                    (42.0, 22, mjTiles),
                    (24.0, 0, mjTiles),
                    (20.0, 0, mjTiles),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Wrap(
                        spacing: 3,
                        children: [
                          for (var t = from; t < to; t++) MjTileView(tile: t, width: w),
                          if (to == mjTiles) ...[
                            MjTileView(tile: null, width: w),
                            MjTileView(tile: 5, width: w, glow: true),
                            MjTileView(tile: 6, width: w, dim: true),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.byType(MjTileView), findsWidgets);
      expect(tester.takeException(), isNull);
      await shot(tester, 'mahjong_tiles${dark ? '_dark' : ''}');
    });

    testWidgets('the whole card in little tiles (${dark ? 'dark' : 'light'})', (tester) async {
      Toon.dark = dark;
      addTearDown(() => Toon.dark = false);
      useDesktop(tester, const Size(1460, 860));
      const looks = [
        MiniLook.have,
        MiniLook.have,
        MiniLook.have,
        MiniLook.joker,
        MiniLook.joker,
        MiniLook.want,
        MiniLook.want, //
        MiniLook.have,
        MiniLook.want,
        MiniLook.want,
        MiniLook.want,
        MiniLook.have,
        MiniLook.want,
        MiniLook.want,
      ];
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: Toon.theme(),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var col = 0; col < 4; col++)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: SizedBox(
                        width: 350,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final (i, l) in duelCard.lines.indexed)
                              if (i % 4 == col)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: CardLineRow(
                                    line: l,
                                    instance: l.instances[i % l.instances.length],
                                    looks: i % 5 == 3 ? looks : null,
                                    away: i % 5 == 3 ? 9 : null,
                                    pinned: i % 7 == 2,
                                    section: true,
                                    onTap: () {},
                                  ),
                                ),
                            if (col == 3) const CardLegend(),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.byType(CardLineRow), findsNWidgets(duelCard.lines.length));
      expect(tester.takeException(), isNull);
      await shot(tester, 'mahjong_card_lines${dark ? '_dark' : ''}');
    });
  }

  testWidgets('the preview on the game\'s page', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Toon.theme(),
        home: const Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(width: 84, height: 64, child: MahjongArt()),
                  SizedBox(height: 16),
                  SizedBox(height: 260, child: MahjongPreview()),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(MjLineView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shot(tester, 'mahjong_preview');
  });

  test('a line splits into its groups, fourteen tiles in all', () {
    for (final l in duelCard.lines) {
      final groups = groupsOf(l.instances.first);
      expect(groups.length, l.groups.length);
      expect(groups.expand((g) => g).length, 14, reason: l.id);
      expect(MjLineView.widthOf(groups, 16), greaterThan(14 * 16));
    }
  });
}
