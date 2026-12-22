import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:duel/core/cards/card_view.dart';
import 'package:duel/core/theme/ghost_mark.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel_engine/cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The picture a shared link shows in a chat (`og:image`, 1200 x 630):
/// drawn here from the app's own art (the ghost, the cards, Fredoka), so
/// it changes when they do. `SHARE_IMAGE=1 flutter test
/// test/share_image_test.dart` writes web/share.png; without it the test
/// checks the card still draws and the file in web/ is the right size.
void main() {
  const size = Size(1200, 630);

  Widget card() => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: Toon.theme(),
    home: Scaffold(
      backgroundColor: Toon.yellow,
      body: Stack(
        children: [
          // A hand, fanned, behind the ghost.
          Positioned(
            right: 150,
            top: 150,
            child: SizedBox(
              width: 300,
              height: 420,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  for (final (i, c) in ['Ts', 'Jh', 'Qs', 'Kh', 'As'].indexed)
                    Transform.rotate(
                      angle: (i - 2) * 0.27,
                      alignment: const Alignment(0, 1.6),
                      child: CardView(card: PlayingCard.parse(c), width: 190),
                    ),
                ],
              ),
            ),
          ),
          const Positioned(right: 175, top: 250, child: GhostMark(size: 250)),
          Positioned(
            left: 84,
            top: 118,
            width: 560,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Duel',
                  style: Toon.text(150, weight: FontWeight.w700, color: Toon.inkLight).copyWith(height: 1),
                ),
                const SizedBox(height: 6),
                Text(
                  'A seat’s open.',
                  style: Toon.text(62, weight: FontWeight.w700, color: Toon.inkLight).copyWith(height: 1.1),
                ),
                const SizedBox(height: 22),
                Text(
                  'Cards and dice with friends.\nOpens in your browser: no install, no sign-up.',
                  style: Toon.text(27, weight: FontWeight.w500, color: Toon.inkLight).copyWith(height: 1.3),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  testWidgets('the share card draws at 1200 x 630', (tester) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(card());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    final out = Platform.environment['SHARE_IMAGE'];
    if (out != null) {
      final image = await captureImage(tester.element(find.byType(MaterialApp)));
      final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
      File(out == '1' ? 'web/share.png' : out).writeAsBytesSync(bytes!.buffer.asUint8List());
    }
  });

  test('web/share.png is the card the tags promise: a PNG, 1200 x 630, under 300 KB', () {
    final file = File('web/share.png');
    expect(file.existsSync(), isTrue);
    final b = file.readAsBytesSync();
    int at(int i) => (b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3];
    expect([at(16), at(20)], [1200, 630]);
    expect(b.length, lessThan(300 * 1024));
    final html = File('web/index.html').readAsStringSync();
    expect(html, contains('<meta property="og:image" content="https://duel.darkroomcamera.app/share.png">'));
    expect(html, contains('<meta property="og:image:width" content="1200">'));
    expect(html, contains('<meta name="twitter:card" content="summary_large_image">'));
    expect(max(1, 1), 1);
  });
}
