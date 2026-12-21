import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/online_link.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/games/blackjack/ui/bj_controller.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// Blackjack Showdown with the party: Luca's phone on screen and Sam's
/// table (a controller of its own) play the rounds through the referee in
/// memory, with a bot; both play back the same cards and results.
void main() {
  Future<
    ({
      FakeServer srv,
      PartyService luca,
      PartyService sam,
      Account samAccount,
      Account lucaAccount,
      Future<void> Function([int]) wait,
      Future<T> Function<T>(Future<T> Function()) run,
    })
  >
  setUpParty(WidgetTester tester, {bool guest = false}) async {
    usePhone(tester, phones['pixel9pro']!);
    final srv = FakeServer(seed: 3);
    final account = Account()..name = 'Luca';
    final samAccount = Account()..name = 'Sam';
    final luca = PartyService(srv.player('luca'), account: account);
    final sam = PartyService(srv.player('sam'), account: samAccount);
    Future<void> wait([int ms = 300]) async {
      for (var i = 0; i < 4; i++) {
        unawaited(srv.publish());
        await tester.pump(Duration(milliseconds: ms ~/ 4));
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
      for (var i = 0; i < 400 && !done; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(done, isTrue);
      return result;
    }

    // Luca hosts; on screen is Luca's phone, or Sam's ([guest]).
    await tester.pumpWidget(
      DuelApp(
        account: guest ? samAccount : account,
        setup: PlaySetup(party: guest ? sam : luca),
        party: guest ? sam : luca,
      ),
    );
    await wait();
    await run(luca.create);
    await run(() => sam.join(luca.code!));
    await run(
      () => luca.setBots([const PartyBot(name: 'Pip', look: Look.cap, difficulty: Difficulty.normal)]),
    );
    expect(await run(() => luca.start('blackjack', options: const {'rounds': 5})), isNull);
    await wait(1500);
    return (
      srv: srv,
      luca: luca,
      sam: sam,
      samAccount: samAccount,
      lucaAccount: account,
      wait: wait,
      run: run,
    );
  }

  ShowdownController onScreen(WidgetTester tester) =>
      (tester.state(find.byType(BjScreen)) as dynamic).controllerForTests as ShowdownController;

  /// What a table showed of each round: the dealer's cards, each seat's result.
  String seen(ShowdownController c) {
    final r = c.round!;
    return '${r.dealer.join(' ')} | ${[for (var s = 0; s < c.players; s++) r.net(s)].join(',')}';
  }

  testWidgets(timeout: const Timeout(Duration(seconds: 180)), 'two phones play a Showdown to the end', (
    tester,
  ) async {
    final p = await setUpParty(tester);
    expect(find.byType(BjScreen), findsOneWidget);
    expect(find.text('Blackjack Showdown'), findsOneWidget);
    final luca = onScreen(tester);
    final samLink = OnlineLink(p.sam);
    final sam = ShowdownController(link: samLink, account: p.samAccount, pace: 0.05);
    expect(luca.players, 3);
    expect(luca.balance, 1000);
    await shot(tester, 'bj_showdown_bet');
    final lucaSaw = <int, String>{}, samSaw = <int, String>{};
    // Each round as it's paid out on each phone.
    luca.addListener(() {
      if (luca.phase == BjPhase.paid && !luca.over) lucaSaw[luca.roundNo] = seen(luca);
    });
    sam.addListener(() {
      if (sam.phase == BjPhase.paid && !sam.over) samSaw[sam.roundNo] = seen(sam);
    });
    var moves = 0;
    var sawWait = false;
    for (var i = 0; i < 3000 && !(luca.over && sam.over); i++) {
      await p.wait(200);
      // Luca's bet is in and Sam's isn't: Luca's phone says who it waits
      // for, and Sam's seat shows it.
      if (!sawWait && luca.betIn && luca.stillToBet.contains(sam.youSeat)) {
        await tester.pump();
        expect(find.textContaining('Waiting for Sam to bet'), findsWidgets);
        expect(find.byKey(Key('betting ${sam.youSeat}')), findsOneWidget);
        await shot(tester, 'bj_showdown_waiting');
        sawWait = true;
      }
      // Sam's waiting on Luca's bet: Sam's phone says so.
      if (sam.stillToBet.contains(luca.youSeat) && sam.betIn) {
        expect(sam.commentary(), contains('Waiting for Luca to bet'));
      }
      if (luca.canDeal) {
        await tester.tap(find.byKey(const Key('deal')));
      } else if (luca.yourTurn && luca.moves.isNotEmpty) {
        await tester.tap(find.byKey(Key(luca.round!.current.total < 12 ? 'hit' : 'stand')));
        moves++;
        if (moves == 1) await shot(tester, 'bj_showdown_play');
      }
      // Sam waits on Luca's first bet, so Luca's phone shows the wait.
      if (sam.canDeal && (sawWait || i >= 60)) {
        sam.bet = 40;
        sam.deal();
      } else if (sam.yourTurn && sam.moves.isNotEmpty) {
        sam.act(sam.round!.current.total < 15 ? BjMove.hit : BjMove.stand);
      }
      expect(tester.takeException(), isNull);
    }
    expect(p.luca.match!['status'], 'over');
    expect(luca.over && sam.over, isTrue);
    expect(moves, greaterThan(0));
    expect(sawWait, isTrue);
    // Both phones played back the same five rounds.
    expect(lucaSaw.keys.toSet(), {1, 2, 3, 4, 5});
    expect(samSaw, lucaSaw);
    // And end on the referee's chips.
    final chips = ((p.luca.match!['state']! as Map)['chips']! as List).cast<int>();
    expect([for (var s = 0; s < 3; s++) luca.seats[s].chips], chips);
    expect([for (var s = 0; s < 3; s++) sam.seats[s].chips], chips);
    await p.wait(500);
    expect(find.text('Back to party'), findsWidgets);
    // The end: final chips as a leaderboard, a line on how each played.
    expect(find.text('After 5 rounds'), findsOneWidget);
    expect(find.textContaining(' won'), findsNothing);
    expect(find.byKey(const Key('recap')), findsOneWidget);
    final recap = luca.recap!;
    expect(recap.players, hasLength(3));
    for (final pl in recap.players) {
      expect(recap.notesOn(pl), isNotEmpty, reason: pl.who.name);
    }
    // Luca hosts: Rematch is Luca's to start.
    expect(find.byKey(const Key('again')), findsOneWidget);
    expect(find.byKey(const Key('host rematch')), findsNothing);
    await shot(tester, 'bj_showdown_over');
    sam.dispose();
    samLink.dispose();
  });

  testWidgets(
    timeout: const Timeout(Duration(seconds: 180)),
    "a guest's end has no Rematch: the host's starts it",
    (tester) async {
      final p = await setUpParty(tester, guest: true);
      final sam = onScreen(tester);
      final lucaLink = OnlineLink(p.luca);
      final luca = ShowdownController(link: lucaLink, account: p.lucaAccount, pace: 0.05);
      expect(sam.startsRematch, isFalse);
      expect(luca.startsRematch, isTrue);
      for (var i = 0; i < 3000 && !(luca.over && sam.over); i++) {
        await p.wait(200);
        if (sam.canDeal) {
          await tester.tap(find.byKey(const Key('deal')));
        } else if (sam.yourTurn && sam.moves.isNotEmpty) {
          await tester.tap(find.byKey(const Key('stand')));
        }
        if (luca.canDeal) {
          luca.bet = 60;
          luca.deal();
        } else if (luca.yourTurn && luca.moves.isNotEmpty) {
          luca.act(BjMove.stand);
        }
        expect(tester.takeException(), isNull);
      }
      await p.wait(500);
      expect(find.text('Back to party'), findsWidgets);
      expect(find.byKey(const Key('again')), findsNothing);
      expect(find.byKey(const Key('host rematch')), findsOneWidget);
      expect(find.textContaining('Waiting for Luca to start a rematch'), findsOneWidget);
      await shot(tester, 'bj_showdown_over_guest');
      // Luca's Rematch starts the next game at once (no vote from Sam).
      expect(((p.luca.match!['rematch'] as List?) ?? const []).contains('sam'), isFalse);
      expect(lucaLink.rematchLabel, 'Rematch');
      final old = p.luca.match!['id'];
      lucaLink.rematch!();
      for (var i = 0; i < 40 && p.sam.match!['id'] == old; i++) {
        await p.wait(100);
      }
      expect(p.sam.match!['id'], isNot(old));
      expect(p.sam.match!['status'], 'live');
      luca.dispose();
      lucaLink.dispose();
    },
  );

  testWidgets('one leaves mid-game: alone among bots, the game ends', (tester) async {
    final p = await setUpParty(tester);
    final luca = onScreen(tester);
    for (var i = 0; i < 50 && !luca.canDeal; i++) {
      await p.wait(200);
    }
    await tester.tap(find.byKey(const Key('deal')));
    await p.wait(1000);
    expect(luca.betIn, isTrue);
    expect(await p.run(p.sam.forfeit), isNull);
    await p.wait(1500);
    expect(p.luca.match!['status'], 'over');
    expect((p.luca.match!['result']! as Map)['reason'], 'ended');
    expect(find.text('Game ended'), findsOneWidget);
    expect(find.text('Back to party'), findsWidgets);
  });
}
