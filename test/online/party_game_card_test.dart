import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/home/party_game_card.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Home while the party plays a game: which game, the way back to it (or
/// to watch it), the host's End it, and why the other tiles wait. Luca
/// hosts, Sam plays, Kit joins the party once the game has started.
void main() {
  late FakeServer srv;
  late WidgetTester t;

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

  /// Luca (host) and Sam start [game]; Kit joins after. Kit's account too.
  Future<(PartyService, PartyService, PartyService, Account)> party(String game) async {
    srv = FakeServer(seed: 5);
    final kitAccount = Account()..name = 'Kit';
    final luca = PartyService(srv.player('luca'), account: Account()..name = 'Luca', clock: () => srv.now);
    final sam = PartyService(srv.player('sam'), account: Account()..name = 'Sam', clock: () => srv.now);
    final kit = PartyService(srv.player('kit'), account: kitAccount, clock: () => srv.now);
    expect(await run(luca.create), isNull);
    expect(await run(() => sam.join(luca.code!)), isNull);
    if (game == 'tourney') {
      // The tournament needs the app it shipped in.
      final id = luca.partyId!;
      luca.versionNoticeSeen = sam.versionNoticeSeen = kit.versionNoticeSeen = '1.10.0';
      await run(
        () => srv.store.transaction((tx) async {
          final p = (await tx.get('parties/$id'))!;
          final versions = (p['versions']! as Map).map((k, _) => MapEntry(k, '1.10.0'));
          tx.set('parties/$id', {...p, 'versions': versions});
        }),
      );
    } else {
      expect(
        await run(
          () => luca.setBots([const PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.easy)]),
        ),
        isNull,
      );
    }
    expect(await run(() => luca.start(game, options: game == 'tourney' ? {'field': 12} : {})), isNull);
    expect(await run(() => kit.join(luca.code!)), isNull);
    await wait();
    // Kit isn't seated, but reads the match (the party watches it).
    expect(kit.watching, isTrue);
    expect(kit.seat, -1);
    expect(kit.nowPlaying?['game'], game);
    return (luca, sam, kit, kitAccount);
  }

  Finder lounge() => find.byKey(const Key('poker lounge'));

  Future<void> toTop() async {
    final card = find.byKey(const Key('party game card'));
    await t.ensureVisible(card);
    await wait();
  }

  for (final phone in const ['small', 'small_land']) {
    testWidgets('$phone: joined after it started: home says what the party is playing, the tiles wait, '
        'the host ends it', (tester) async {
      t = tester;
      usePhone(tester, phones[phone]!);
      final (luca, _, kit, account) = await party('holdem');
      await tester.pumpWidget(
        DuelApp(
          account: account,
          setup: PlaySetup(party: kit)..mode = PlayMode.friends,
          party: kit,
        ),
      );
      await wait(900);
      await toTop();
      expect(find.byKey(const Key('party game card')), findsOneWidget);
      expect(find.text("Hold'em Sit & Go"), findsOneWidget);
      // Who's playing (in seat order), that Kit can watch, and is in the
      // next one.
      expect(find.text('Sam and Luca are playing: watch it live. You’re in the next one.'), findsOneWidget);
      expect(find.text('Other games open once it’s over.'), findsOneWidget);
      for (final k in ['home back to game', 'home rejoin', 'home end game']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
      await shot(tester, 'home_party_playing_$phone');
      // Hold'em doesn't show its table to someone watching: a live card
      // (who's at it, whose turn), then back home.
      await tester.tap(find.byKey(const Key('home watch')));
      await wait(900);
      expect(find.byKey(const Key('watch card')), findsOneWidget);
      expect(find.byKey(const Key('watch line')), findsOneWidget);
      expect(find.text('Sam'), findsWidgets);
      expect(find.text('Pip'), findsOneWidget);
      await shot(tester, 'home_party_watch_card_$phone');
      await tester.tap(find.byKey(const Key('watch leave')));
      await wait(900);
      await toTop();
      expect(find.byKey(const Key('watch card')), findsNothing);
      expect(kit.onScreen, isFalse);

      // The lounge is the party's game: lit, "On now".
      await tester.scrollUntilVisible(lounge(), 150, scrollable: find.byType(Scrollable).last);
      await wait();
      expect(find.descendant(of: lounge(), matching: find.text('On now')), findsOneWidget);
      // Another game waits, and its preview says why.
      expect(find.text('After the game'), findsWidgets);
      await shot(tester, 'home_party_tiles_$phone');
      await openFromHome(tester, 'crazy8', 'Crazy Eights', () => wait(600));
      expect(
        find.text("Your party is playing Hold'em Sit & Go. Other games open once it’s over."),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('nevermind')));
      await wait(600);

      // The host ends it: home is back to normal.
      expect(await run(luca.endGame), isNull);
      await wait(900);
      expect(find.byKey(const Key('party game card')), findsNothing);
      expect(find.text('After the game'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  testWidgets('playing, the card has Back to it; the host also has End it (asks first)', (tester) async {
    t = tester;
    usePhone(tester, phones['small']!);
    final (luca, sam, _, _) = await party('holdem');
    Future<void> card(PartyService p) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: ListenableBuilder(
              listenable: p,
              builder: (_, _) => PartyGameCard(party: p),
            ),
          ),
        ),
      ),
    );
    await card(sam);
    await wait();
    expect(find.text('You’re at the table.'), findsOneWidget);
    expect(find.byKey(const Key('home back to game')), findsOneWidget);
    expect(find.byKey(const Key('home end game')), findsNothing, reason: 'only the host ends it');
    await card(luca);
    await wait();
    expect(find.byKey(const Key('home end game')), findsOneWidget);
    expect(find.text('Other games open once it’s over, or when you end it.'), findsOneWidget);
    await shot(tester, 'home_party_card_host');
    await tester.tap(find.byKey(const Key('home end game')));
    await wait();
    expect(find.byKey(const Key('end dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('yes')));
    await wait(900);
    expect(luca.match!['result'], containsPair('reason', 'ended'));
    expect(find.byKey(const Key('party game card')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('joined after the tournament started: home says so, the lounge says you\'re in the next one', (
    tester,
  ) async {
    t = tester;
    usePhone(tester, phones['small_land']!);
    final (_, _, kit, account) = await party('tourney');
    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: kit)..mode = PlayMode.friends,
        party: kit,
      ),
    );
    await wait(900);
    await toTop();
    expect(find.text('Poker Tournament'), findsOneWidget);
    expect(
      find.textContaining(
        RegExp(r'^(Sam and Luca|Luca and Sam) are in it: watch it live\. You’re in the next one\.$'),
      ),
      findsOneWidget,
    );
    await shot(tester, 'home_party_tourney_late');
    await tester.scrollUntilVisible(lounge(), 150, scrollable: find.byType(Scrollable).last);
    await wait();
    expect(find.descendant(of: lounge(), matching: find.text('On now')), findsOneWidget);
    await tester.tap(lounge());
    await wait(900);
    final why = find.byKey(const Key('tourney why'));
    await tester.ensureVisible(why);
    await wait();
    expect(find.text('The tournament is on. You’re in the next one.'), findsOneWidget);
    expect(find.byKey(const Key('start tourney')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  }, timeout: const Timeout(Duration(minutes: 3)));
}
