import 'dart:async';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/cards/card_view.dart';
import 'package:duel/core/debug/perf.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/startup/launch_curtain.dart';
import 'package:duel/core/startup/launch_sim.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

const _frame = Duration(microseconds: 16667);
final _curtain = find.byKey(const Key('launch curtain'));
final _ghost = find.byKey(const Key('launch ghost'));

Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home);

Widget _play([VoidCallback? onTap]) => Scaffold(
  body: Center(
    child: TextButton(onPressed: onTap ?? () {}, child: const Text('Play')),
  ),
);

/// Screen px per scene unit, as the curtain works it out.
double _scale(Size s) =>
    min(s.width / (2 * LaunchSim.elbowRoom), (s.height / 2 - 8) / LaunchSim.headroom).clamp(0.4, 1.7);

/// The simulation the curtain on a [size] screen should be showing.
LaunchSim _sim(LaunchCut cut, Size size) => LaunchSim(cut)
  ..exitAt = cut.length
  ..top = size.height / 2 / _scale(size) + LaunchSim.ground
  ..height = size.height / _scale(size);

/// Where the ghost's base is on screen, and his picture's area.
(Offset, double) _ghostNow(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(_ghost);
  final m = box.getTransformTo(null);
  final base = MatrixUtils.transformPoint(m, Offset(box.size.width / 2, box.size.height * 131 / 132));
  return (base, m.storage[0] * m.storage[5] - m.storage[1] * m.storage[4]);
}

/// Every layer the curtain draws into, in order.
List<Layer> _layers(WidgetTester tester) {
  final boundary = find.ancestor(of: find.byType(Flow), matching: find.byType(RepaintBoundary)).first;
  final out = <Layer>[];
  void walk(Layer l) {
    out.add(l);
    if (l is ContainerLayer) {
      for (var c = l.firstChild; c != null; c = c.nextSibling) {
        walk(c);
      }
    }
  }

  walk(tester.renderObject(boundary).debugLayer!);
  return out;
}

