import 'dart:convert';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/mahjong/ui/mahjong_controller.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'mahjong_screen_test.dart' show controllerOf, has;

Widget app({
  int seed = 1,
  int hands = 1,
  MjOptions? options = const MjOptions(),
  Account? account,
  double pace = 0,
}) {
  final home = MahjongScreen(
    difficulty: Difficulty.normal,
    pace: pace,
    seed: seed,
    hands: hands,
    options: options,
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: Toon.theme(),
    home: account == null ? home : AccountScope(account: account, child: home),
  );
}

Finder tileOf(MahjongController c, bool Function(RackTile) which) =>
    find.byKey(ValueKey('tile ${c.rack.firstWhere(which).id}'));

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
}

/// To the first thing you do: the walkthrough closed, the start run.
Future<MahjongController> start(WidgetTester tester, {bool skip = false}) async {
  await tester.pump(const Duration(milliseconds: 50));
  if (has(const Key('intro ok'))) {
    await tester.tap(find.byKey(const Key('intro ok')));
    await tester.pump(const Duration(milliseconds: 50));
  }
  final c = controllerOf(tester);
  for (var i = 0; i < 400 && c.stage == MjStage.opening; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
  if (skip && has(const Key('skip'))) {
    await tester.tap(find.byKey(const Key('skip')));
    await tester.pumpAndSettle();
  }
  return c;
}

/// One thing a careful player would do now, by taps alone (a Hard bot
/// chooses what). False when there was nothing to do.
Future<bool> act(WidgetTester tester, MahjongController c, MahjongBot brain, {bool again = true}) async {
  final g = c.game;
  if (has(const Key('intro ok'))) {
    await tester.tap(find.byKey(const Key('intro ok')));
    return true;
  }
  switch (c.stage) {
    case MjStage.charleston:
      if (has(const Key('go on'))) {
        await tapKey(tester, again ? 'go on' : 'stop');
      } else if (has(const Key('courtesy 0'))) {
        await tapKey(tester, 'courtesy ${brain.courtesyWant(g, 0)}');
      } else if (c.picking) {
        final want = g.phase == MjPhase.courtesyPass ? brain.courtesyTiles(g, 0) : brain.passTiles(g, 0);
        final left = [...want];
        for (final id in c.picked) {
          left.remove(c.rack.firstWhere((r) => r.id == id).tile);
        }
        if (left.isEmpty) {
          await tapKey(tester, 'pass');
        } else {
          await tester.tap(tileOf(c, (r) => r.tile == left.first && !c.picked.contains(r.id)));
        }
      } else {
        return false;
      }
    case MjStage.calling:
      final call = brain.claim(g, 0);
      if (call != null && c.calls.contains(call)) {
        await tapKey(tester, call.mahjong ? 'mahjong' : 'call ${call.size}');
      } else {
        await tapKey(tester, 'let go');
      }
    case MjStage.playing:
      if (!c.yourTurn) return false;
      final m = brain.turn(g, 0);
      switch (m['k']) {
        case 'w':
          await tapKey(tester, 'mahjong');
        case 'j':
          await tapKey(tester, 'swap ${m['s']} ${m['e']}');
        default:
          final tile = tileOf(c, (r) => r.tile == m['t']);
          await tester.tap(tile);
          await tester.pump(const Duration(milliseconds: 20));
          await tester.tap(tile);
      }
    case MjStage.handOver:
      if (!has(const Key('next hand'))) return false;
      await tester.pump(const Duration(milliseconds: 500));
      await tapKey(tester, 'next hand');
    case MjStage.opening || MjStage.over:
      return false;
  }
  return true;
}

/// Plays until [done] (or the end card).
Future<void> play(
  WidgetTester tester,
  MahjongController c, {
  bool Function()? done,
  bool again = true,
  int frames = 30000,
  void Function()? each,
}) async {
  final brain = MahjongBot(difficulty: Difficulty.hard, rng: Random(7));
  for (var i = 0; i < frames; i++) {
    // Everything lands before the next tap (the bots take their turns
    // meanwhile).
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    each?.call();
    if (done?.call() ?? false) return;
    if (has(const Key('again'))) return;
    await act(tester, c, brain, again: again);
  }
  fail('the game did not get there');
}

void main() {
  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('Mahjong on $phone: a whole game by taps, every tile accounted for', (tester) async {
      usePhone(tester, size);
      await tester.pumpWidget(app(seed: 11 + phones.keys.toList().indexOf(phone), hands: 2));
      final c = await start(tester);
      expect(c.stage, MjStage.charleston);
      var most = 0;
      await play(
        tester,
        c,
        each: () {
          final g = c.game;
          if (c.stage != MjStage.opening && !g.passingPhase) {
            expect(g.tilesInPlay, mjSetSize);
            expect(c.rack.map((r) => r.tile).toList()..sort(), [...g.concealed[0]]..sort());
          }
          most = max(most, g.discards.length);
        },
      );
      expect(c.game.isOver, isTrue);
      expect(c.game.results.length, 2);
      expect(most, greaterThan(20));
      expect(find.byKey(const Key('again')), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await shot(tester, 'mahjong_end_$phone');
      expect(tester.takeException(), isNull);
      // And again.
      await tester.tap(find.byKey(const Key('again')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(c.game.isOver, isFalse);
      expect(c.game.results, isEmpty);
    });
  }

  testWidgets('the Charleston: three right, across, left; a vote; a second; a courtesy pass', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(app(seed: 4));
    final c = await start(tester);
    final g = c.game;
    expect(g.phase, MjPhase.passing);
    expect(find.textContaining('pass 1 of 3'), findsOneWidget);
    expect(find.text('Pass right'), findsWidgets);

    // Not before three are picked.
    expect(c.whyNotPass, 'Pick three tiles first.');
    await tester.tap(find.byKey(const Key('pass')), warnIfMissed: false);
    await tester.pump();
    expect(g.passNo, 0);
    expect(find.text('Pick three tiles first.'), findsOneWidget);

    // A fourth pick puts the first one back.
    final plain = [
      for (final r in c.rack)
        if (!isJoker(r.tile)) r.id,
    ];
    for (final id in plain.take(4)) {
      await tester.tap(find.byKey(ValueKey('tile $id')));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(c.picked, plain.sublist(1, 4));
    final going = [for (final id in c.picked) c.rack.firstWhere((r) => r.id == id).tile];
    await tester.tap(find.byKey(const Key('pass')));
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpAndSettle();
    expect(g.passNo, 1);
    expect(c.rack.length, g.concealed[0].length);
    expect(c.fresh.length, 3, reason: 'the three that came are marked');
    expect(c.freshFrom, 3, reason: 'from the left when you pass right');
    expect(g.concealed[1], containsAll(going));

    final brain = MahjongBot(difficulty: Difficulty.normal, rng: Random(1));
    await play(tester, c, done: () => g.phase == MjPhase.voting && has(const Key('go on')));
    expect(find.text('Once more round?'), findsOneWidget);
    await shot(tester, 'mahjong_vote_small');
    // Everyone has to agree: play on until the table settles it.
    await tester.tap(find.byKey(const Key('go on')));
    await tester.pumpAndSettle();
    if (g.phase == MjPhase.passing) {
      expect(g.passNo, 3);
      expect(find.text('Pass left'), findsWidgets);
      await play(tester, c, done: () => g.passNo == 5 && c.picking);
      // The last pass may be blind: one of yours, two unseen.
      expect(g.blindAllowed, isTrue);
      await tester.tap(find.byKey(ValueKey('tile ${c.rack.firstWhere((r) => !isJoker(r.tile)).id}')));
      await tester.pump(const Duration(milliseconds: 30));
      expect(find.text('Pass 1 + 2 blind'), findsOneWidget);
      await shot(tester, 'mahjong_blind_small');
      await tester.tap(find.byKey(const Key('pass')));
      await tester.pumpAndSettle();
    }
    expect(g.phase, MjPhase.courtesy);
    expect(find.text('Courtesy pass'), findsOneWidget);
    await shot(tester, 'mahjong_courtesy_small');
    await tester.tap(find.byKey(const Key('courtesy 2')));
    await tester.pumpAndSettle();
    final n = g.courtesy[0];
    if (g.phase == MjPhase.courtesyPass) {
      expect(c.pickCount, n);
      await play(tester, c, done: () => !g.passingPhase);
    }
    expect(g.passingPhase, isFalse);
    expect(c.stage, MjStage.playing);
    expect(g.tilesInPlay, mjSetSize);
    expect(brain.difficulty, Difficulty.normal);
    expect(tester.takeException(), isNull);
  });

  testWidgets('jokers are never passed', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(app(seed: 2));
    final c = await start(tester);
    // A joker in your hand, whatever the deal.
    final g = c.game;
    if (!g.concealed[0].any(isJoker)) {
      final at = g.wall.indexWhere(isJoker);
      final mine = g.concealed[0].removeLast();
      g.concealed[0].add(g.wall[at]);
      g.wall[at] = mine;
      c.refresh();
      await tester.pumpAndSettle();
    }
    await tester.tap(tileOf(c, (r) => isJoker(r.tile)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.picked, isEmpty);
    expect(find.text('Jokers are never passed.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  testWidgets('Skip: from the start, and from the middle of the Charleston', (tester) async {
    usePhone(tester, phones['small']!);
    // While the walls are still going up.
    await tester.pumpWidget(app(seed: 6, pace: 1));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const Key('intro ok')));
    await tester.pump(const Duration(milliseconds: 400));
    var c = controllerOf(tester);
    expect(c.stage, MjStage.opening);
    expect(c.open, MjOpen.walls);
    await tester.tap(find.byKey(const Key('skip')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.game.passingPhase, isFalse);
    expect(c.stage, MjStage.playing);
    expect(c.game.tilesInPlay, mjSetSize);
    expect(c.game.passNo, 3, reason: 'the first Charleston is compulsory; the rest was turned down');

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(seed: 7));
    c = await start(tester);
    final brain = MahjongBot(difficulty: Difficulty.normal, rng: Random(1));
    while (c.game.passNo < 1) {
      await act(tester, c, brain);
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('skip')), findsOneWidget);
    await tester.tap(find.byKey(const Key('skip')));
    await tester.pumpAndSettle();
    expect(c.game.passingPhase, isFalse);
    expect(c.stage, MjStage.playing);
    expect(c.game.tilesInPlay, mjSetSize);
  });

  testWidgets('the start option: Quick stops after one Charleston, Skip deals and plays', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(app(seed: 6, options: const MjOptions(start: MjStart.quick)));
    var c = await start(tester);
    expect(c.stage, MjStage.charleston);
    await play(tester, c, done: () => !c.game.passingPhase);
    expect(c.game.passNo, 3);
    expect(find.byKey(const Key('go on')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(seed: 6, options: const MjOptions(start: MjStart.skip)));
    c = await start(tester);
    expect(c.stage, MjStage.playing);
    expect(c.game.passNo, 0);
    expect(c.game.passingPhase, isFalse);
  });

  testWidgets('a tile is thrown by two taps, by the button, by dragging it out, by a flick', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    await tester.pumpWidget(app(seed: 5, options: const MjOptions(start: MjStart.skip)));
    final c = await start(tester);
    final g = c.game;
    Future<void> myTurn() => play(tester, c, done: () => c.yourTurn && !c.canWinNow);
    await myTurn();
    expect(c.rack.length, 14 - 3 * g.exposed[0].length);
    expect(find.byKey(const Key('discard')), findsOneWidget);
    expect(tester.widget<ToonButton>(find.byKey(const Key('discard'))).onPressed, isNull);

    // Tap: it lifts. The button throws it.
    var id = c.rack[3].id;
    var tile = c.rack[3].tile;
    var thrown = g.discards.length;
    await tester.tap(find.byKey(ValueKey('tile $id')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.lifted, id);
    await tester.tap(find.byKey(const Key('discard')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(g.discards[thrown], tile);
    expect(c.rack.any((r) => r.id == id), isFalse);

    // Two taps.
    await myTurn();
    id = c.rack[5].id;
    tile = c.rack[5].tile;
    thrown = g.discards.length;
    await tester.tap(find.byKey(ValueKey('tile $id')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(ValueKey('tile $id')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(g.discards.length, greaterThan(thrown));
    expect(g.discards[thrown], tile);

    // Dragged out over the table.
    await myTurn();
    id = c.rack[2].id;
    tile = c.rack[2].tile;
    thrown = g.discards.length;
    await tester.timedDrag(
      find.byKey(ValueKey('tile $id')),
      const Offset(30, -260),
      const Duration(milliseconds: 600),
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(g.discards[thrown], tile);
    expect(c.rack.any((r) => r.id == id), isFalse);

    // Flicked up.
    await myTurn();
    id = c.rack[1].id;
    tile = c.rack[1].tile;
    thrown = g.discards.length;
    await tester.fling(find.byKey(ValueKey('tile $id')), const Offset(0, -70), 2000);
    await tester.pump(const Duration(milliseconds: 20));
    expect(g.discards[thrown], tile);

    // Dragged along the rack: it moves there and the rest slide aside;
    // nothing is thrown.
    await myTurn();
    final before = [for (final r in c.rack) r.id];
    thrown = g.discards.length;
    final a = tester.getCenter(find.byKey(ValueKey('tile ${before[0]}')));
    final b = tester.getCenter(find.byKey(ValueKey('tile ${before[3]}')));
    await tester.timedDragFrom(a, b - a, const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect([for (final r in c.rack) r.id], [before[1], before[2], before[3], before[0], ...before.skip(4)]);
    expect(g.discards.length, thrown);
    expect(c.yourTurn, isTrue);

    // Out of turn, a drag out is only a rearrangement.
    await tester.tap(find.byKey(const Key('sort')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card: sections, the closest lines, pins by the rack, hint levels', (tester) async {
    usePhone(tester, phones['small']!);
    final account = Account();
    await tester.pumpWidget(app(seed: 9, options: null, account: account));
    final c = await start(tester, skip: true);
    expect(c.hints, MjHints.light);
    expect(c.pins, isEmpty);
    // Light, nothing pinned: no marks, no suggestion, no nudge.
    expect(c.marks, isEmpty);
    expect(c.suggestion, isNull);
    expect(c.nudge, isNull);
    expect(find.byKey(const Key('try')), findsNothing);
    expect(find.textContaining('Pin the lines'), findsOneWidget);

    await tester.tap(find.byKey(const Key('card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('card closest')), findsOneWidget);
    for (final s in CardSection.values) {
      expect(find.byKey(Key('card ${s.name}'), skipOffstage: false), findsOneWidget);
    }
    final closest = c.closestLines;
    expect(closest.length, greaterThan(5));
    for (var i = 1; i < closest.length; i++) {
      expect(closest[i].$3, greaterThanOrEqualTo(closest[i - 1].$3));
    }
    final first = closest.first.$1;
    await tester.tap(find.byKey(Key('line ${first.id}')));
    await tester.pumpAndSettle();
    expect(c.pins, [first.id]);

    // A section lists every line of it.
    await tester.ensureVisible(find.byKey(const Key('card winds')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('card winds')));
    await tester.pumpAndSettle();
    for (final l in duelCard.section(CardSection.winds)) {
      expect(find.byKey(Key('line ${l.id}'), skipOffstage: false), findsOneWidget);
    }
    Navigator.of(tester.element(find.byKey(const Key('card winds')))).pop();
    await tester.pumpAndSettle();

    // The pin is by the rack with how far off it is, and the tiles that
    // fit it are marked.
    expect(find.byKey(Key('pin ${first.id}')), findsOneWidget);
    expect(find.text(awayWords(closest.first.$3)), findsOneWidget);
    expect(c.marks, isNotEmpty);
    expect(find.byKey(Key('mark ${c.marks.first}')), findsOneWidget);
    expect(c.nudge, isNull);
    await shot(tester, 'mahjong_pinned_small');

    // Three pins at most.
    for (final (l, _, _) in closest.skip(1).take(2)) {
      expect(c.togglePin(l), isTrue);
    }
    expect(c.togglePin(closest[3].$1), isFalse);
    expect(c.pins.length, 3);
    await tester.pumpAndSettle();
    await shot(tester, 'mahjong_three_pins_small');
    expect(tester.takeException(), isNull);
    c.togglePin(closest[1].$1);
    c.togglePin(closest[2].$1);
    await tester.pumpAndSettle();

    // More: a line to try, and (on your turn) a tile to throw.
    await tester.tap(find.byKey(const Key('options')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('hints more')));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byKey(const Key('hints more')))).pop();
    await tester.pumpAndSettle();
    expect(c.hints, MjHints.more);
    await play(tester, c, done: () => c.yourTurn);
    await tester.pumpAndSettle();
    expect(c.nudge, isNotNull);
    expect(find.byKey(const Key('nudge')), findsOneWidget);
    await shot(tester, 'mahjong_more_small');

    // Off: the pin stays (your own note), the marks and words go.
    c.setOptions(c.options.copyWith(hints: MjHints.off));
    await tester.pumpAndSettle();
    expect(c.marks, isEmpty);
    expect(c.nudge, isNull);
    expect(c.suggestion, isNull);
    expect(find.byKey(const Key('nudge')), findsNothing);
    expect(find.textContaining(' away'), findsNothing);
    expect(find.byKey(Key('pin ${first.id}')), findsOneWidget);
    await tester.tap(find.byKey(const Key('card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('card closest')), findsNothing);
    expect(find.textContaining(' away'), findsNothing);
    await shot(tester, 'mahjong_card_off_small');
    Navigator.of(tester.element(find.byKey(const Key('card winds')))).pop();
    await tester.pumpAndSettle();

    // Remembered for the next game.
    expect(MjOptions.fromJson(account.toolState('mahjong')).hints, MjHints.off);
    await tester.tap(find.byKey(const Key('options')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start quick')));
    await tester.pumpAndSettle();
    expect(MjOptions.fromJson(account.toolState('mahjong')).start, MjStart.quick);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a discard that fits your line: the call is offered, and laid on your rack', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(app(seed: 3, options: const MjOptions(start: MjStart.skip)));
    final c = await start(tester);
    final g = c.game;
    // Going for like.1 in fives: two 5 Dots held, a third is thrown by
    // the player on your left.
    g.concealed[0]
      ..clear()
      ..addAll(parseTiles('12f 55d 555b 0j 555c 1z 2z'));
    g.concealed[3]
      ..clear()
      ..addAll(parseTiles('5d 1b 2b 3b 4b 6b 7b 8b 9b 1c 2c 3c 4c 6c'));
    g.phase = MjPhase.turn;
    g.turn = 3;
    g.drawn = null;
    c.pins
      ..clear()
      ..add('like.1');
    c.refresh(stage: MjStage.playing);
    g.apply({'k': 'd', 'p': 3, 't': parseTiles('5d').single});
    c.refresh(step: true);
    await tester.pumpAndSettle();
    expect(c.stage, MjStage.calling);
    // The rules would allow a pung too; only the kong goes anywhere.
    expect(g.claimOptions(0).map((x) => x.size), containsAll([3, 4]));
    expect(c.calls.map((x) => x.size), [4]);
    expect(find.byKey(const Key('call 3')), findsNothing);
    expect(find.byKey(const Key('call 4')), findsOneWidget);
    expect(find.byKey(const Key('let go')), findsOneWidget);
    expect(find.textContaining('It fits your pinned Any Like Numbers line.'), findsOneWidget);
    await shot(tester, 'mahjong_call_small');
    await tester.tap(find.byKey(const Key('call 4')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(g.exposed[0].single.size, 4);
    expect(g.exposed[0].single.tiles.where(isJoker).length, 1);
    expect(g.turn, 0);
    await tester.pumpAndSettle();
    expect(c.yourTurn, isTrue);
    await shot(tester, 'mahjong_called_small');
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('a discard that does nothing for you is not offered', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(app(seed: 3, options: const MjOptions(start: MjStart.skip)));
    final c = await start(tester);
    final g = c.game;
    // Close to a pairs line: a third North would only spoil it.
    g.concealed[0]
      ..clear()
      ..addAll(parseTiles('12f 4z4z 1z1z 3z3z 2z2z 77d 7b'));
    g.concealed[3]
      ..clear()
      ..addAll(parseTiles('4z 1b 2b 3b 4b 6b 7b 8b 9b 1c 2c 3c 4c 6c'));
    g.phase = MjPhase.turn;
    g.turn = 3;
    g.drawn = null;
    c.refresh(stage: MjStage.playing);
    g.apply({'k': 'd', 'p': 3, 't': parseTiles('4z').single});
    expect(g.claimOptions(0), isNotEmpty, reason: 'the rules would let you');
    c.refresh(step: true);
    await tester.pump(const Duration(milliseconds: 20));
    expect(c.stage, MjStage.playing);
    expect(find.byKey(const Key('call 3')), findsNothing);
  });

  testWidgets('a joker on show is yours for the real tile', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(app(seed: 3, options: const MjOptions(start: MjStart.skip)));
    final c = await start(tester);
    final g = c.game;
    g.exposed[2]
      ..clear()
      ..add(Exposure(kindOf(parseTiles('7b').single), parseTiles('77b 0j')));
    g.concealed[2].removeRange(0, 3);
    g.concealed[0]
      ..clear()
      ..addAll(parseTiles('12f 55d 555c 7b 1z 2z 3z 4z 9d'));
    g.phase = MjPhase.turn;
    g.turn = 0;
    g.drawn = g.concealed[0].last;
    c.refresh(stage: MjStage.playing);
    await tester.pumpAndSettle();
    expect(c.swaps, [(2, 0)]);
    expect(find.byKey(const Key('swap')), findsOneWidget);
    expect(find.byKey(const Key('swap 2 0')), findsOneWidget);
    await shot(tester, 'mahjong_swap_small');
    await tester.tap(find.byKey(const Key('swap 2 0')));
    await tester.pump(const Duration(milliseconds: 20));
    expect(g.concealed[0].where(isJoker).length, 1);
    expect(g.exposed[2].single.tiles.where(isJoker), isEmpty);
    expect(c.rack.where((r) => isJoker(r.tile)).length, 1);
    expect(c.yourTurn, isTrue, reason: 'still yours: now discard');
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the wall runs out: a wall game, nobody pays', (tester) async {
    usePhone(tester, phones['small']!);
    await tester.pumpWidget(app(seed: 3, hands: 4, options: const MjOptions(start: MjStart.skip)));
    final c = await start(tester);
    final g = c.game;
    await play(tester, c, done: () => c.yourTurn);
    g.discards.addAll(g.wall);
    g.discardedBy.addAll([for (final _ in g.wall) 1]);
    g.wall.clear();
    c.refresh();
    await tester.pumpAndSettle();
    expect(find.text('0 in the wall'), findsOneWidget);
    await play(tester, c, done: () => c.stage == MjStage.handOver);
    await tester.pump(const Duration(seconds: 2));
    expect(g.results.last.wallGame, isTrue);
    expect(find.byKey(const Key('hand over')), findsOneWidget);
    expect(find.textContaining('Wall game'), findsWidgets);
    expect(g.scores, [0, 0, 0, 0]);
    await shot(tester, 'mahjong_wall_game_small');
    await tester.tap(find.byKey(const Key('next hand')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(g.hand, 1);
    expect(c.stage, isNot(MjStage.handOver));
    expect(tester.takeException(), isNull);
  });

  testWidgets('picked up again: in the middle of the Charleston, and in the middle of a hand', (
    tester,
  ) async {
    usePhone(tester, phones['small']!);
    MahjongController make(Map<String, Object?>? saved) =>
        MahjongController(difficulty: Difficulty.normal, hands: 2, pace: 0, rng: Random(5), saved: saved);
    Map<String, Object?> stored(MahjongController c) =>
        (jsonDecode(jsonEncode(c.snapshot())) as Map).cast<String, Object?>();
    List<Object?> same(MahjongController c) => [
      c.game.phase,
      c.game.passNo,
      c.game.hand,
      c.game.turn,
      c.game.scores,
      [
        for (final h in c.game.concealed) [...h]..sort(),
      ],
      [for (final r in c.rack) r.tile],
      c.game.discards,
      [for (final e in c.game.exposed) e.map((x) => x.tiles).toList()],
      c.pins,
      c.game.wall,
    ];
    final brain = MahjongBot(difficulty: Difficulty.normal, rng: Random(2));

    /// Your seat, straight on the controller.
    void you(MahjongController c) {
      final g = c.game;
      switch (c.stage) {
        case MjStage.opening:
          c.speedUp();
        case MjStage.charleston:
          if (g.phase == MjPhase.voting) {
            c.vote(true);
          } else if (g.phase == MjPhase.courtesy) {
            c.offerCourtesy(brain.courtesyWant(g, 0));
          } else if (c.picking && c.picked.isEmpty) {
            final want = g.phase == MjPhase.courtesyPass ? brain.courtesyTiles(g, 0) : brain.passTiles(g, 0);
            final ids = <int>[];
            for (final t in want) {
              ids.add(c.rack.firstWhere((r) => r.tile == t && !ids.contains(r.id)).id);
            }
            ids.forEach(c.tapTile);
            c.passPicked();
          }
        case MjStage.calling:
          final call = brain.claim(g, 0);
          call != null && c.calls.contains(call) ? c.call(call) : c.letGo();
        case MjStage.playing:
          if (!c.yourTurn) return;
          final m = brain.turn(g, 0);
          switch (m['k']) {
            case 'w':
              c.declareWin();
            case 'j':
              c.exchange(m['s']! as int, m['e']! as int);
            default:
              c.discard(c.rack.firstWhere((r) => r.tile == m['t']).id);
          }
        case MjStage.handOver:
          c.nextHand();
        case MjStage.over:
          break;
      }
    }

    Future<void> drive(MahjongController c, bool Function() done) async {
      for (var i = 0; i < 60000 && !done(); i++) {
        you(c);
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue);
    }

    // Mid-Charleston: two passes in, the rack rearranged, a line pinned.
    final a = make(null);
    await drive(a, () => a.game.passNo == 2 && a.picking);
    a.moveTile(a.rack.first.id, 5);
    a.togglePin(duelCard.byId['runs.2']!);
    final mark = a.saveMark;
    final b = make(stored(a));
    expect(b.stage, MjStage.charleston);
    expect(same(b), same(a));
    expect(b.picking, isTrue);
    a.dispose();

    // On into the hand: some discards down, then again.
    await drive(b, () => b.game.discards.length >= 14 && b.yourTurn);
    expect(b.saveMark, isNot(mark));
    final d = make(stored(b));
    expect(d.stage, MjStage.playing);
    expect(same(d), same(b));
    expect(d.yourTurn, isTrue);
    b.dispose();

    // Between hands, and to the end.
    await drive(d, () => d.stage == MjStage.handOver);
    final e = make(stored(d));
    await tester.pump(const Duration(milliseconds: 20));
    expect(e.stage, MjStage.handOver);
    expect(same(e), same(d));
    d.dispose();
    await drive(e, () => e.game.isOver && e.stage == MjStage.over);
    expect(e.snapshot(), isNull);
    expect(e.game.results.length, 2);
    e.dispose();
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('on a desktop: the keyboard plays, the card sits beside the table', (tester) async {
    useDesktop(tester, desktops['hd']!);
    await tester.pumpWidget(app(seed: 8, options: const MjOptions(start: MjStart.quick)));
    final c = await start(tester);
    final g = c.game;
    expect(c.stage, MjStage.charleston);
    // The card is there without asking.
    expect(find.byKey(const Key('card closest')), findsOneWidget);
    await shot(tester, 'mahjong_desktop_charleston');

    Future<void> press(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump(const Duration(milliseconds: 30));
    }

    // Arrows along the rack, Enter picks; P passes.
    final brain = MahjongBot(difficulty: Difficulty.normal, rng: Random(2));
    for (var pass = 0; pass < 3; pass++) {
      for (var n = 0; n < 3; n++) {
        // Walk to a tile that isn't a joker or picked already.
        await press(LogicalKeyboardKey.arrowRight);
        var guard = 0;
        while (guard++ < 20) {
          await press(LogicalKeyboardKey.enter);
          if (c.picked.length == n + 1) break;
          await press(LogicalKeyboardKey.arrowRight);
        }
        expect(c.picked.length, n + 1);
      }
      await press(LogicalKeyboardKey.keyP);
      await tester.pumpAndSettle();
      expect(g.passNo, pass + 1);
    }
    expect(g.passingPhase, isFalse);
    await play(tester, c, done: () => c.yourTurn);

    // Enter lifts, Enter again throws.
    final thrown = g.discards.length;
    await press(LogicalKeyboardKey.arrowRight);
    await press(LogicalKeyboardKey.enter);
    expect(c.lifted, isNotNull);
    final tile = c.rack.firstWhere((r) => r.id == c.lifted).tile;
    await press(LogicalKeyboardKey.enter);
    expect(g.discards[thrown], tile);

    // S sorts, C opens the card full size, O the options.
    await play(tester, c, done: () => c.yourTurn);
    c.moveTile(c.rack.last.id, 0);
    await press(LogicalKeyboardKey.keyS);
    expect([for (final r in c.rack) r.tile], sortTiles([for (final r in c.rack) r.tile]));
    await shot(tester, 'mahjong_desktop_play');
    await press(LogicalKeyboardKey.keyO);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hints more')), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const Key('hints more')))).pop();
    await tester.pumpAndSettle();
    expect(brain.difficulty, Difficulty.normal);
    expect(tester.takeException(), isNull);
  });
}
