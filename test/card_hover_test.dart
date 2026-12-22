import 'package:duel/core/theme/toon.dart';
import 'package:duel/core/web/desktop.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/goofspiel/ui/gops_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// Cards in your hand under a mouse and under a finger: the one hovered
/// rises (and comes to the front of the fan), nothing round it moves, a
/// card that can't be played stays put, a press sinks it, nothing sticks.
Widget _app(Widget home) => MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home);

Widget _gops() => _app(const GopsScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1));

/// Your hand's cards (their tap detectors), left to right.
List<Finder> _cards(WidgetTester tester, {bool? live}) {
  final all = find.byWidgetPredicate(
    (w) =>
        w is GestureDetector &&
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('card ') &&
        (live == null || (w.onTap != null) == live),
  );
  final each = [for (final e in all.evaluate()) find.byKey(e.widget.key!)];
  each.sort((a, b) => tester.getRect(a).left.compareTo(tester.getRect(b).left));
  return each;
}

/// Where a pointer finds [card] in a fan: its left edge.
Offset _spot(WidgetTester tester, Finder card) => tester.getTopLeft(card) + const Offset(8, 30);

Future<void> _untilYourBid(WidgetTester tester) async {
  for (var i = 0; i < 400 && _cards(tester, live: true).isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pump(const Duration(milliseconds: 1500));
  expect(_cards(tester, live: true), isNotEmpty);
}

/// How much the screen is scaled (a desktop window zooms the table).
double _zoom(WidgetTester tester) {
  final fan = find.byType(HandFan);
  return tester.getRect(fan).height / tester.getSize(fan).height;
}

/// [r], [dy] table px lower.
Matcher _moved(WidgetTester tester, Rect r, [double dy = 0]) =>
    rectMoreOrLessEquals(r.shift(Offset(0, dy * _zoom(tester))), epsilon: 0.01);

/// Every layer under the screen, in the order they're drawn.
List<Layer> _drawn(WidgetTester tester) {
  final out = <Layer>[];
  void walk(Layer l) {
    out.add(l);
    if (l is ContainerLayer) {
      for (var c = l.firstChild; c != null; c = c.nextSibling) {
        walk(c);
      }
    }
  }

  walk(tester.binding.renderViews.first.debugLayer!);
  return out;
}

/// When [card] is drawn (later = nearer the front).
int _depth(WidgetTester tester, Finder card) {
  final boundary = find.descendant(of: card, matching: find.byType(RepaintBoundary)).first;
  return _drawn(tester).indexOf(tester.renderObject(boundary).debugLayer!);
}

void main() {
  tearDown(() => Motion.debugReduce = null);

  for (final (name, size, desktop) in [
    ('hd', desktops['hd']!, true),
    ('small', phones['small']!, false),
    ('small_land', phones['small_land']!, false),
  ]) {
    testWidgets('$name: the card under the mouse rises 8 and comes forward; the rest stay', (tester) async {
      desktop ? useDesktop(tester, size) : usePhone(tester, size);
      await tester.pumpWidget(_gops());
      await _untilYourBid(tester);
      final cards = _cards(tester);
      expect(cards.length, 13);
      final before = [for (final c in cards) tester.getRect(c)];
      final fan = tester.getRect(find.byType(HandFan));
      // In a fan each card is drawn over the one to its left.
      expect(_depth(tester, cards[4]), lessThan(_depth(tester, cards[5])));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(_spot(tester, cards[4]));
      await tester.pump();
      // It eases up: part of the way first.
      await tester.pump(const Duration(milliseconds: 40));
      final part = before[4].top - tester.getRect(cards[4]).top;
      expect(part, inExclusiveRange(0, 8 * _zoom(tester)));
      await tester.pump(const Duration(milliseconds: 200));
      await shot(tester, 'hover_$name');
      for (final (i, c) in cards.indexed) {
        expect(tester.getRect(c), _moved(tester, before[i], i == 4 ? -8 : 0), reason: 'card $i');
      }
      expect(tester.getRect(find.byType(HandFan)), fan);
      // Nothing cuts the top off it.
      expect(tester.getRect(cards[4]).top, greaterThan(0));
      // In front of every other card: its whole face shows.
      for (final (i, c) in cards.indexed) {
        if (i != 4) expect(_depth(tester, c), lessThan(_depth(tester, cards[4])), reason: 'card $i');
      }
      expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.click);

      // Along to the next card (under where the lifted one is drawn): that
      // one rises, the first settles back and goes behind again.
      await mouse.moveTo(_spot(tester, cards[5]));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getRect(cards[4]), _moved(tester, before[4]));
      expect(tester.getRect(cards[5]), _moved(tester, before[5], -8));
      expect(_depth(tester, cards[4]), lessThan(_depth(tester, cards[5])));
      expect(_depth(tester, cards[5]), greaterThan(_depth(tester, cards[6])));

      // Off the hand: all as it was, and nothing still moving.
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect([for (final c in cards) tester.getRect(c)], before);
      expect(_depth(tester, cards[5]), lessThan(_depth(tester, cards[6])));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a lifted (picked) card rises the same 8 on top; clicked while hovered it stays picked', (
    tester,
  ) async {
    useDesktop(tester, desktops['hd']!);
    await tester.pumpWidget(_gops());
    await _untilYourBid(tester);
    final cards = _cards(tester);
    final rest = tester.getRect(cards[2]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(_spot(tester, cards[2]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    // Held down: 3 back down from the 8.
    await mouse.down(_spot(tester, cards[2]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(cards[2]), _moved(tester, rest, -5));
    await mouse.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Picked (18 up, as before) and still hovered (8 more).
    expect(tester.getRect(cards[2]), _moved(tester, rest, -26));
    await shot(tester, 'hover_picked_hd');
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(cards[2]), _moved(tester, rest, -18));
  });

  testWidgets('Reduce motion: the hovered card is up at once', (tester) async {
    useDesktop(tester, desktops['hd']!);
    Motion.debugReduce = true;
    await tester.pumpWidget(_gops());
    await _untilYourBid(tester);
    final cards = _cards(tester);
    final rest = tester.getRect(cards[7]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(_spot(tester, cards[7]));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(cards[7]), _moved(tester, rest, -8));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a finger: the card sinks 3 while pressed, settles, and nothing stays hovered', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(_gops());
    await _untilYourBid(tester);
    final cards = _cards(tester);
    final before = [for (final c in cards) tester.getRect(c)];
    final finger = await tester.startGesture(_spot(tester, cards[3]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await shot(tester, 'press_small');
    for (final (i, c) in cards.indexed) {
      expect(tester.getRect(c), _moved(tester, before[i], i == 3 ? 3 : 0), reason: 'card $i');
    }
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // Picked: up 18, and no 8 on top (touch never hovers).
    expect(tester.getRect(cards[3]), _moved(tester, before[3], -18));
    // Tapped again: back where it was.
    await tester.tapAt(_spot(tester, cards[3]));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect([for (final c in cards) tester.getRect(c)], before);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets("Crazy Eights: a card that doesn't fit stays down under the mouse; one that fits rises", (
    tester,
  ) async {
    useDesktop(tester, desktops['hd']!);
    await tester.pumpWidget(
      _app(const EightsScreen(bots: 1, difficulty: Difficulty.easy, pace: 0.05, seed: 1)),
    );
    for (
      var i = 0;
      i < 2000 && (_cards(tester, live: true).isEmpty || _cards(tester, live: false).isEmpty);
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
      // A turn with nothing that doesn't fit: play on to one with both.
      if (_cards(tester, live: true).isNotEmpty && _cards(tester, live: false).isEmpty) {
        await tester.tapAt(_spot(tester, _cards(tester, live: true).first));
      }
    }
    await tester.pump(const Duration(milliseconds: 500));
    final fits = _cards(tester, live: true).first, not = _cards(tester, live: false).first;
    final fitsAt = tester.getRect(fits), notAt = tester.getRect(not);
    // Cards that fit already sit 20 higher than the rest.
    expect(notAt.top - fitsAt.top, moreOrLessEquals(20 * _zoom(tester), epsilon: 0.01));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(_spot(tester, not));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getRect(not), _moved(tester, notAt));
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), isNot(SystemMouseCursors.click));
    await mouse.moveTo(_spot(tester, fits));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await shot(tester, 'hover_eights_hd');
    expect(tester.getRect(fits), _moved(tester, fitsAt, -8));
    expect(tester.getRect(not), _moved(tester, notAt));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
