import 'dart:math';

import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:flutter/material.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import '../../art_kit.dart';
import '../../tile_art.dart';
import 'mahjong_tiles.dart';

/// Home's tile for Mahjong, one of the family in `tile_art.dart`: the
/// joker, grinning, up out of its row on the rack.
class MahjongArt extends StatelessWidget {
  const MahjongArt({super.key});

  @override
  Widget build(BuildContext context) => icon(mahjongIcon);
}

/// The preview's sample: a hand going for a line of the card, the line
/// above it, a discard to call.
class MahjongPreview extends StatelessWidget {
  const MahjongPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final bots = Persona.bots(3, Random(11));
    // Two flowers and three kongs in a row, in Craks; the 4 Crak just
    // thrown finishes the last of them.
    final line = duelCard
        .closest(duelCard.byId['runs.2']!, countsOf(parseTiles('12f 2222c 3333c 4444c')), const [])
        .$1;
    final groups = [parseTiles('12f'), parseTiles('222c 0j'), parseTiles('3333c'), parseTiles('44c 0j')];
    final pool = parseTiles('9d 1z 7z 4b 2d 6z 3b 4c');
    var at = 0;
    final kinds = [for (final g in line.line.groups) line.shown.sublist(at, at += g.size)];
    return Container(
      decoration: BoxDecoration(
        color: Toon.felt,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Toon.wood, width: 10),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Toon.ink, width: 2.5),
      ),
      padding: const EdgeInsets.all(10),
      child: FittedBox(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final b in bots)
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: FaceRing(b, size: 30)),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, t) in pool.indexed)
                  Padding(
                    padding: const EdgeInsets.all(1),
                    child: MjTileView(tile: t, width: 20, glow: i == pool.length - 1),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            const SpeechBubble('Kong!', color: Toon.yellow),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: Toon.box(Toon.card, radius: 10, shadow: 2),
              child: MjLineView(groups: kinds, width: 13),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final s in groups)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [for (final t in s) MjTileView(tile: t, width: 26)],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
