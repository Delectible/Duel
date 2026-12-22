import 'package:duel/core/sound/sound.dart';
import 'package:duel/core/table/arrival.dart';
import 'package:duel/core/theme/poke.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    Sound.debugLog = [];
    Haptics.debugLog = [];
  });
  tearDown(() {
    Sound.debugLog = null;
    Haptics.debugLog = null;
    Sound.on = true;
    Haptics.on = true;
    Motion.debugReduce = null;
  });

  test('the first list is who was already here; later ones arrive once', () {
    final a = Arrivals()
      ..saw('p', []) // not loaded yet
      ..saw('p', ['me', 'sam']);
    expect(a.take('sam'), isNull);
    a
      ..saw('p', ['me', 'sam', 'kit', 'ana'])
      ..saw('p', ['me', 'sam', 'kit', 'ana']);
    expect([a.take('kit'), a.take('ana')], [0, 1]);
    expect(a.take('kit'), isNull, reason: 'told once');
    a.saw('q', ['me', 'zed']);
    expect(a.take('zed'), isNull, reason: 'another party: they were there first');
  });

  Widget list(Arrivals a, List<String> ids) {
    a.saw('p', ids);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          for (final id in ids)
            Arrives(
              a,
              id,
              key: ValueKey(id),
              child: SizedBox.square(key: Key('face $id'), dimension: 40),
            ),
        ],
      ),
    );
  }

  testWidgets('four at once land one after another: one tick, three sounds, then still', (t) async {
    final a = Arrivals();
    await t.pumpWidget(list(a, ['me']));
    expect(Sound.debugLog, isEmpty);
    await t.pumpWidget(list(a, ['me', 'a', 'b', 'c', 'd']));
    final heard = <int>[];
    for (var ms = 0; ms < 1200; ms += 10) {
      if (Sound.debugLog!.length > heard.length) heard.add(ms);
      await t.pump(const Duration(milliseconds: 10));
    }
    expect(Sound.debugLog, List.filled(3, Sfx.arrive));
    expect(heard[1] - heard[0], closeTo(160, 20));
    expect(heard[2] - heard[1], closeTo(160, 20));
    expect(Haptics.debugLog, ['tick']);
    expect(t.binding.transientCallbackCount, 0);
    // Built again (the phone turned): nobody arrives twice.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(list(a, ['me', 'a', 'b', 'c', 'd']));
    await t.pumpAndSettle();
    expect(Sound.debugLog, hasLength(3));
  });

  testWidgets('reduced motion: no bounce; sound and vibration keep to their own switches', (t) async {
    Motion.debugReduce = true;
    final a = Arrivals();
    await t.pumpWidget(list(a, ['me']));
    await t.pumpWidget(list(a, ['me', 'a']));
    expect(t.binding.transientCallbackCount, 0);
    expect((Sound.debugLog, Haptics.debugLog), (hasLength(1), hasLength(1)));
    Sound.on = false;
    Haptics.on = false;
    await t.pumpWidget(list(a, ['me', 'a', 'b']));
    expect((Sound.debugLog, Haptics.debugLog), (hasLength(1), hasLength(1)));
  });

  testWidgets('a poke hops once and is still again; the pond ripples only when it is just water', (t) async {
    var fished = 0;
    Widget app({required bool yours}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          const PokeGhost(size: 60),
          Ripples(onTap: yours ? () => fished++ : null, child: const SizedBox(width: 150, height: 96)),
        ],
      ),
    );
    await t.pumpWidget(app(yours: false));
    await t.pumpAndSettle();
    await t.tap(find.byType(PokeGhost));
    await t.pump();
    expect(t.binding.transientCallbackCount, greaterThan(0));
    await t.pumpAndSettle();
    expect(Haptics.debugLog, ['tick']);
    await t.tap(find.byType(Ripples));
    await t.pump();
    expect(t.binding.transientCallbackCount, greaterThan(0));
    await t.pumpAndSettle();
    await t.pumpWidget(app(yours: true));
    await t.tap(find.byType(Ripples));
    expect(fished, 1);
    await t.pump();
    expect(t.binding.transientCallbackCount, 0);
    Motion.debugReduce = true;
    await t.pumpWidget(app(yours: false));
    await t.tap(find.byType(Ripples));
    await t.tap(find.byType(PokeGhost));
    await t.pump();
    expect(t.binding.transientCallbackCount, 0);
  });
}
