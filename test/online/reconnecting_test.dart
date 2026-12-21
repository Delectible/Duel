import 'package:duel/core/online/reconnecting.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared connection chip: nothing for a hiccup, "Reconnecting…" for
/// real trouble, "Back online" once, and nothing ticking while all is well.
void main() {
  final on = ValueNotifier(false);
  setUp(() => on.value = false);

  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: on,
              builder: (context, v, _) => ReconnectingBar(on: v),
            ),
          ],
        ),
      ),
    ),
  );

  final down = find.byKey(const Key('reconnecting'));
  final back = find.byKey(const Key('back online'));

  testWidgets('all well: nothing in the tree, and no frame is ever asked for', (tester) async {
    await show(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(down, findsNothing);
    expect(find.byType(ToonSpinner), findsNothing);
    for (var i = 0; i < 20; i++) {
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'a still screen stays still');
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('a hiccup shorter than the grace never shows, nor thanks you after', (tester) async {
    await show(tester);
    on.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(down, findsNothing);
    on.value = false;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(down, findsNothing);
    expect(back, findsNothing);
    await tester.pump(const Duration(seconds: 3));
    expect(down, findsNothing, reason: 'the grace timer was let go');
  });

  testWidgets('real trouble: Reconnecting… eases in, then Back online, then gone and still', (tester) async {
    await show(tester);
    on.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));
    await tester.pump();
    expect(down, findsOneWidget);
    expect(find.text('Reconnecting…'), findsOneWidget);
    expect(find.byType(ToonSpinner), findsOneWidget);
    // Easing in: not fully there on its first frame.
    final fade = tester.widget<FadeTransition>(
      find.ancestor(of: down, matching: find.byType(FadeTransition)).first,
    );
    expect(fade.opacity.value, lessThan(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(fade.opacity.value, 1);

    on.value = false;
    await tester.pump();
    expect(back, findsOneWidget);
    expect(find.text('Back online'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(down, findsNothing, reason: 'the spinner left with its chip');
    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('trouble again while it says Back online: straight back, no second wait', (tester) async {
    await show(tester);
    on.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    on.value = false;
    await tester.pump();
    expect(back, findsOneWidget);
    on.value = true;
    await tester.pump();
    await tester.pump();
    expect(down, findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(down, findsOneWidget, reason: 'the thanks timer did not hide it');
  });

  testWidgets('it never takes a tap from what is under it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++),
              ),
              const ReconnectingBar(on: true, top: 0),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tapAt(tester.getCenter(down));
    expect(taps, 1);
  });

  testWidgets('reduced motion: it is simply there, dots still', (tester) async {
    Motion.debugReduce = true;
    addTearDown(() => Motion.debugReduce = null);
    await show(tester);
    on.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump();
    expect(down, findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0, reason: 'nothing animates');
  });

  testWidgets('closed mid-trouble: no timer outlives the screen', (tester) async {
    await show(tester);
    on.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox());
    // (The test fails by itself on a timer still pending at its end.)
  });
}