void main() {
  setUp(() => Haptics.debugLog = []);
  tearDown(() {
    Haptics.debugLog = null;
    Motion.debugReduce = null;
    Toon.dark = false;
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: the ghost jumps, then the curtain lifts', (tester) async {
      usePhone(tester, size);
      var taps = 0;
      await tester.pumpWidget(_app(LaunchCurtain(child: _play(() => taps++))));
      await tester.pump(const Duration(milliseconds: 900));
      expect(_curtain, findsOneWidget);
      expect(find.byKey(const Key('launch line')), findsOneWidget);
      expect(_ghost, findsOneWidget);
      await shot(tester, 'launch_$phone');
      await tester.tap(find.text('Play'), warnIfMissed: false);
      expect(taps, 0, reason: 'no taps through the curtain');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(_curtain, findsNothing);
      await tester.tap(find.text('Play'));
      expect(taps, 1);
    });
  }

  // Every phone both ways round, a laptop, a monitor and an ultra-wide.
  final screens = {
    ...phones,
    for (final name in ['laptop_small', 'short_wide', 'fullhd', 'half_tall', 'ultrawide'])
      name: desktops[name]!,
  };
  for (final cut in LaunchCut.values) {
    for (final dark in [false, true]) {
      testWidgets('${cut.name}${dark ? ', dark' : ''}: all of it on screen at every size', (tester) async {
        for (final MapEntry(key: name, value: size) in screens.entries) {
          useDesktop(tester, size);
          Toon.dark = dark;
          await tester.pumpWidget(_app(LaunchCurtain(key: ValueKey(name), cut: cut, child: _play())));
          final screen = Offset.zero & size;
          for (var t = 0.0; t < cut.length; t += 1 / 30) {
            for (final piece in [_ghost, find.byType(CardView)]) {
              for (final e in piece.evaluate()) {
                final box = e.renderObject! as RenderBox;
                final on = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
                expect(
                  screen.contains(on.topLeft) && screen.contains(on.bottomRight),
                  isTrue,
                  reason: '$name at ${t.toStringAsFixed(2)} s: ${e.widget} at $on',
                );
              }
            }
            await tester.pump(const Duration(microseconds: 33333));
          }
          await tester.pumpAndSettle();
          expect(_curtain, findsNothing, reason: name);
          expect(tester.takeException(), isNull, reason: name);
        }
      });
    }

    testWidgets('${cut.name}: draws the simulation at the time that has passed, at any frame rate', (
      tester,
    ) async {
      const size = Size(412, 915);
      final k = _scale(size);
      // 60 a second, 120, 90, and uneven frames with a stall in them.
      final dice = Random(3);
      final rates = <String, Duration Function(int)>{
        '60': (_) => _frame,
        '120': (_) => const Duration(microseconds: 8333),
        '90': (_) => const Duration(microseconds: 11111),
        'uneven': (f) => Duration(microseconds: f == 20 ? 280000 : 3000 + dice.nextInt(30000)),
      };
      for (final MapEntry(key: rate, value: step) in rates.entries) {
        useDesktop(tester, size);
        await tester.pumpWidget(_app(LaunchCurtain(key: ValueKey(rate), cut: cut, child: _play())));
        final sim = _sim(cut, size);
        var elapsed = Duration.zero;
        for (var f = 0; _curtain.evaluate().isNotEmpty; f++) {
          sim.advanceTo(elapsed.inMicroseconds / 1e6);
          final (base, area) = _ghostNow(tester);
          final at = '$rate Hz at $elapsed';
          expect(base.dx, closeTo(size.width / 2, 0.01), reason: at);
          expect(
            base.dy,
            closeTo(size.height / 2 + (LaunchSim.ground - sim.ghostHeight) * k, 0.01),
            reason: at,
          );
          // Squash and stretch keep his area: wider by as much as he's shorter.
          expect(area, closeTo(k * k, 1e-6), reason: at);
          final d = step(f);
          elapsed += d;
          await tester.pump(d);
        }
        expect(elapsed.inMilliseconds / 1000, closeTo(sim.time, 0.3), reason: 'gone when the simulation is');
      }
    });

    testWidgets('${cut.name}: cheap to draw, and nothing asked for once it has gone', (tester) async {
      usePhone(tester, phones['pixel9pro']!);
      await tester.pumpWidget(_app(LaunchCurtain(cut: cut, child: _play())));
      await tester.pump(_frame);
      List<Object?> pictures() => [
        for (final l in _layers(tester))
          if (l is PictureLayer) l.picture,
      ];
      var kept = pictures();
      for (var f = 0; _curtain.evaluate().isNotEmpty; f++) {
        final layers = _layers(tester);
        // No fades, blurs, masks or clips to composite: flat pictures, moved.
        for (final l in layers) {
          // (Every card in Duel sits in an opacity layer for when it's
          // dimmed; at full strength it costs nothing.)
          expect(
            l is PictureLayer ||
                l is TransformLayer ||
                l.runtimeType == OffsetLayer ||
                (l is OpacityLayer && l.alpha == 255),
            isTrue,
            reason: 'a ${l.runtimeType} at frame $f',
          );
        }
        // The curtain, the shadow, five cards, the ghost, the words.
        final now = pictures();
        expect(now.length, 9, reason: 'frame $f');
        // The curtain and the cards are drawn once and only moved after.
        for (final i in [0, 2, 3, 4, 5, 6]) {
          expect(identical(now[i], kept[i]), isTrue, reason: 'picture $i redrawn at frame $f');
        }
        kept = now;
        await tester.pump(_frame);
      }
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.binding.transientCallbackCount, 0, reason: 'its ticker has stopped');
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(Haptics.debugLog, ['tick'], reason: 'one soft tick, as he lands');
      // Taken down: no ticker left behind.
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('${cut.name}: taken down half way, it leaves nothing running', (tester) async {
      await tester.pumpWidget(_app(LaunchCurtain(cut: cut, child: _play())));
      await tester.pump(const Duration(milliseconds: 300));
      expect(LaunchCurtain.covering.value, isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(LaunchCurtain.covering.value, isFalse);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('it waits for start-up (but never past the maximum), and home arrives as it lifts', (
    tester,
  ) async {
    final lines = <String>[];
    final print = debugPrint;
    debugPrint = (String? line, {int? wrapWidth}) => lines.add(line ?? '');
    final work = Completer<void>();
    Startup.begin();
    Startup.track(work.future, limit: const Duration(minutes: 1));
    // What home's tiles are: they arrive once the curtain is out of the way.
    final home = Scaffold(
      body: Appear(key: const Key('tile'), wait: LaunchCurtain.covering, child: const Text('Play')),
    );
    double shown() => tester
        .widget<FadeTransition>(
          find.descendant(of: find.byKey(const Key('tile')), matching: find.byType(FadeTransition)),
        )
        .opacity
        .value;
    await tester.pumpWidget(
      _app(LaunchCurtain(cut: LaunchCut.short, maximum: const Duration(seconds: 5), child: home)),
    );
    // Long past the short cut's own length: still up, the ghost waiting on
    // the ground, breathing.
    for (var f = 0; f < 150; f++) {
      await tester.pump(_frame);
    }
    final (waiting, _) = _ghostNow(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(_ghostNow(tester).$1, waiting, reason: 'on the ground');
    expect(LaunchCurtain.covering.value, isTrue);
    // In place behind the curtain (so the browser can draw it ahead), to
    // arrive from nothing once it lifts.
    expect(shown(), 1);
    expect(lines.where((l) => l.startsWith('startup:')), isEmpty);
    // Start-up finishes: off he goes, the tiles arriving under the hem.
    work.complete();
    await tester.pump(_frame);
    for (var f = 0; f < 16; f++) {
      await tester.pump(_frame);
    }
    expect(_curtain, findsOneWidget);
    expect(LaunchCurtain.covering.value, isFalse, reason: 'the hem has left the ground');
    expect(shown(), inExclusiveRange(0, 1), reason: 'arriving while the curtain is still passing');
    expect(_ghostNow(tester).$1.dy, lessThan(waiting.dy - 50));
    await tester.pumpAndSettle();
    debugPrint = print;
    expect(_curtain, findsNothing);
    expect(shown(), 1);
    final line = lines.singleWhere((l) => l.startsWith('startup:'));
    expect(line, contains('curtain lifts'));

    // Start-up that never finishes: the maximum.
    final stuck = Completer<void>();
    Startup.track(stuck.future, limit: const Duration(minutes: 1));
    await tester.pumpWidget(
      _app(LaunchCurtain(key: const Key('again'), maximum: const Duration(seconds: 3), child: _play())),
    );
    await tester.pump(const Duration(milliseconds: 2950));
    expect(_ghostNow(tester).$1.dy, waiting.dy, reason: 'still waiting');
    await tester.pump(const Duration(milliseconds: 700));
    expect(_curtain, findsNothing);
    stuck.complete();
    await tester.pump();
  });

  testWidgets('motion reduced: the finished picture, then a short cross-fade', (tester) async {
    Motion.debugReduce = true;
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(_app(LaunchCurtain(child: _play())));
    final fade = find.ancestor(of: find.byType(Flow), matching: find.byType(FadeTransition)).first;
    final still = _ghostNow(tester);
    // The fan is open, the word is up: nothing moves.
    for (var f = 0; f < 23; f++) {
      await tester.pump(_frame);
      expect(_ghostNow(tester), still);
      expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
    }
    await shot(tester, 'launch_calm');
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.widget<FadeTransition>(fade).opacity.value, inExclusiveRange(0.2, 0.8));
    expect(_ghostNow(tester), still);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(_curtain, findsNothing, reason: 'gone 0.7 s in');
    expect(Haptics.debugLog, isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the debug menu plays either cut again, over the app', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final account = Account(store: MemoryStore());
    expect(account.firstOpenToday(DateTime(2026, 12, 22, 9)), isTrue);
    await tester.pumpWidget(
      AccountScope(
        account: account,
        child: PlaySetupScope(
          setup: PlaySetup(),
          child: _app(
            Builder(
              builder: (context) => Scaffold(
                body: TextButton(onPressed: () => showDebugSheet(context), child: const Text('Debug')),
              ),
            ),
          ),
        ),
      ),
    );
    for (final (key, cut) in [('debug intro short', LaunchCut.short), ('debug intro full', LaunchCut.full)]) {
      await tester.tap(find.text('Debug'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_curtain, findsOneWidget);
      expect(LaunchCurtain.covering.value, isFalse, reason: 'nothing waits for a replay');
      await tester.pump(Duration(milliseconds: (cut.length * 1000).round() - 150));
      expect(_curtain, findsOneWidget, reason: 'the cut plays its length');
      await tester.pumpAndSettle();
      expect(_curtain, findsNothing);
      expect(find.byKey(const Key('debug sheet')), findsNothing);
    }
    // "Whole on next launch": today no longer counts as opened.
    await tester.tap(find.text('Debug'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('debug intro again')));
    await tester.pumpAndSettle();
    expect(account.firstOpenToday(DateTime(2026, 12, 22, 10)), isFalse);
    await tester.tap(find.byKey(const Key('debug intro again')));
    await tester.pump();
    expect(account.firstOpenToday(DateTime(2026, 12, 22, 11)), isTrue);
    expect(tester.takeException(), isNull);
  });

  test('the whole cut plays the first time each day, the short one after', () {
    final store = MemoryStore();
    final account = Account(store: store);
    expect(account.firstOpenToday(DateTime(2026, 12, 22, 8, 30)), isTrue, reason: 'the first launch ever');
    expect(account.firstOpenToday(DateTime(2026, 12, 22, 8, 31)), isFalse);
    // Kept on the device: another launch, later that day.
    expect(Account(store: store).firstOpenToday(DateTime(2026, 12, 22, 23, 59)), isFalse);
    // Past midnight by this device's clock: a new day.
    expect(Account(store: store).firstOpenToday(DateTime(2026, 12, 23, 0, 1)), isTrue);
    expect(Account(store: store).firstOpenToday(DateTime(2026, 12, 23, 18)), isFalse);
    // Quiet: it's this device's, not part of the profile that follows you.
    expect(Account(store: store).profile().toString(), isNot(contains('2026-12-23')));
  });
}
