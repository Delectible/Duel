import 'dart:ui';

import 'package:duel/core/debug/diagnostics.dart';
import 'package:duel/core/online/link_stats.dart';
import 'package:duel/core/startup/launch_curtain.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the debug report says about a run: frames, start-up, the line.
void main() {
  FrameTiming frame({int build = 4, int draw = 4}) => FrameTiming(
    vsyncStart: 0,
    buildStart: 0,
    buildFinish: build * 1000,
    rasterStart: build * 1000,
    rasterFinish: (build + draw) * 1000,
    rasterFinishWallTime: (build + draw) * 1000,
  );

  setUp(() {
    Frames.reset();
    Diagnostics.lines.clear();
  });

  test('frames are counted; a frame you could see gets a line, the rest only a tally', () {
    Frames.heard([for (var i = 0; i < 58; i++) frame(), frame(build: 20), frame(build: 84, draw: 12)]);
    expect(Frames.drawn, 60);
    expect(Frames.late, 2);
    expect(Frames.veryLate, 1);
    expect(Frames.summary, '60 drawn, 2 over 16 ms, 1 over 50 ms (worst: build 84 ms, draw 12 ms)');
    expect(Diagnostics.lines.single, endsWith('slow frame: build 84 ms, draw 12 ms'));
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
