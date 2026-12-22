import 'package:duel/games/still_art.dart';
import 'package:duel/games/tile_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The games' pictures are drawn once and kept as images.
void main() {
  testWidgets('one image per picture and size, shared, and made afresh after the background', (tester) async {
    Widget art(double width) => MaterialApp(
      home: Center(
        child: Row(
          children: [
            for (var i = 0; i < 2; i++)
              SizedBox(
                width: width,
                child: const FittedBox(child: FishArt()),
              ),
          ],
        ),
      ),
    );
    final before = StillArt.kept;
    await tester.pumpWidget(art(144));
    expect(StillArt.kept, before + 1, reason: 'two of the same share one');
    await tester.pumpWidget(art(144));
    expect(StillArt.kept, before + 1);
    await tester.pumpWidget(art(216));
    expect(StillArt.kept, before + 2, reason: 'drawn again for the bigger size, so it stays sharp');

    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(StillArt.kept, 1, reason: 'only what is on screen, drawn afresh');
    expect(tester.takeException(), isNull);
  });
}
