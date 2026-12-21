import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/online/screen_kind.dart';
import 'package:duel/core/session/places.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/tabletop/tools/dice_tray.dart';
import 'package:duel/features/tabletop/tools/flip_spin.dart';
import 'package:duel/features/tabletop/tools/team_picker.dart';
import 'package:duel/features/tabletop/helpers.dart';
import 'package:duel/features/tabletop/tabletop_screen.dart';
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

/// Two phones side by side: Luca's (the host) and Sam's. [app]: as in
/// the app, the party around it and home watching for its helpers.
Widget phone(String key, Widget home, PartyService p, {bool app = false}) => Expanded(
  child: KeyedSubtree(
    key: Key(key),
    child: AccountScope(
      account: p.account,
      child: PartyScope(
        party: p,
        child: PlaySetupScope(
          setup: PlaySetup()
            ..party = p
            ..mode = PlayMode.friends,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            // Each phone its own size (pages size themselves by it).
            builder: (context, child) => LayoutBuilder(
              builder: (context, box) => MediaQuery(
                data: MediaQuery.of(context).copyWith(size: box.biggest),
                child: child!,
              ),
            ),
            home: app ? HelperWatcher(child: home) : home,
          ),
        ),
      ),
    ),
  ),
);

/// Sam's home: the party's helper banner.
final guestHome = Scaffold(
  body: SafeArea(
    child: Column(
      children: [
        const HelperBanner(),
        Text('Home', style: Toon.text(20)),
      ],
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

  Future<void> both(WidgetTester tester, Widget host, Widget guest, {bool app = false}) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('both'),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              phone('host', host, luca, app: app),
              phone('guest', guest, sam, app: app),
            ],
          ),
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

  testWidgets(
    'Bank! as the party\'s helper: everyone follows, banks their own, live board; host leaves, it ends',
    (tester) async {
      await party(tester);
      await both(tester, const TabletopScreen(), guestHome, app: true);
      // The host opens it from Tabletop; Sam's phone opens it by itself.
      await tester.ensureVisible(on('host', find.byKey(const Key('tool bank helper'))));
      await tester.tap(on('host', find.byKey(const Key('tool bank helper'))));
      await pump(tester, 20);
      expect(luca.helper?.kind, 'bank');
      expect(on('guest', find.text('Waiting for Luca to start')), findsOneWidget);
      // Everyone in the party is on the list, each theirs.
      expect(tester.widget<TextField>(on('host', find.byKey(const Key('name 1')))).controller!.text, 'Sam');
      await tester.ensureVisible(on('host', find.byKey(const Key('start companion'))));
      await tester.tap(on('host', find.byKey(const Key('start companion'))));
      await pump(tester, 20);
      // Sam's phone is in the game, with no way to change it.
      expect(on('guest', find.text('Round 1 of 15')), findsOneWidget);
      expect(on('guest', find.byKey(const Key('undo'))), findsNothing);
      expect(on('host', find.byKey(const Key('undo'))), findsOneWidget);
      expect(on('guest', find.byKey(const Key('sound sheet'))), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(on('host', find.byKey(const Key('roll'))));
        await pump(tester, 40);
      }
      String score(String side, int p) => tester
          .widgetList<Text>(
            on(side, find.descendant(of: find.byKey(Key('player $p')), matching: find.byType(Text))),
          )
          .last
          .data!;
      // Sam can't bank Luca; he banks himself, from his phone.
      await tester.tap(on('guest', find.byKey(const Key('player 0'))));
      await pump(tester, 20);
      expect(score('host', 0), '0');
      await tester.tap(on('guest', find.byKey(const Key('player 1'))));
      await pump(tester, 40);
      expect(score('host', 1), isNot('0'));
      expect(score('guest', 1), score('host', 1));
      // Sam's leaderboard stays open and live while Luca plays on.
      await tester.tap(on('guest', find.byKey(const Key('leaderboard'))));
      await pump(tester);
      final before = tester.widget<Text>(on('guest', find.byKey(const Key('board score 0')))).data;
      expect(on('guest', find.byKey(const Key('if banked 0'))), findsOneWidget);
      await tester.tap(on('host', find.byKey(const Key('player 0'))));
      await pump(tester, 40);
      expect(on('guest', find.byKey(const Key('if banked 0'))), findsNothing);
      expect(tester.widget<Text>(on('guest', find.byKey(const Key('board score 0')))).data, isNot(before));
      await shot(tester, 'shared_bank');
      await tester.tap(on('guest', find.byKey(const Key('board close'))));
      await pump(tester);
      // Luca leaves the party: it's over on Sam's phone too, with a word.
      unawaited(luca.leave());
      await pump(tester, 30);
      expect(on('guest', find.text('Round 1 of 15')), findsNothing);
      expect(on('guest', find.text('Luca left the party: Bank! is over.')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('helpers: only the host opens one, a member asks, the banner takes you back, closing ends it', (
    tester,
  ) async {
    await party(tester);
    await both(tester, const TabletopScreen(), const TabletopScreen(), app: true);
    // Sam can't open one for the party: he asks Luca.
    await tester.ensureVisible(on('guest', find.byKey(const Key('tool dice'))));
    await tester.tap(on('guest', find.byKey(const Key('tool dice'))));
    await pump(tester);
    expect(on('guest', find.text('Only the host opens helpers')), findsOneWidget);
    await tester.tap(on('guest', find.byKey(const Key('helper ask'))));
    await pump(tester, 20);
    expect(luca.helperAsk?['kind'], 'dice');
    expect(on('host', find.byKey(const Key('helper asked'))), findsOneWidget);
    await shot(tester, 'helper_asked');
    await tester.tap(
      on(
        'host',
        find.descendant(
          of: find.byKey(const Key('helper asked')),
          matching: find.byKey(const Key('helper banner go')),
        ),
      ),
    );
    await pump(tester, 20);
    expect(luca.helper?.kind, 'dice');
    expect(luca.helperAsk, isNull);
    // Sam's phone follows into it.
    expect(on('guest', find.byKey(const Key('roll'))), findsOneWidget);
    // Sam steps out: the banner takes him back.
    await tester.tap(on('guest', find.byTooltip('Back')));
    await pump(tester, 20);
    expect(on('guest', find.byKey(const Key('helper banner'))), findsOneWidget);
    expect(on('guest', find.text('Luca has the dice tray open')), findsOneWidget);
    await tester.tap(on('guest', find.byKey(const Key('helper banner go'))));
    await pump(tester, 20);
    expect(on('guest', find.byKey(const Key('roll'))), findsOneWidget);
    // Luca closes it: it closes for Sam too.
    await tester.tap(on('host', find.byTooltip('Back')));
    await pump(tester, 30);
    expect(luca.helper, isNull);
    expect(on('guest', find.byKey(const Key('roll'))), findsNothing);
    expect(on('guest', find.text('Luca closed the dice tray.')), findsOneWidget);
    expect(on('guest', find.byKey(const Key('helper banner'))), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('back goes up from the party\'s helper: home from deep in the menus, Tabletop from Tabletop', (
    tester,
  ) async {
    await party(tester);
    await both(tester, const TabletopScreen(), guestHome, app: true);
    final nav = tester.state<NavigatorState>(on('guest', find.byType(Navigator)).first);
    Widget page(String name) => Scaffold(
      body: SafeArea(child: Column(children: [const HelperBanner(), Text(name)])),
    );
    // Sam's pages, those under the top one too.
    Finder any(String text) => find.descendant(
      of: find.byKey(const Key('guest')),
      matching: find.text(text, skipOffstage: false),
      skipOffstage: false,
    );
    // Sam is two menus deep when Luca opens the dice tray.
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => page('Menu 1'))));
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => page('Menu 2'))));
    await pump(tester);
    await tester.ensureVisible(on('host', find.byKey(const Key('tool dice'))));
    await tester.tap(on('host', find.byKey(const Key('tool dice'))));
    await pump(tester, 20);
    expect(on('guest', find.byKey(const Key('roll'))), findsOneWidget);
    // The menus are gone: back goes home, not back through them.
    expect(any('Menu 1'), findsNothing);
    expect(any('Menu 2'), findsNothing);
    await tester.tap(on('guest', find.byTooltip('Back')));
    await pump(tester, 20);
    expect(on('guest', find.text('Home')), findsOneWidget);
    // From Tabletop (and a menu over it), the banner's Join: back is Tabletop.
    unawaited(nav.push(placeRoute(Place.tabletop, (_) => const TabletopScreen())));
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => page('Menu 3'))));
    await pump(tester, 20);
    await tester.tap(on('guest', find.byKey(const Key('helper banner go'))));
    await pump(tester, 20);
    expect(on('guest', find.byKey(const Key('roll'))), findsOneWidget);
    expect(any('Menu 3'), findsNothing);
    await tester.tap(on('guest', find.byTooltip('Back')));
    await pump(tester, 20);
    expect(on('guest', find.byKey(const Key('tool dice'))), findsOneWidget);
    unawaited(nav.maybePop());
    await pump(tester, 20);
    expect(on('guest', find.text('Home')), findsOneWidget);
    // Luca's still in it: Sam's back out didn't close it.
    expect(luca.helper?.kind, 'dice');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chip bank as the party\'s helper: one screen in the middle, or everyone\'s own', (
    tester,
  ) async {
    await party(tester);
    luca.account.saveToolState('chips', {'party': false});
    await both(tester, const TabletopScreen(), guestHome, app: true);
    await tester.ensureVisible(on('host', find.byKey(const Key('tool chips'))));
    await tester.tap(on('host', find.byKey(const Key('tool chips'))));
    await pump(tester, 20);
    expect(luca.helper?.kind, 'chips');
    expect(luca.helper?.panel, 'middle');
    // One screen in the middle: Sam's says so.
    expect(on('guest', find.byKey(const Key('chips in the middle'))), findsOneWidget);
    await shot(tester, 'chips_middle');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chip bank on a computer: it says computer, its icons show, the party follows the choice', (
    tester,
  ) async {
    ScreenKind.debugHere = ScreenKind.desktop;
    addTearDown(() => ScreenKind.debugHere = null);
    await party(tester);
    tester.view.physicalSize = const Size(2560, 1080);
    await both(tester, const TabletopScreen(), guestHome, app: true);
    await tester.ensureVisible(on('host', find.byKey(const Key('tool chips'))));
    await tester.tap(on('host', find.byKey(const Key('tool chips'))));
    await pump(tester, 20);
    expect(luca.helper?.panel, 'party');
    await tester.tap(on('host', find.byKey(const Key('chip mode'))));
    await pump(tester);
    expect(on('host', find.text('All on this computer')), findsOneWidget);
    expect(on('host', find.text('One phone in the middle')), findsNothing);
    // Both choices have their icon, drawn in a colour that shows.
    for (final icon in [Icons.computer_rounded, Icons.groups_rounded]) {
      final drawn = tester.widget<Icon>(on('host', find.byIcon(icon)).last);
      expect(drawn.color, isNotNull);
    }
    await shot(tester, 'chips_mode_desktop');
    await tester.tap(on('host', find.byKey(const Key('mode phone'))));
    await pump(tester, 20);
    expect(luca.helper?.panel, 'middle');
    expect(on('guest', find.text('The chips are on Luca\'s computer')), findsOneWidget);
    await shot(tester, 'chips_middle_desktop');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
