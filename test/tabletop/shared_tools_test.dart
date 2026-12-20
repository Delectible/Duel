import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/tabletop/tools/dice_tray.dart';
import 'package:duel/features/tabletop/tools/flip_spin.dart';
import 'package:duel/features/tabletop/tools/team_picker.dart';
import 'package:duel/games/bank/ui/bank_companion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_server.dart';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

/// A picture of both phones (SHOTS=dir).
Future<void> shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(const Key('both')));
  final image = await box.toImage();
  final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
  Directory(dir).createSync(recursive: true);
  File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

/// Two phones side by side: Luca's (the host) and Sam's.
Widget phone(String key, Widget home, PartyService p) => Expanded(
  child: KeyedSubtree(
    key: Key(key),
    child: AccountScope(
      account: p.account,
      child: PlaySetupScope(
        setup: PlaySetup()
          ..party = p
          ..mode = PlayMode.friends,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
      ),
    ),
  ),
);

/// The party's helpers: the host drives, the others watch the same thing.
void main() {
  late FakeServer srv;
  late PartyService luca, sam;

  Future<void> pump(WidgetTester tester, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      unawaited(srv.publish());
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> party(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    srv = FakeServer();
    luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca');
    sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam');
    Future<void> run(Future<void> Function() f) async {
      var done = false;
      unawaited(f().then((_) => done = true));
      for (var i = 0; i < 400 && !done; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done, isTrue);
    }

    await run(luca.create);
    await run(() => sam.join(luca.code!));
  }

  Finder on(String side, Finder f) => find.descendant(of: find.byKey(Key(side)), matching: f);

  Future<void> both(WidgetTester tester, Widget host, Widget guest) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('both'),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(children: [phone('host', host, luca), phone('guest', guest, sam)]),
        ),
      ),
    );
    await pump(tester);
  }

  testWidgets('dice tray: the host rolls and sets dice aside; the guest sees it', (tester) async {
    await party(tester);
    await both(tester, const DiceTray(seed: 3), const DiceTray());
    expect(on('guest', find.text('The host rolls · you watch')), findsOneWidget);
    expect(on('host', find.byKey(const Key('tool party'))), findsOneWidget);
    // The guest can't roll.
    await tester.tap(on('guest', find.byKey(const Key('roll'))));
    await pump(tester, 30);
    expect(tester.widget<Text>(on('guest', find.byKey(const Key('dice total')))).data, '–');
    await tester.tap(on('host', find.byKey(const Key('roll'))));
    await pump(tester, 30);
    final total = tester.widget<Text>(on('host', find.byKey(const Key('dice total')))).data;
    expect(total, isNot('–'));
    expect(tester.widget<Text>(on('guest', find.byKey(const Key('dice total')))).data, total);
    // More dice on the host: the guest's tray follows.
    await tester.tap(on('host', find.byKey(const Key('more dice'))));
    await pump(tester);
    expect(on('guest', find.text('3')), findsWidgets);
    await shot(tester, 'shared_dice');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('team picker: the host picks, the guest sees the same teams', (tester) async {
    await party(tester);
    await both(tester, const TeamPicker(seed: 1), const TeamPicker());
    expect(on('guest', find.byKey(const Key('make teams'))), findsNothing);
    expect(on('guest', find.text('Waiting for the host to pick')), findsOneWidget);
    await tester.tap(on('host', find.byKey(const Key('make teams'))));
    await pump(tester, 30);
    for (final team in ['Team Red', 'Team Blue']) {
      expect(on('host', find.text(team)), findsOneWidget);
      expect(on('guest', find.text(team)), findsOneWidget);
    }
    // Everyone in the party is on a team, by name, on both phones.
    for (final name in ['Luca', 'Sam']) {
      expect(on('guest', find.text(name)), findsWidgets);
    }
    expect(on('guest', find.text('You')), findsNothing);
    await shot(tester, 'shared_teams');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('coin and spinner: the host flips and spins, the guest sees the same', (tester) async {
    await party(tester);
    await both(tester, const FlipSpin(seed: 2, wheel: true), const FlipSpin());
    // The guest follows the host to the wheel once it spins.
    await tester.tap(on('host', find.byKey(const Key('spin'))));
    await pump(tester, 120);
    final won = tester.widget<Text>(on('host', find.byKey(const Key('wheel result')))).data;
    expect(tester.widget<Text>(on('guest', find.byKey(const Key('wheel result')))).data, won);
    expect(on('guest', find.byKey(const Key('spin'))), findsNothing);
    // Then the coin.
    await tester.tap(on('host', find.byKey(const Key('show coin'))));
    await pump(tester);
    await tester.tap(on('host', find.byKey(const Key('flip'))));
    await pump(tester, 60);
    expect(on('guest', find.text('The host flips · you watch')), findsOneWidget);
    // Same coin, same tally.
    final landed = on('host', find.textContaining(RegExp(r'^(Heads|Tails)!$')));
    expect(landed, findsOneWidget);
    expect(on('guest', find.text(tester.widget<Text>(landed).data!)), findsOneWidget);
    for (final tally in ['Heads', 'Tails']) {
      final host = tester.widget<Text>(on('host', find.textContaining(RegExp('^$tally [0-9]')))).data;
      expect(on('guest', find.text(host!)), findsOneWidget);
    }
    await shot(tester, 'shared_coin');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Bank! helper: the host keeps the score, the guest watches the game', (tester) async {
    await party(tester);
    await both(tester, const BankCompanionSetup(), const BankCompanionSetup());
    expect(on('guest', find.text('Waiting for the host to start')), findsOneWidget);
    expect(on('guest', find.byKey(const Key('start companion'))), findsNothing);
    await tester.ensureVisible(on('host', find.byKey(const Key('start companion'))));
    await tester.tap(on('host', find.byKey(const Key('start companion'))));
    await pump(tester, 20);
    // The guest is in the game now, with no way to change it.
    expect(on('guest', find.text('Round 1 of 15')), findsOneWidget);
    expect(on('guest', find.byKey(const Key('undo'))), findsNothing);
    expect(on('host', find.byKey(const Key('undo'))), findsOneWidget);
    // Three rolls on the host (the safe ones): the guest's bank matches.
    for (var i = 0; i < 3; i++) {
      await tester.tap(on('host', find.byKey(const Key('roll'))));
      await pump(tester, 40);
    }
    // Sam banks (the host taps his name); Sam's own tap does nothing.
    await tester.tap(on('guest', find.byKey(const Key('player 0'))));
    await pump(tester, 20);
    await tester.tap(on('host', find.byKey(const Key('player 1'))));
    await pump(tester, 40);
    String score(String side, int p) => tester
        .widgetList<Text>(
          on(side, find.descendant(of: find.byKey(Key('player $p')), matching: find.byType(Text))),
        )
        .last
        .data!;
    expect(score('guest', 1), score('host', 1));
    expect(score('guest', 1), isNot('0'));
    expect(score('guest', 0), '0');
    // The leaderboard opens on the guest's phone too.
    await tester.tap(on('guest', find.byKey(const Key('leaderboard'))));
    await pump(tester);
    await shot(tester, 'shared_bank');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
