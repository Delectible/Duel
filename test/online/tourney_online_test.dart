import 'dart:async';

import 'package:duel/core/app_info.dart';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel/games/poker/ui/tourney_live.dart';
import 'package:duel/games/poker/ui/tourney_party.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/poker/tournament.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// The poker tournament in a party: Luca's phone on screen, Sam's driven by
/// its party service, the referee (in memory) running every table on its
/// clock. The phones' clocks are the test's, so time only moves when the
/// test says.
void main() {
  late FakeServer srv;
  late WidgetTester t;
  tearDown(() => Away.set(false));

  /// [ms] of everyone's time: the referee's clock and the phone's frames.
  Future<void> wait([int ms = 300]) async {
    final step = ms ~/ 6;
    for (var i = 0; i < 6; i++) {
      srv.now = srv.now.add(Duration(milliseconds: step));
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: step));
    }
  }

  Future<T> run<T>(Future<T> Function() f) async {
    late T result;
    var done = false;
    unawaited(
      f().then((v) {
        result = v;
        done = true;
      }),
    );
    for (var i = 0; i < 200 && !done; i++) {
      unawaited(srv.publish());
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(done, isTrue);
    return result;
  }

  /// The tournament as the referee last published it.
  Tournament? tourney(PartyService p) => tourneyOf(p.match);

  /// Sam calls (or checks) when it's Sam's turn. [careful]: checks, else
  /// folds (Sam stays in, so the tournament isn't over the moment Luca's
  /// out: with nobody still in, it ends at once).
  Future<void> samPlays(PartyService sam, {bool careful = false}) async {
    final tt = tourney(sam);
    final me = tt?.byId(sam.uid!);
    if (tt == null || me == null || !me.live) return;
    final table = tt.tables[me.table];
    final h = table.hand;
    if (h == null || h.over || table.turn != me.seat) return;
    Future<String?> act(String kind) =>
        run(() => sam.move({'k': 'act', 'table': me.table, 'no': h.no, 'kind': kind, 'amount': 0}));
    if (careful && await act('check') == null) return;
    final e = await act(careful ? 'fold' : 'call');
    expect(e, isNull, reason: 'Sam\'s move goes in');
  }

  Future<(PartyService, PartyService)> start(
    WidgetTester tester,
    String phone, {
    bool together = false,
    bool draw = false,
  }) async {
    t = tester;
    if (phones[phone] case final size?) {
      usePhone(tester, size);
    } else {
      useDesktop(tester, desktops[phone]!);
    }
    srv = FakeServer(seed: 7);
    final account = Account()..name = 'Luca';
    final luca = PartyService(srv.player('luca'), account: account, clock: () => srv.now);
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam', clock: () => srv.now);
    final setup = PlaySetup(party: luca)..mode = PlayMode.friends;
    await tester.pumpWidget(DuelApp(account: account, setup: setup, party: luca));
    await wait();
    expect(await run(luca.create), isNull);
    expect(await run(() => sam.join(luca.code!)), isNull);
    await wait();
    // Both run the app the tournament ships in (older apps are told to
    // update: the referee's own tests cover that).
    final id = luca.partyId!;
    luca.versionNoticeSeen = sam.versionNoticeSeen = AppInfo.version;
    await run(
      () => srv.store.transaction((tx) async {
        final p = (await tx.get('parties/$id'))!;
        final versions = (p['versions']! as Map).map((k, _) => MapEntry(k, AppInfo.version));
        tx.set('parties/$id', {...p, 'versions': versions});
      }),
    );
    await wait();

    // The Poker Lounge asks: the Sit & Go, or the tournament.
    final tile = find.byKey(const Key('poker lounge'));
    await tester.scrollUntilVisible(tile, 150, scrollable: find.byType(Scrollable).last);
    await wait();
    await tester.tap(tile);
    await wait(600);
    await tester.tap(find.byKey(const Key('lounge party tourney')));
    await wait(600);
    final setupCard = find.byKey(const Key('party tourney setup'));
    await tester.ensureVisible(setupCard);
    await wait();
    await tester.tap(find.byKey(const Key('Players 12')));
    await wait();
    expect(find.textContaining('2 of you, 10 bots'), findsOneWidget);
    if (draw) {
      await tester.tap(find.byKey(const Key('poker draw')).last);
      await wait();
    }
    if (together) {
      await tester.tap(find.byKey(const Key('Seating true')));
      await wait();
    }
    await shot(tester, 'party_tourney_setup_$phone');
    await tester.ensureVisible(find.byKey(const Key('start tourney')));
    await wait();
    await tester.tap(find.byKey(const Key('start tourney')));
    await wait(900);
    expect(find.byType(TourneyPartyScreen), findsOneWidget);
    expect(sam.playing, isTrue);
    return (luca, sam);
  }

  for (final phone in const ['pixel9pro', 'small', 'small_land']) {
    testWidgets('party tournament on $phone: the draw, your table, the LIVE board, sitting out, the podium', (
      tester,
    ) async {
      final (luca, sam) = await start(tester, phone);
      final tt = tourney(luca)!;
      expect(tt.field, 12);
      expect(tt.entrants.where((e) => e.person).map((e) => e.name), containsAll(['Luca', 'Sam']));

      // The seat draw, then your table: your own two cards, nobody else's.
      expect(find.byType(SeatDraw), findsOneWidget);
      await wait(1500);
      await shot(tester, 'party_tourney_draw_$phone');
      for (var i = 0; i < 40 && find.byType(SeatDraw).evaluate().isNotEmpty; i++) {
        await wait(500);
      }
      expect(find.byType(SeatDraw), findsNothing, reason: 'the draw is done');
      final screen = tester.state(find.byType(TourneyPartyScreen));
      LiveTableController table() =>
          tester.widget<TableView>(find.byType(TableView)).c as LiveTableController;
      expect(table().online, isTrue);
      // The cards go round as the draw ends (dealt with it: no phone has
      // to ask for them).
      for (var i = 0; i < 40 && table().hand == null; i++) {
        await wait(150);
      }
      expect(table().hand, isNotNull);
      expect(srv.now.millisecondsSinceEpoch, lessThan(tt.startedAt + 1000), reason: 'no wait after the draw');
      expect(tt.startedAt - tt.now, lessThanOrEqualTo(4000), reason: 'a short draw');

      // Play a few hands: Luca calls (or checks) on screen, Sam from the
      // service, the bots on the referee's clock.
      var shotTaken = false;
      var acted = 0;
      for (var step = 0; step < 600 && acted < 3 && luca.playing; step++) {
        await wait(400);
        final c = table();
        if (c.yourTurn && find.byKey(const Key('call')).evaluate().isNotEmpty) {
          if (!shotTaken) {
            final me = c.handIndex(0);
            expect(me, isNotNull);
            expect(c.hand!.players[me!].hole, hasLength(2), reason: 'your own cards');
            await wait(900); // The buttons in.
            await shot(tester, 'party_tourney_table_$phone');
            shotTaken = true;
          }
          await tester.tap(find.byKey(const Key('call')));
          acted++;
          continue;
        }
        await samPlays(sam);
      }
      expect(acted, greaterThan(0), reason: 'Luca got to play');
      expect(tester.takeException(), isNull);
      expect(screen.mounted, isTrue);

      // The LIVE board: every table, the field, then watch one.
      await tester.tap(find.byKey(const Key('live board')));
      await wait(900);
      expect(find.byKey(const Key('tourney board')), findsOneWidget);
      await shot(tester, 'party_tourney_board_$phone');
      final other = tourney(luca)!.byId(luca.uid!)!.table == 0 ? 1 : 0;
      final watch = find.byKey(Key('watch table $other'));
      await tester.ensureVisible(watch);
      await wait();
      await tester.tap(watch);
      await wait(1500);
      expect(find.byKey(const Key('watch back')), findsOneWidget);
      await shot(tester, 'party_tourney_watch_$phone');
      await tester.tap(find.byKey(const Key('watch back')));
      await wait(900);
      await tester.tap(find.byKey(const Key('board back')));
      await wait(900);
      expect(find.byKey(const Key('tourney board')), findsNothing);

      // Luca's app goes to the background: the clock runs out, Luca sits
      // out; back, he's told what happened and why; "I'm back".
      // (Both phones are in this one test, and a phone in the background
      // holds its clocks: Sam's claims what's due by hand, as his phone
      // would.)
      Away.set(true);
      bool folded() => (tourney(luca)?.byId(luca.uid!)?.autoFolds ?? 0) > 0;
      // (A clock that runs out checks when it can: wait for a fold too.)
      for (var i = 0; i < 400 && (!folded() || find.byKey(const Key('im back')).evaluate().isEmpty); i++) {
        await wait(500);
        await samPlays(sam);
        await run(sam.claimTimeout);
        if (!luca.playing) break;
      }
      expect(find.byKey(const Key('sitting out')), findsOneWidget, reason: 'the clock ran out');
      expect(tourney(luca)!.byId(luca.uid!)!.away, isTrue);
      expect(tourney(luca)!.byId(luca.uid!)!.autoFolds, greaterThan(0));
      expect(find.byKey(const Key('away note')), findsNothing, reason: 'not while away');
      Away.set(false);
      await wait(900);
      expect(find.byKey(const Key('away note')), findsOneWidget);
      expect(find.textContaining('wasn\u2019t on screen'), findsOneWidget);
      await shot(tester, 'party_tourney_away_$phone');
      await tester.tap(find.byKey(const Key('im back')));
      await wait(900);
      expect(tourney(luca)!.byId(luca.uid!)!.away, isFalse);
      expect(find.byKey(const Key('sitting out')), findsNothing);

      // Sam goes: the tournament plays on (Sam sits out, blinded away).
      expect(await run(sam.forfeit), isNull);
      await wait(900);
      expect(luca.match!['status'], 'live');
      expect(tourney(luca)!.byId(sam.uid!)!.left, isTrue);

      // The host calls it: places by chips, the podium.
      expect(await run(luca.endGame), isNull);
      await wait(1500);
      expect(luca.match!['status'], 'over');
      expect(find.byKey(const Key('podium')), findsOneWidget);
      await shot(tester, 'party_tourney_podium_$phone');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await wait();
    });
  }

  testWidgets('a party tournament of five-card draw: five cards, a swap, the new ones', (tester) async {
    final (luca, sam) = await start(tester, 'pixel9pro', draw: true);
    expect(tourney(luca)!.variant.name, 'draw');
    for (var i = 0; i < 40 && find.byType(SeatDraw).evaluate().isNotEmpty; i++) {
      await wait(500);
    }
    LiveTableController table() => tester.widget<TableView>(find.byType(TableView)).c as LiveTableController;
    var swaps = 0, seen = 0;
    for (var step = 0; step < 900 && swaps < 2 && luca.playing; step++) {
      await wait(400);
      final c = table();
      if (c.yourSwap) {
        await wait(900);
        expect(c.handPlayer(0)!.hole, hasLength(5));
        await tester.tap(find.byKey(const Key('swap card 4')));
        await wait(300);
        await shot(tester, 'party_tourney_draw_swap');
        await tester.tap(find.byKey(const Key('swap')));
        swaps++;
        await wait(1200);
        final me = table().handPlayer(0);
        if (me?.swapped == 1 && !me!.hole.any((x) => x.isHidden)) seen++;
        continue;
      }
      if (c.yourTurn && find.byKey(const Key('call')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('call')));
        continue;
      }
      await samPlays(sam);
    }
    expect(swaps, 2);
    expect(seen, greaterThan(0), reason: 'the new card is yours to see');
    expect(tester.takeException(), isNull);
    await run(luca.endGame);
    await wait(1500);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  for (final phone in const ['pixel9pro', 'laptop']) {
    testWidgets('party tournament on $phone: busted, the hole cam and the rest of it from the rail', (
      tester,
    ) async {
      // At one table: Sam's phone never says it's seen a hand, so the
      // referee settles Luca's last one on its clock.
      final (luca, sam) = await start(tester, phone, together: true);
      for (var i = 0; i < 40 && find.byType(SeatDraw).evaluate().isNotEmpty; i++) {
        await wait(500);
      }
      // Luca shoves every hand until out (Sam and the bots on their clocks).
      LiveTableController table() =>
          tester.widget<TableView>(find.byType(TableView)).c as LiveTableController;
      // Out as soon as the phone has shown the hand (before the referee
      // settles it: it answers Luca's "seen it" a moment later).
      bool? settledWhenOut;
      LiveTableController? watched;
      for (var step = 0; step < 3000 && find.byKey(const Key('tourney out')).evaluate().isEmpty; step++) {
        await wait(400);
        final c = table();
        if (!identical(c, watched)) {
          watched = c;
          c.addListener(() {
            if (settledWhenOut != null || (c.outPlace == null && c.phase != TablePhase.finished)) return;
            settledWhenOut = !tourney(luca)!.byId(luca.uid!)!.live;
          });
        }
        if (!luca.playing) break;
        if (c.yourTurn && find.byKey(const Key('call')).evaluate().isNotEmpty) {
          final e = tourney(luca)!.byId(luca.uid!)!;
          final h = tourney(luca)!.tables[e.table].hand!;
          await run(
            () => luca.move({'k': 'act', 'table': e.table, 'no': h.no, 'kind': 'raise', 'amount': 1 << 30}),
          );
          continue;
        }
        await samPlays(sam, careful: true);
      }
      // Not over (Sam's still in): there's the rest to watch.
      expect(luca.match?['status'], 'live', reason: 'Sam is still in');
      expect(find.byKey(const Key('tourney out')), findsOneWidget, reason: 'Luca went out');
      expect(
        settledWhenOut,
        isFalse,
        reason: 'out on the phone as soon as the hand is shown, not once the referee settles it',
      );
      // The referee settles it on its clock: the hole cam.
      for (var i = 0; i < 40 && luca.mine?['cam'] == null; i++) {
        await wait(300);
      }
      await shot(tester, 'party_tourney_out_$phone');
      // Out: the hole cam opens up (everyone's cards, the referee says so).
      final cam = (luca.mine?['cam'] as Map?)?.cast<String, Object?>();
      expect(cam, isNotNull, reason: 'the hole cam, once busted');
      await tester.tap(find.byKey(const Key('watch rest')));
      await wait(1500);
      expect(find.byKey(const Key('tourney board')), findsOneWidget);
      await tester.tap(find.byKey(const Key('watch table 0')));
      await wait(3000);
      await shot(tester, 'party_tourney_holecam_$phone');
      expect(find.byKey(const Key('cam icon')), findsOneWidget, reason: 'the hole cam has its camera');

      // Back to the party (home): its card says you're out, and Watch is
      // the way back to the board (nothing to rejoin).
      await tester.tap(find.byKey(const Key('watch back')));
      await wait(600);
      await tester.tap(find.byKey(const Key('board back')));
      await wait(600);
      await tester.tap(find.byKey(const Key('over leave')));
      await wait(1500);
      expect(luca.leftGame, isTrue);
      expect(find.byType(TourneyPartyScreen), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('party game card')));
      await wait();
      expect(find.textContaining('You went out in '), findsOneWidget);
      expect(find.byKey(const Key('home rejoin')), findsNothing);
      expect(find.text('You’re out'), findsOneWidget, reason: 'the lounge tile says so too');
      await shot(tester, 'party_tourney_home_out_$phone');
      await tester.tap(find.byKey(const Key('home watch')));
      await wait(1500);
      expect(find.byKey(const Key('tourney board')), findsOneWidget, reason: 'straight to the board');
      // Under it, the out card (out already: nothing to rejoin).
      await tester.tap(find.byKey(const Key('board back')));
      await wait(600);
      expect(find.byKey(const Key('tourney out')), findsOneWidget);
      expect(find.byKey(const Key('left game')), findsNothing, reason: 'out already: nothing to rejoin');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await wait();
    });
  }
}
