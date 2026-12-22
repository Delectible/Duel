import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/sound/sound.dart';
import 'package:duel/core/theme/context_menu.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/settings/sound_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// Menus are placed once and only uncovered; boxes that fold never close
/// over an empty space (Luca's report on the music picker, 77).
void main() {
  Widget app(Account a, Widget home) => AccountScope(
    account: a,
    child: PlaySetupScope(
      setup: PlaySetup(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Toon.theme(),
        home: Scaffold(backgroundColor: Toon.paper, body: home),
      ),
    ),
  );

  /// Where [f] is on every frame while the menu opens.
  Future<Set<Rect>> opening(WidgetTester tester, Finder f, String name) async {
    final seen = <Rect>{};
    for (var i = 0; i < 20; i++) {
      seen.add(tester.getRect(f));
      if (i == 4 || i == 8) await shot(tester, '${name}_open$i');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await shot(tester, name);
    return seen;
  }

  for (final (phone, size) in [for (final e in phones.entries) (e.key, e.value)]) {
    testWidgets('music in the game sheet, $phone: opens in place, nothing old left on Off', (tester) async {
      usePhone(tester, size);
      final a = Account()..music = Track.tiki;
      await tester.pumpWidget(app(a, const Center(child: SoundButton())));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SoundButton));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('music menu'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pump();
      final on = find.byKey(const Key('music tiki'));
      final seen = await opening(tester, on, 'menu_music_$phone');
      expect(seen, hasLength(1), reason: 'it never moves while it opens');
      final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(screen.contains(seen.single.center), isTrue, reason: 'what\'s on is in view');

      await tester.ensureVisible(find.byKey(const Key('music off')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('music off')));
      await tester.pump();
      expect(a.music, isNull);
      // The slider stays, fading, until its box has shut.
      final volume = find.byKey(const Key('music volume'));
      final fold = find.ancestor(of: volume, matching: find.byType(Fold));
      final full = tester.getSize(fold).height;
      var last = full;
      for (var i = 0; i < 30 && volume.evaluate().isNotEmpty; i++) {
        final h = tester.getSize(fold).height;
        expect(h, lessThanOrEqualTo(last));
        last = h;
        if (i == 3 || i == 6) await shot(tester, 'menu_music_${phone}_off$i');
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(volume, findsNothing);
      expect(last, lessThan(full * 0.1), reason: 'no empty box closing');
      expect(on, findsNothing);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  for (final at in [Alignment.topRight, Alignment.bottomRight, Alignment.bottomLeft, Alignment.center]) {
    testWidgets('a ⋮ menu at $at opens in place, on the screen', (tester) async {
      usePhone(tester, phones['pixel9pro']!);
      var rolled = 0;
      await tester.pumpWidget(
        app(
          Account(),
          Align(
            alignment: at,
            child: MoreButton(
              items: () => [
                ContextItem('Dice', icon: Icons.casino_rounded, onTap: () => rolled++),
                ContextItem('Leave', icon: Icons.logout_rounded, danger: true, onTap: () {}),
                const ContextItem('Undo', icon: Icons.undo_rounded),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byType(MoreButton));
      await tester.pump();
      expect(await opening(tester, find.text('Dice'), 'menu_more_${at.x}_${at.y}'), hasLength(1));
      for (final label in ['Dice', 'Leave', 'Undo']) {
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      await tester.tap(find.text('Dice'));
      await tester.pumpAndSettle();
      expect(rolled, 1);
      expect(find.text('Leave'), findsNothing);
      // Tapping away closes it and picks nothing.
      await tester.tap(find.byType(MoreButton));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 300));
      await tester.pumpAndSettle();
      expect(find.text('Leave'), findsNothing);
      expect(rolled, 1);
    });
  }

  testWidgets('turning the phone closes an open menu', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(
      app(
        Account(),
        Center(
          child: MoreButton(items: () => [ContextItem('Dice', onTap: () {})]),
        ),
      ),
    );
    await tester.tap(find.byType(MoreButton));
    await tester.pumpAndSettle();
    tester.view.physicalSize = tester.view.physicalSize.flipped;
    await tester.pumpAndSettle();
    expect(find.text('Dice'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with motion reduced a fold is simply shut', (tester) async {
    Motion.debugReduce = true;
    addTearDown(() => Motion.debugReduce = null);
    await tester.pumpWidget(app(Account(), const Fold(child: Text('in it'))));
    await tester.pumpWidget(app(Account(), const Fold(child: null)));
    await tester.pump();
    expect(find.text('in it'), findsNothing);
  });
}
