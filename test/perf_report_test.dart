import 'dart:ui';

import 'package:duel/core/debug/diagnostics.dart';
import 'package:duel/core/debug/frames.dart';
import 'package:duel/core/online/doing.dart';
import 'package:duel/core/online/link_stats.dart';
import 'package:duel/core/startup/launch_curtain.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the debug report says about a run: frames, start-up, the line.
void main() {
  FrameTiming frame({int build = 4, int draw = 4, int wait = 0}) => FrameTiming(
    vsyncStart: 0,
    buildStart: wait * 1000,
    buildFinish: (wait + build) * 1000,
    rasterStart: (wait + build) * 1000,
    rasterFinish: (wait + build + draw) * 1000,
    rasterFinishWallTime: (wait + build + draw) * 1000,
  );

  setUp(() {
    Frames.reset();
    Frames.debugHz = 60;
    Frames.onScreen('home');
    Diagnostics.lines.clear();
  });

  test('frames are counted; a frame you could see gets a line, the rest only a tally', () {
    Frames.heard([for (var i = 0; i < 58; i++) frame(), frame(build: 20), frame(build: 84, draw: 12)]);
    expect(Frames.drawn, 60);
    expect(Frames.late, 2);
    expect(Frames.veryLate, 1);
    expect(
      Frames.summary,
      '60 drawn at 60 Hz, 2 late (over 16.7 ms), 2 over 16 ms, 1 over 50 ms '
      '(worst: build 84 ms, draw 12 ms, waiting 0 ms)',
    );
    expect(Diagnostics.lines.single, endsWith('slow frame: build 84 ms, draw 12 ms · home, opening'));
  });

  test('late goes by the screen: 10 ms is fine at 60 Hz, late at 120', () {
    Frames.heard([frame(build: 10)]);
    expect(Frames.late, 0);
    Frames.debugHz = 120;
    Frames.heard([frame(build: 10), frame(draw: 9), frame(wait: 30), frame()]);
    expect(Frames.late, 3);
    expect(Frames.veryLate, 0);
    expect(Frames.byScreen(), [
      'home, opening: 5 frames, 3 late (build 1, draw 1, waiting 1); '
          '95 in 100 under: build 10.5 draw 9.5 ms; worst: build 10.0 draw 9.0 waiting 30.0 ms',
    ]);
  });

  test("the browser's rate, from the gaps between frames (missed ones and all)", () {
    expect(Frames.rateFrom([for (var i = 0; i < 20; i++) 8333]), isNull, reason: 'too few to say');
    expect(Frames.rateFrom([for (var i = 0; i < 100; i++) i % 3 == 0 ? 16700 : 8333]), 120);
    expect(Frames.rateFrom([for (var i = 0; i < 100; i++) 16600 + i]), 60);
  });

  testWidgets('each screen has a tally of its own, named after it', (tester) async {
    addTearDown(() => Doing.observer.onTop = null);
    Frames.start();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [Doing.observer],
        home: const Scaffold(body: Text('a')),
      ),
    );
    await tester.pump();
    expect(Frames.now.$1, 'home');
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => const TryScreen())).ignore();
    await tester.pumpAndSettle();
    expect(Frames.now, ('TryScreen', Phase.opening));
    nav.pop();
    await tester.pumpAndSettle();
    expect(Frames.now.$1, 'home');
  });

  test('a rough patch writes one line, not hundreds', () {
    for (var i = 0; i < 50; i++) {
      Frames.heard([frame(draw: 70), frame(draw: 90)]);
    }
    expect(Frames.veryLate, 100);
    expect(Diagnostics.lines, hasLength(1));
    expect(Diagnostics.lines.single, contains('slow frames (2): build 4 ms, draw 90 ms'));
  });

  test('start-up: each step with how long after main() began, in order', () async {
    Startup.begin();
    Startup.mark('account');
    await Startup.timed('online', Future<void>.delayed(const Duration(milliseconds: 20)));
    await Startup.timed('sounds', Future<void>.error('no audio')).catchError((Object _) {});
    final steps = Startup.times.split(' · ');
    expect([for (final s in steps) s.split(' ').first], ['account', 'online', 'sounds']);
    final online = int.parse(RegExp(r'online (\d+) ms').firstMatch(Startup.times)!.group(1)!);
    expect(online, greaterThanOrEqualTo(15));
  });

  test('the line: calls, second tries, failures, answer times, live documents', () {
    final s = LinkStats()
      ..calls = 12
      ..retried = 2
      ..failed = 1
      ..took(const Duration(milliseconds: 100))
      ..took(const Duration(milliseconds: 300))
      ..listen()
      ..listen()
      ..unlisten();
    expect(
      s.summary,
      '12 calls (2 second tries, 1 not through), 0 wake-up pings, answers 200 ms on average, slowest 300 ms; '
      'listening to 1 live documents (most at once: 2)',
    );
  });

  testWidgets('Pending: the dots hop where the label was, and the button keeps its size', (tester) async {
    final on = ValueNotifier(false);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: ValueListenableBuilder<bool>(
            valueListenable: on,
            builder: (context, v, _) => ToonButton(
              key: const Key('b'),
              onPressed: v ? null : () {},
              child: Pending(on: v, child: const Text('Start a party')),
            ),
          ),
        ),
      ),
    );
    final size = tester.getSize(find.byKey(const Key('b')));
    expect(find.byKey(const Key('pending')), findsNothing);
    on.value = true;
    await tester.pump();
    expect(find.byKey(const Key('pending')), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('b'))), size);
    expect(find.text('Start a party').hitTestable(), findsNothing, reason: 'hidden while it waits');
    on.value = false;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pending')), findsNothing);
  });
}

class TryScreen extends StatelessWidget {
  const TryScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('b'));
}
