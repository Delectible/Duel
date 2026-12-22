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

/// The preview's sample: a winning hand laid down on the felt, someone
/// calling it, the others watching.
class MahjongPreview extends StatelessWidget {
  const MahjongPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final bots = Persona.bots(3, Random(11));
    final sets = [
      parseTiles('234d'),
      parseTiles('678b'),
      parseTiles('555c'),
      parseTiles('111z'),
      parseTiles('55z'),
    ];
    final river = parseTiles('9c 1d 7z 4b 2c 6z 3b');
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
                for (final t in river)
                  Padding(
                    padding: const EdgeInsets.all(1),
                    child: MjTileView(tile: t, width: 20),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const SpeechBubble('Mahjong!', color: Toon.yellow),
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final s in sets)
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
