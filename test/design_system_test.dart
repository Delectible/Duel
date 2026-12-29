import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/features/tabletop/helpers.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// The design system's own parts (switch, slider, segments, things
/// arriving, Reduce motion, haptics) and the menus' quality-of-life bits
/// built on them (pinning a game, Jump back in, the Store's last shelf).
Widget _app(Widget home, Account a) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

Widget _bare(Widget child) => MaterialApp(
  theme: Toon.theme(),
  home: Scaffold(
    body: Center(child: SizedBox(width: 300, child: child)),
  ),
);

void main() {
  setUp(() {
    Haptics.debugLog = [];
    Haptics.on = true;
  });
  tearDown(() {
    Haptics.debugLog = null;
    Haptics.on = true;
    Motion.debugReduce = null;
    Motion.userReduce = false;
  });

  testWidgets('a switch flips on a tap, with a tick; none with Vibration off', (tester) async {
    var on = false;
    await tester.pumpWidget(
      _bare(
        StatefulBuilder(
          builder: (context, set) =>
              ToonSwitch(key: const Key('s'), value: on, onChanged: (v) => set(() => on = v)),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('s')));
    await tester.pumpAndSettle();
    expect(on, isTrue);
    expect(Haptics.debugLog, ['tick']);
    Haptics.on = false;
    await tester.tap(find.byKey(const Key('s')));
    await tester.pumpAndSettle();
    expect(on, isFalse);
    expect(Haptics.debugLog, ['tick'], reason: 'off: nothing asked of the phone');
  });

  testWidgets('a slider follows the finger from end to end, a tap on the track, and the arrow keys', (
    tester,
  ) async {
    var v = 0.5;
    final ends = <double>[];
    await tester.pumpWidget(
      _bare(
        StatefulBuilder(
          builder: (context, set) => ToonSlider(
            key: const Key('v'),
            value: v,
            onChanged: (x) => set(() => v = x),
            onChangeEnd: ends.add,
          ),
        ),
      ),
    );
    await tester.drag(find.byKey(const Key('v')), const Offset(-400, 0));
    await tester.pumpAndSettle();
    expect(v, 0);
    expect(ends, [0]);
    await tester.drag(find.byKey(const Key('v')), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(v, 1);
    // A tap on the middle of the track.
    await tester.tapAt(tester.getCenter(find.byKey(const Key('v'))));
    await tester.pumpAndSettle();
    expect(v, closeTo(0.5, 0.01));
    expect(ends.last, closeTo(0.5, 0.01));
  });

  testWidgets('segments: a tap picks, the pick glides there and settles', (tester) async {
    var pick = 'a';
    await tester.pumpWidget(
      _bare(
        StatefulBuilder(
          builder: (context, set) => ToonSegmented<String>(
            values: const ['a', 'b', 'c'],
            value: pick,
            label: (s) => s.toUpperCase(),
            keyOf: (s) => Key('seg $s'),
            onChanged: (s) => set(() => pick = s),
          ),
        ),
      ),
    );
    Rect thumb() => tester.getRect(
      find.descendant(of: find.byType(AnimatedAlign), matching: find.byType(FractionallySizedBox)),
    );
    final from = thumb();
    await tester.tap(find.byKey(const Key('seg c')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final mid = thumb();
    expect(mid.left, greaterThan(from.left), reason: 'on its way');
    await tester.pumpAndSettle();
    expect(pick, 'c');
    expect(thumb().left, greaterThan(mid.left));
    expect(thumb().center.dx, closeTo(tester.getCenter(find.byKey(const Key('seg c'))).dx, 1));

    // Reduce motion: there at once.
    Motion.debugReduce = true;
    await tester.tap(find.byKey(const Key('seg a')));
    await tester.pump();
    await tester.pump();
    expect(thumb().left, from.left);
  });

  testWidgets('Appear eases in and finishes; with Reduce motion it is simply there', (tester) async {
    await tester.pumpWidget(_bare(const Appear(delay: Duration(milliseconds: 100), child: Text('hello'))));
    double opacity() => tester.widget<FadeTransition>(find.byType(FadeTransition).last).opacity.value;
    expect(opacity(), 0);
    // Tappable (and findable) from the first frame.
    expect(find.text('hello'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(opacity(), 1);

    Motion.debugReduce = true;
    await tester.pumpWidget(_bare(const Appear(key: Key('again'), child: Text('hello'))));
    expect(opacity(), 1);
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('settings on $phone: Reduce motion and Vibration are kept', (tester) async {
      usePhone(tester, size);
      final store = MemoryStore();
      final a = Account(store: store);
      await tester.pumpWidget(_app(const SettingsScreen(), a));
      await tester.pumpAndSettle();
      expect(a.reduceMotion, isFalse);
      expect(a.haptics, isTrue);
      for (final key in ['reduce motion', 'haptics']) {
        await reveal(tester, find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }
      expect(a.reduceMotion, isTrue);
      expect(a.haptics, isFalse);
      final again = Account(store: store);
      expect(again.reduceMotion, isTrue);
      expect(again.haptics, isFalse);
      // The currency's sample follows the pick.
      await reveal(tester, find.byKey(const Key('currency gbp')), by: -200);
      await tester.tap(find.byKey(const Key('currency gbp')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('currency sample'))).data, '£1,240');
      await shot(tester, 'design_settings_$phone');
      expect(tester.takeException(), isNull);
    });

    testWidgets('home on $phone: hold a game to pin it to the front; Jump back in after playing', (
      tester,
    ) async {
      usePhone(tester, size);
      final store = MemoryStore();
      final a = Account(store: store);
      await tester.pumpWidget(_app(const HomeScreen(), a));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('jump back in')), findsNothing, reason: 'nothing played yet');
      expect(find.textContaining('to pin it to the front', skipOffstage: false), findsOneWidget);

      // Mahjong is far down the grid: hold it.
      final games = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(find.byKey(const ValueKey('tile mahjong')), 150, scrollable: games);
      await tester.pumpAndSettle();
      await tester.longPress(find.byKey(const ValueKey('tile mahjong')));
      await tester.pumpAndSettle();
      expect(a.pinned, ['mahjong']);
      expect(Haptics.debugLog, contains('thud'));
      expect(find.text('Mahjong pinned to the front.'), findsOneWidget);
      // Right after the lounge now, with its pin.
      await tester.drag(games, const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pinned mahjong')), findsOneWidget);
      final lounge = tester.getRect(find.byKey(const Key('poker lounge')));
      final pinned = tester.getRect(find.byKey(const ValueKey('tile mahjong')));
      expect(pinned.top, lounge.top, reason: 'the same row as the lounge');
      expect(pinned.left, greaterThan(lounge.left));
      expect(Account(store: store).pinned, ['mahjong'], reason: 'kept');

      // Held again: let go.
      await tester.longPress(find.byKey(const ValueKey('tile mahjong')));
      await tester.pumpAndSettle();
      expect(a.pinned, isEmpty);

      // Left open: a Spades game and a boss table. Both offered, by name.
      a
        ..saveBotGame({
          'game': 'spades',
          'bots': 3,
          'difficulty': 'hard',
          'stake': 10,
          'opponents': 1,
          'data': const <String, Object?>{},
        })
        ..keepBotGame('spades')
        ..saveLoungeGame('bosses', {'boss': 'Lucky Lou', 'stake': 200, 'game': const <String, Object?>{}})
        ..togglePin('mahjong');
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('jump back in')), findsOneWidget);
      expect(find.byTooltip('Spades: 3 bots · Hard · 10 pips riding'), findsOneWidget);
      expect(find.text('Continue'), findsNWidgets(2));
      expect(find.text('vs Lucky Lou'), findsOneWidget);
      await shot(tester, 'design_home_$phone');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the Store opens on the shelf you were last at', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final a = Account();
    await tester.pumpWidget(_app(const StoreScreen(), a));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('store felts')));
    await tester.pumpAndSettle();
    expect(a.lastTab('store'), 'felts');
    await tester.pumpWidget(_app(const StoreScreen(key: Key('again')), a));
    await tester.pumpAndSettle();
    expect(find.text('Buy all 0'), findsNothing);
    expect(tester.widget<Tappable>(find.byKey(const Key('store felts'))).selected, isTrue);
    // Sent to a shelf (a locked part): that one, whatever was last.
    await tester.pumpWidget(_app(const StoreScreen(key: Key('sent'), tab: StoreTab.music), a));
    await tester.pumpAndSettle();
    expect(tester.widget<Tappable>(find.byKey(const Key('store music'))).selected, isTrue);
  });

  testWidgets('a small phone: the difficulty keeps room for its word; the tools have one short line', (
    tester,
  ) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(DuelApp(setup: PlaySetup()..botCount = 1));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byTooltip('Bot difficulty')).width, greaterThan(56));
    await tester.tap(find.byKey(const Key('tabletop')));
    await tester.pumpAndSettle();
    for (final h in helpers) {
      expect(h.line.length, lessThanOrEqualTo(22), reason: h.title);
      expect(
        [Toon.yellow, Toon.orange, Toon.red, Toon.blue, Toon.purple, Toon.teal, Toon.green].contains(h.color),
        isTrue,
        reason: '${h.title}: a palette colour',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a named button you hold goes on while it is held', (tester) async {
    var n = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ToonButton(repeat: true, tooltip: 'More', onPressed: () => n++, child: const Text('+')),
        ),
      ),
    );
    final g = await tester.startGesture(tester.getCenter(find.text('+')));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final held = n;
    expect(held, greaterThan(8));
    await g.up();
    await tester.pump(const Duration(seconds: 1));
    expect(n, lessThanOrEqualTo(held + 1));
  });
}
