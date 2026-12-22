import 'package:duel/core/theme/page_change.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every page on its way in or out, drawn (not hidden under paper).
int _drawn(WidgetTester tester) => tester
    .renderObjectList<RenderPagePass>(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_PagePass', skipOffstage: false),
    )
    .where(_childLayer)
    .length;

bool _childLayer(RenderPagePass r) {
  final layer = r.child!.debugLayer;
  return layer != null && layer.attached;
}

/// Layers that make the phone draw off to the side.
int _offToTheSide(WidgetTester tester) {
  var n = 0;
  void walk(Layer? l) {
    if ((l is OpacityLayer && l.alpha! < 255) || l is ShaderMaskLayer || l is BackdropFilterLayer) n++;
    if (l is ContainerLayer) {
      for (var c = l.firstChild; c != null; c = c.nextSibling) {
        walk(c);
      }
    }
  }

  walk(tester.binding.renderViews.first.debugLayer);
  return n;
}

void main() {
  Widget page(String name, {VoidCallback? onTap}) => Scaffold(
    body: Center(
      child: TextButton(onPressed: onTap, child: Text(name)),
    ),
  );

  Future<NavigatorState> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(theme: Toon.theme(), home: page('one')));
    return tester.state<NavigatorState>(find.byType(Navigator));
  }

  testWidgets('one page at a time, nothing drawn off to the side, there and back', (tester) async {
    final nav = await open(tester);
    var taps = 0;
    nav.push(MaterialPageRoute<void>(builder: (_) => page('two', onTap: () => taps++))).ignore();
    await tester.pump();
    var frames = 0;
    while (tester.hasRunningAnimations) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(_offToTheSide(tester), 0, reason: 'frame $frames there');
      expect(_drawn(tester), lessThanOrEqualTo(1), reason: 'frame $frames there');
      frames++;
    }
    expect(frames, inInclusiveRange(15, 22));
    expect(tester.getCenter(find.text('two')).dx, 400);
    await tester.tap(find.text('two'));
    expect(taps, 1);
    nav.pop();
    await tester.pump();
    frames = 0;
    while (tester.hasRunningAnimations && frames < 60) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(_offToTheSide(tester), 0, reason: 'frame $frames back');
      expect(_drawn(tester), lessThanOrEqualTo(1), reason: 'frame $frames back');
      frames++;
    }
    expect(find.text('two'), findsNothing);
    expect(tester.getCenter(find.text('one')).dx, 400);
    expect(_drawn(tester), 1);
  });

  testWidgets('back while it is still opening: turns round without a jump', (tester) async {
    final nav = await open(tester);
    nav.push(MaterialPageRoute<void>(builder: (_) => page('two'))).ignore();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    final before = tester.getCenter(find.text('two')).dx;
    nav.pop();
    await tester.pump();
    expect(tester.getCenter(find.text('two')).dx, moreOrLessEquals(before, epsilon: 1));
    await tester.pumpAndSettle();
    expect(find.text('two'), findsNothing);
    expect(tester.getCenter(find.text('one')).dx, 400);
  });
}
