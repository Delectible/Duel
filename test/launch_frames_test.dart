import 'dart:io';
import 'dart:ui' as ui;

import 'package:duel/core/startup/launch_curtain.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// For looking at the launch animation frame by frame (not a check):
/// `FRAMES=dir flutter test test/launch_frames_test.dart` saves every
/// frame of both cuts at 60 a second, on a phone upright, on its side and
/// in a desktop window, as `dir/<cut>_<screen>/f000.png`… (FRAMES_DARK=1:
/// in dark mode). Without FRAMES it does nothing.
void main() {
  final dir = Platform.environment['FRAMES'];
  final dark = Platform.environment['FRAMES_DARK'] == '1';
  const screens = {
    'phone': Size(412, 915),
    'side': Size(915, 412),
    'small_side': Size(740, 360),
    'desktop': Size(1920, 1080),
  };
  for (final cut in LaunchCut.values) {
    for (final MapEntry(key: screen, value: size) in screens.entries) {
      testWidgets('${cut.name} on $screen', (tester) async {
        useDesktop(tester, size);
        Toon.dark = dark;
        addTearDown(() => Toon.dark = false);
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: Toon.theme(),
              home: LaunchCurtain(cut: cut, line: 'Shuffling the deck', child: const _Home()),
            ),
          ),
        );
        final out = Directory('$dir/${cut.name}_$screen')..createSync(recursive: true);
        for (var f = 0; find.byKey(const Key('launch curtain')).evaluate().isNotEmpty && f < 400; f++) {
          final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage();
          final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
          File('${out.path}/f${'$f'.padLeft(3, '0')}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
          await tester.pump(const Duration(microseconds: 16667));
        }
        await tester.pumpAndSettle();
      }, skip: dir == null);
    }
  }
}

/// Something like home under the curtain: a bar and a grid of tiles that
/// arrive as it lifts.
class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Toon.paper,
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Duel', style: Toon.text(34, weight: FontWeight.w700)),
            const SizedBox(height: 12),
            Expanded(
              child: GridView.count(
                crossAxisCount: (MediaQuery.sizeOf(context).width / 190).floor().clamp(2, 8),
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < 24; i++)
                    Appear(
                      delay: Duration(milliseconds: 40 * (i < 8 ? i : 8)),
                      wait: LaunchCurtain.covering,
                      child: DecoratedBox(
                        decoration: Toon.box(
                          [Toon.red, Toon.blue, Toon.green, Toon.purple][i % 4],
                          radius: 18,
                          shadow: 4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
