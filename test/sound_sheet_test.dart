import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/sound/sound.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/core/theme/desktop.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('sound sheet on $phone: music and sound mid game', (tester) async {
      usePhone(tester, size);
      final a = Account();
      await tester.pumpWidget(
        AccountScope(
          account: a,
          child: PlaySetupScope(
            setup: PlaySetup(),
            child: MaterialApp(
              theme: Toon.theme(),
              home: Scaffold(
                body: SafeArea(
                  child: GameTopBar(
                    title: 'Crazy Eights',
                    subtitle: 'Your turn',
                    onLeave: () {},
                    guide: const [],
                    stage: () => null,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('sound sheet')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('music menu')), findsOneWidget);

      // Sound effects off and on, and their volume.
      final was = a.sound;
      await tester.tap(find.byKey(const Key('sound')));
      await tester.pump();
      expect(a.sound, !was);
      if (!a.sound) {
        await tester.tap(find.byKey(const Key('sound')));
        await tester.pump();
      }
      await tester.ensureVisible(find.byKey(const Key('volume')));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const Key('volume')), const Offset(-400, 0));
      await tester.pump();
      expect(a.volume, 0);

      // Pick a track, then its volume.
      await tester.tap(find.byKey(const Key('music menu')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('music tiki')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('music tiki')));
      await tester.pumpAndSettle();
      expect(a.music, Track.tiki);
      await shot(tester, 'sound_sheet');
      await tester.ensureVisible(find.byKey(const Key('music volume')));
      await tester.pumpAndSettle();
      await tester.drag(find.byKey(const Key('music volume')), const Offset(400, 0));
      await tester.pump();
      expect(a.musicVolume, 1);
      await tester.pumpWidget(const SizedBox());
    });
  }

  // 71.12: the music button sits up by Help in every game, upright, on its
  // side and on a desktop (poker had it among the table's stats).
  for (final MapEntry(key: name, value: size) in {...phones, 'hd': desktops['hd']!}.entries) {
    for (final (game, screen) in [
      ('poker', const PokerScreen(bots: 5, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
      ('eights', const EightsScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ]) {
      testWidgets('music by Help: $game, $name', (tester) async {
        if (name == 'hd') {
          useDesktop(tester, size);
        } else {
          usePhone(tester, size);
        }
        await tester.pumpWidget(
          AccountScope(
            account: Account(),
            child: PlaySetupScope(
              setup: PlaySetup(),
              child: MaterialApp(
                theme: Toon.theme(),
                builder: (context, child) => Zoom.app(child: child!),
                home: screen,
              ),
            ),
          ),
        );
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        final music = tester.getRect(find.byKey(const Key('sound sheet')));
        final help = tester.getRect(find.byKey(const Key('guide')));
        expect((music.center.dy - help.center.dy).abs(), lessThan(4), reason: 'same row');
        expect(help.left - music.right, inInclusiveRange(0, 16), reason: 'just before Help');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
