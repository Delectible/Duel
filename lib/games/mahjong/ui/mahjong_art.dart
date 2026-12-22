import 'dart:math';

import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:flutter/material.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import 'mahjong_tiles.dart';

/// Home's tile for Mahjong (about 84 x 64, like the others): a Red
/// Dragon, the Bam bird and five Dots fanned out, a jade back behind.
class MahjongArt extends StatelessWidget {
  const MahjongArt({super.key});

  @override
  Widget build(BuildContext context) {
    Widget tile(int? t, double angle, Offset at) => Transform.translate(
      offset: at,
      child: Transform.rotate(
        angle: angle,
        child: MjTileView(tile: t, width: 25, faceUp: t != null),
      ),
    );
    return RepaintBoundary(
      child: SizedBox(
        width: 84,
        height: 64,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            tile(null, 0.32, const Offset(27, 2)),
            tile(parseTiles('1b').single, -0.26, const Offset(-22, 3)),
            tile(parseTiles('5d').single, 0.2, const Offset(18, 0)),
            tile(mjRed, -0.04, const Offset(-2, -3)),
          ],
        ),
      ),
    );
  }
}

/// The preview's sample: a hand going for a line of the card, the line
/// above it, a discard to call.
class MahjongPreview extends StatelessWidget {
  const MahjongPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final bots = Persona.bots(3, Random(11));
    final line = duelCard.byId['runs.2']!.instances[10];
    final groups = [parseTiles('12f'), parseTiles('2220c'), parseTiles('3333c'), parseTiles('44c 0j')];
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
