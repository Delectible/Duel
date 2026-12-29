import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/party/lobby.dart';
import 'package:duel/features/preview/game_preview_screen.dart';
import 'package:duel/games/blackjack/ui/bj_lobby.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/lounge/lounge_play.dart';
import 'package:duel/games/poker/lounge/lounge_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// In a party it's Friend: the host's Play! always lands in the game, a
/// guest browses freely (only Play! waits for the host), the Poker Lounge
/// is the Sit & Go with a party, and Bots asks first: a member leaves the
/// party, the host ends it (or leaves it to the next to host).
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

  testWidgets('guest: on Bots, joining a party turns it Friend; the host\'s game opens', (tester) async {
    final (sam, luca, setup) = await twoPhones(tester, host: false, mode: PlayMode.bots);
    expect(setup.mode, PlayMode.friends);
    expect(find.textContaining('You + 1 bot'), findsNothing);
    // Browsing a preview when the host starts.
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
    // (The grid builds what's near the screen: scroll to it first.)
    await tester.scrollUntilVisible(
      find.widgetWithText(GameTile, 'Crazy Eights'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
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

  // The bug: a page opened while the party couldn't be reached stayed
  // "in a party" (Friend, every game grey) that nothing on it could leave,
  // until it was closed and opened again.
  Future<(PartyService, PlaySetup, Account)> reopened(WidgetTester tester) async {
    final (luca, sam, _) = await twoPhones(tester, host: true);
    final account = Account()
      ..name = 'Sam'
      ..partyId = sam.partyId;
    expect(luca.members, hasLength(2));
    srv.cut.add('sam');
    final again = PartyService(srv.player('sam'), account: account);
    final setup = PlaySetup(party: again);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(DuelApp(key: UniqueKey(), account: account, setup: setup, party: again));
    await wait();
    expect(again.returning, isTrue);
    expect(find.textContaining('Getting back to your party'), findsOneWidget);
    return (again, setup, account);
  }

  testWidgets('a party that can\'t be reached: Bots works, and leaves it once it can', (tester) async {
    final (again, setup, account) = await reopened(tester);
    expect(setup.mode, PlayMode.friends);
    await tester.tap(find.byKey(const Key('bar bots')));
    await wait();
    expect(setup.mode, PlayMode.bots);
    expect(account.partyId, isNull);
    expect(find.textContaining('You + 1 bot'), findsOneWidget);
    srv.cut.clear();
    await wait(6000);
    expect(again.inParty, isFalse);
    expect(setup.mode, PlayMode.bots, reason: 'it stays that way');
    await tester.pumpWidget(const SizedBox());
    again.dispose();
    await wait();
  });

  testWidgets('a party that can\'t be reached at first comes back by itself', (tester) async {
    final (again, _, _) = await reopened(tester);
    await wait(4000);
    srv.cut.clear();
    await wait(12000);
    expect(again.inParty, isTrue);
    expect(find.textContaining('Party of 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('with a party the Poker Lounge tile asks: the Sit & Go\'s preview, or the tournament', (
    tester,
  ) async {
    final (_, _, setup) = await twoPhones(tester, host: true);
    expect(find.text('Table or tournament'), findsOneWidget);
    await tester.tap(find.byKey(const Key('poker lounge')));
    await wait(600);
    expect(find.byKey(const Key('party poker')), findsOneWidget);
    await tester.tap(find.byKey(const Key('lounge party tourney')));
    await wait(600);
    expect(find.byKey(const Key('party tourney setup')), findsOneWidget);
    expect(find.byKey(const Key('start tourney')), findsOneWidget);
    await shot(tester, 'room_party_tourney');
    await tester.tap(find.byKey(const Key('mode back')));
    await wait(600);
    await tester.tap(find.byKey(const Key('poker lounge')));
    await wait(600);
    await tester.tap(find.byKey(const Key('lounge sitgo')));
    await wait(600);
    expect(find.byType(GamePreviewScreen), findsOneWidget);
    expect(find.byKey(const Key('mode sitgo')), findsOneWidget);
    expect(find.text("Your party's table"), findsOneWidget);
    await shot(tester, 'room_party_sitgo');
    expect(find.byKey(const Key('play')), findsOneWidget);
    // On Bots (out of the party) it's the lounge again.
    await tester.tap(find.byKey(const Key('nevermind')));
    await wait(600);
    await tester.tap(find.byKey(const Key('bar bots')));
    await wait(600);
    await tester.tap(find.byKey(const Key('leave party now')));
    await wait(1200);
    expect(setup.mode, PlayMode.bots);
    expect(find.text("Hold'em and five-card draw"), findsOneWidget);
    await tester.tap(find.byKey(const Key('poker lounge')));
    await wait(600);
    expect(find.byKey(const Key('lounge sitgo')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('guest taps Bots in a party: Cancel stays; Leave the party, then Bots', (tester) async {
    final (me, other, setup) = await twoPhones(tester, host: false);
    await tester.tap(find.byKey(const Key('bar bots')));
    await wait(600);
    expect(find.text('Leave the party?'), findsOneWidget);
    expect(find.byKey(const Key('end party')), findsNothing, reason: 'only the host ends it');
    await tester.tap(find.byKey(const Key('stay')));
    await wait(600);
    expect(me.inParty, isTrue);
    expect(setup.mode, PlayMode.friends);
    await tester.tap(find.byKey(const Key('bar bots')));
    await wait(600);
    await tester.tap(find.byKey(const Key('leave party now')));
    await wait(1500);
    expect(me.inParty, isFalse);
    expect(setup.mode, PlayMode.bots);
    expect(find.textContaining('You + 1 bot'), findsOneWidget);
    expect(other.inParty, isTrue);
    expect(other.members.length, 1);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('host taps Bots in a party: End the party (everyone out), or leave it', (tester) async {
    final (me, other, setup) = await twoPhones(tester, host: true);
    await tester.tap(find.byKey(const Key('bar bots')));
    await wait(600);
    expect(find.text('End the party?'), findsOneWidget);
    expect(find.text('Leave, Sam hosts'), findsOneWidget);
    await shot(tester, 'party_bots_dialog_host');
    await tester.tap(find.byKey(const Key('end party')));
    await wait(1500);
    expect(me.inParty, isFalse);
    expect(setup.mode, PlayMode.bots);
    await wait(1500);
    expect(other.inParty, isFalse, reason: 'ended for everyone');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await wait();
  });

  testWidgets('host leaves for Bots: the crown goes on', (tester) async {
    final (me, other, _) = await twoPhones(tester, host: true);
    await tester.tap(find.byKey(const Key('bar bots')));
    await wait(600);
    await tester.tap(find.byKey(const Key('leave party now')));
    await wait(1500);
    expect(me.inParty, isFalse);
    await wait(1500);
    expect(other.inParty, isTrue);
    expect(other.isHost, isTrue);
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
        // Back up to the bar (the grid scrolled down to the tile).
        await tester.scrollUntilVisible(
          find.byKey(const Key('bar bots')),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const Key('bar bots')));
        await wait(600);
        expect(setup.mode, PlayMode.friends);
        await shot(tester, 'party_bots_dialog_$look');
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await wait();
      });
    }
  }

  testWidgets('in the lounge, then a party: up to home by itself, from the rooms too', (tester) async {
    final (me, other, setup) = await twoPhones(tester, host: true);
    expect(await run(me.leave), isNull);
    setup.mode = PlayMode.bots;
    await wait(900);
    for (final room in const [LoungeScreen(), CashLobbyScreen(), BossTablesScreen(), BjLobby()]) {
      final nav = Navigator.of(tester.element(find.byType(HomeScreen, skipOffstage: false)));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const LoungeScreen())));
      await wait(900);
      expect(find.byKey(const Key('bar friends')), findsNothing, reason: 'no party from in here');
      expect(find.byTooltip('Bot difficulty'), findsOneWidget);
      if (room is! LoungeScreen) {
        unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => room)));
        await wait(900);
        expect(find.byKey(const Key('bar friends')), findsNothing);
      }
      if (room is LoungeScreen) await shot(tester, 'lounge_bots_only');
      // A dialog open over it: it waits for that.
      unawaited(showDialog<void>(context: nav.context, builder: (_) => const Text('hold on')));
      await wait(900);
      expect(await run(() => me.join(other.code!)), isNull);
      await wait(900);
      expect(find.text('hold on'), findsOneWidget);
      nav.pop();
      await wait(900);
      await wait(900);
      expect(nav.canPop(), isFalse, reason: '$room');
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.textContaining('in a party: pick a game'), findsOneWidget);
      expect(await run(me.leave), isNull);
      setup.mode = PlayMode.bots;
      await wait(900);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Extra Hard in a party: only the host who has it, everyone faces it', (tester) async {
    final (me, other, _) = await twoPhones(tester, host: true);
    const bots = [PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.extraHard)];
    expect(await run(() => me.setBots(bots)), isNull);
    await wait();
    expect(me.bots.single.difficulty, Difficulty.hard, reason: 'not bought');
    me.account
      ..setBalance(30000)
      ..buyExtraHard();
    expect(await run(() => me.setBots(bots)), isNull);
    await wait();
    expect(other.bots.single.difficulty, Difficulty.extraHard);
    // The host goes: so does it.
    expect(await run(me.leave), isNull);
    await wait();
    expect(other.isHost, isTrue);
    expect(other.bots.single.difficulty, Difficulty.hard);
  });
}
