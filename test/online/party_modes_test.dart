import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/party/lobby.dart';
import 'package:duel/features/preview/game_preview_screen.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Bots or Friend while in a party: the host's Play! always lands in the
/// game, a guest browses freely (only Play! waits for the host), the
/// Poker Lounge is the Sit & Go with a party, and a game against bots
/// leaves the party first (after asking).
void main() {
  late FakeServer srv;
  late WidgetTester t;

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 6; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 6));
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

  /// [me] on screen, [other] a second phone driven by its service; [host]:
  /// [me] makes the party.
  Future<(PartyService, PartyService, PlaySetup)> twoPhones(
    WidgetTester tester, {
    required bool host,
    PlayMode mode = PlayMode.friends,
    String phone = 'pixel9pro',
    bool dark = false,
  }) async {
    t = tester;
    usePhone(tester, phones[phone]!);
    srv = FakeServer(seed: 4);
    final account = Account()
      ..name = host ? 'Luca' : 'Sam'
      ..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
    final me = PartyService(srv.player(host ? 'luca' : 'sam'), account: account);
    final other = PartyService(
      srv.player(host ? 'sam' : 'luca'),
      account: Account()..name = host ? 'Sam' : 'Luca',
    );
    final setup = PlaySetup(party: me)..mode = mode;
    await tester.pumpWidget(DuelApp(account: account, setup: setup, party: me));
    await wait();
    final (first, second) = host ? (me, other) : (other, me);
    expect(await run(first.create), isNull);
    expect(await run(() => second.join(first.code!)), isNull);
    await wait();
    return (me, other, setup);
  }

  // The bug: the start call's answer came after the live update had opened
  // the game, and the preview's pop closed the game instead of itself.
  // Answered within a frame or two the game was closed before it was ever
  // built: the party thought it was showing, nothing opened it again, and
  // the host was stuck on the preview (Back to the game did nothing).
  for (final late in const [25, 1000]) {
    testWidgets('host: the game opens even when it beats the start call\'s answer by $late ms', (
      tester,
    ) async {
      final (luca, _, _) = await twoPhones(tester, host: true);
      await openFromHome(tester, 'connect4', 'Four in a Row', wait);
      expect(find.byType(GamePreviewScreen), findsOneWidget);
      srv.slowAnswers['luca'] = Duration(milliseconds: late);
      await tester.tap(find.byKey(const Key('play')));
      // Frame by frame, as a phone draws.
      for (var i = 0; i < 120; i++) {
        unawaited(srv.publish());
        await tester.pump(const Duration(milliseconds: 16));
      }
      srv.slowAnswers.clear();
      await wait(1500);
      expect(find.byType(RowScreen), findsOneWidget, reason: 'the game, not closed by the preview');
      expect(find.byType(GamePreviewScreen), findsNothing, reason: 'the preview closed under it');
      expect(luca.onScreen, isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await wait();
    });
  }

  testWidgets('a game screen closed before it was built doesn\'t leave the party thinking it shows', (
    tester,
  ) async {
    final (luca, _, _) = await twoPhones(tester, host: true);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    luca.onScreen = true;
    unawaited(pushGame(nav, luca, (_) => const Scaffold(body: Text('the game'))));
    nav.pop();
    await wait();
    expect(find.text('the game'), findsNothing);
    expect(luca.onScreen, isFalse, reason: 'Back to the game can open it again');
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('guest on Bots in a party: the host\'s game opens, in Friend mode', (tester) async {
    final (sam, luca, setup) = await twoPhones(tester, host: false, mode: PlayMode.bots);
    expect(find.textContaining('You + 1 bot'), findsOneWidget);
    // Browsing a preview on Bots when the host starts.
    await openFromHome(tester, 'crazy8', 'Crazy Eights', wait);
    expect(await run(() => luca.start('crazy8')), isNull);
    await wait(2500);
    expect(find.byType(EightsScreen), findsOneWidget);
    expect(setup.mode, PlayMode.friends);
    expect(sam.onScreen, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('guest: the grid isn\'t greyed; the preview\'s Play! waits for the host', (tester) async {
    await twoPhones(tester, host: false);
    expect(find.textContaining('Luca picks the game'), findsOneWidget);
    expect(find.text('Host picks'), findsNothing, reason: 'no badges on the tiles');
    final tile = tester.widget<AnimatedOpacity>(
      find
          .descendant(
            of: find.widgetWithText(GameTile, 'Crazy Eights'),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    );
    expect(tile.opacity, 1);
    await openFromHome(tester, 'crazy8', 'Crazy Eights', wait);
    expect(find.textContaining('picks the game. It starts here by itself.'), findsOneWidget);
    expect(tester.widget<ToonButton>(find.byKey(const Key('play'))).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('with a party the Poker Lounge tile asks: the Sit & Go\'s preview, or the tournament', (
    tester,
  ) async {
    final (_, _, setup) = await twoPhones(tester, host: true);
    expect(find.text('Sit & Go or a tournament'), findsOneWidget);
    await tester.tap(find.byKey(const Key('poker lounge')));
    await wait(600);
    expect(find.byKey(const Key('party poker')), findsOneWidget);
    await tester.tap(find.byKey(const Key('lounge party tourney')));
    await wait(600);
    expect(find.byKey(const Key('party tourney setup')), findsOneWidget);
    expect(find.byKey(const Key('start tourney')), findsOneWidget);
    await tester.tap(find.byKey(const Key('mode back')));
    await wait(600);
    await tester.tap(find.byKey(const Key('poker lounge')));
    await wait(600);
    await tester.tap(find.byKey(const Key('lounge sitgo')));
    await wait(600);
    expect(find.byType(GamePreviewScreen), findsOneWidget);
    expect(find.text("Hold'em Sit & Go"), findsOneWidget);
    expect(find.byKey(const Key('play')), findsOneWidget);
    // On Bots it's the lounge again.
    await tester.tap(find.byKey(const Key('nevermind')));
    await wait(600);
    setup.mode = PlayMode.bots;
    await wait();
    expect(find.text("Hold'em, every way"), findsOneWidget);
    await tester.tap(find.byKey(const Key('poker lounge')));
    await wait(600);
    expect(find.byKey(const Key('lounge sitgo')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  for (final host in [true, false]) {
    testWidgets('${host ? 'host' : 'guest'} on Bots in a party: Play! asks, then leaves the party', (
      tester,
    ) async {
      final (me, other, _) = await twoPhones(tester, host: host, mode: PlayMode.bots);
      await openFromHome(tester, 'crazy8', 'Crazy Eights', wait);
      await tester.tap(find.byKey(const Key('play')));
      await wait(600);
      expect(find.text('Start a game without your party?'), findsOneWidget);
      expect(find.textContaining('Someone else becomes the host'), host ? findsOneWidget : findsNothing);
      // Cancel: nothing changes.
      await tester.tap(find.byKey(const Key('stay')));
      await wait(600);
      expect(me.inParty, isTrue);
      expect(find.byType(GamePreviewScreen), findsOneWidget);
      expect(find.byType(EightsScreen), findsNothing);
      // Start: out of the party, into the bot game.
      await tester.tap(find.byKey(const Key('play')));
      await wait(600);
      await tester.tap(find.byKey(const Key('leave')));
      await wait(1500);
      expect(me.inParty, isFalse);
      expect(find.byType(EightsScreen), findsOneWidget);
      await wait(1500);
      expect(other.inParty, isTrue);
      expect(other.isHost, isTrue, reason: 'the crown is with whoever stayed');
      expect(other.members.length, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await wait();
    });
  }

  testWidgets('a lounge tournament in a party asks too', (tester) async {
    final (me, _, _) = await twoPhones(tester, host: false, mode: PlayMode.bots);
    await tester.tap(find.byKey(const Key('poker lounge')));
    await wait(600);
    await tester.ensureVisible(find.byKey(const Key('lounge tournament')));
    await tester.tap(find.byKey(const Key('lounge tournament')));
    await wait(600);
    await tester.ensureVisible(find.text('Play free'));
    await tester.tap(find.text('Play free'));
    await wait(600);
    expect(find.text('Start a game without your party?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('stay')));
    await wait(600);
    expect(me.inParty, isTrue);
    expect(find.byType(TableView), findsNothing);
    await tester.tap(find.text('Play free'));
    await wait(600);
    await tester.tap(find.byKey(const Key('leave')));
    await wait(1500);
    expect(me.inParty, isFalse);
    expect(find.byType(TableView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('not in a party, Play! on Bots just starts', (tester) async {
    t = tester;
    usePhone(tester, phones['pixel9pro']!);
    srv = FakeServer(seed: 4);
    final account = Account()..name = 'Luca';
    final me = PartyService(srv.player('luca'), account: account);
    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: me),
        party: me,
      ),
    );
    await wait();
    await openFromHome(tester, 'crazy8', 'Crazy Eights', wait);
    await tester.tap(find.byKey(const Key('play')));
    await wait(1500);
    expect(find.text('Start a game without your party?'), findsNothing);
    expect(find.byType(EightsScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  // SHOTS=dir: a guest's home and preview, the Sit & Go tile, the question.
  for (final dark in [false, true]) {
    for (final phone in ['pixel9pro', 'pixel9pro_land']) {
      final look = '${dark ? 'dark' : 'light'}_$phone';
      testWidgets('shots: party modes, $look', (tester) async {
        final (_, _, setup) = await twoPhones(tester, host: false, phone: phone, dark: dark);
        await wait(600);
        await shot(tester, 'party_guest_home_$look');
        await openFromHome(tester, 'crazy8', 'Crazy Eights', wait);
        await shot(tester, 'party_guest_preview_$look');
        await tester.tap(find.byKey(const Key('nevermind')));
        await wait(600);
        setup.mode = PlayMode.bots;
        await wait();
        await openFromHome(tester, 'crazy8', 'Crazy Eights', wait);
        await tester.tap(find.byKey(const Key('play')));
        await wait(600);
        await shot(tester, 'party_leave_$look');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await wait();
      });
    }
  }
}
