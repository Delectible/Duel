import 'dart:io';
import 'dart:ui' as ui;

import 'package:duel/core/games/store_achievements.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Draws the achievements' icons. With ACHIEVEMENTS=dir set, writes them
/// there (512 x 512, on nothing) with the two CSV files Play Console
/// imports; `tool/games/play_zip.sh` makes the zip.
void main() {
  test('every achievement has its icon and its line', () async {
    final out = Platform.environment['ACHIEVEMENTS'];
    final dir = out == null ? null : (Directory(out)..createSync(recursive: true));
    final lines = <String>[], icons = <String>[];
    for (final (i, a) in StoreAchievement.all.indexed) {
      final recorder = ui.PictureRecorder();
      drawAchievement(Canvas(recorder), a);
      final image = await recorder.endRecording().toImage(512, 512);
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      expect(png.length, inInclusiveRange(2000, 1000000), reason: a.id);
      lines.add(
        '${a.title},${a.text},False,,${a.hidden ? 'Hidden' : 'Revealed'},${a.points},${(i + 1) * 10}',
      );
      icons.add('${a.title},${a.id}.png');
      if (dir != null) File('${dir.path}/${a.id}.png').writeAsBytesSync(png);
    }
    expect(lines.every((l) => l.split(',').length == 7), isTrue);
    if (dir == null) return;
    File('${dir.path}/AchievementsMetadata.csv').writeAsStringSync('${lines.join('\n')}\n');
    File('${dir.path}/AchievementsIconMappings.csv').writeAsStringSync('${icons.join('\n')}\n');
  });
}

/// A chip in Duel's look with the achievement's sign on it.
void drawAchievement(Canvas canvas, StoreAchievement a) {
  const middle = Offset(256, 250), ink = Color(0xFF2B2D42);
  final dark = a.hidden;
  final face = dark ? ink : a.tint;
  Paint fill(Color c) => Paint()..color = c;
  canvas
    ..drawCircle(middle.translate(0, 14), 232, fill(ink))
    ..drawCircle(middle, 232, fill(ink))
    ..drawCircle(middle, 214, fill(face))
    ..drawCircle(
      middle,
      178,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..color = Colors.white.withValues(alpha: dark ? 0.25 : 0.55),
    );
  void sign(Color color, Offset by) {
    final text = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(a.icon.codePoint),
        style: TextStyle(fontFamily: a.icon.fontFamily, fontSize: 236, color: color, height: 1),
      ),
    )..layout();
    text
      ..paint(canvas, middle + by - Offset(text.width / 2, text.height / 2))
      ..dispose();
  }

  if (!dark) sign(ink, const Offset(0, 9));
  sign(dark ? Toon.yellow : Colors.white, Offset.zero);
}
