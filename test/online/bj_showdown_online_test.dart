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
      Future<void> Function([int]) wait,
      Future<T> Function<T>(Future<T> Function()) run,
    })
  >
  setUpParty(WidgetTester tester) async {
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

    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: luca),
        party: luca,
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
    return (srv: srv, luca: luca, sam: sam, samAccount: samAccount, wait: wait, run: run);
  }

  ShowdownController lucaTable(WidgetTester tester) =>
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
    final luca = lucaTable(tester);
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
    for (var i = 0; i < 3000 && !(luca.over && sam.over); i++) {
      await p.wait(200);
      if (luca.canDeal) {
        await tester.tap(find.byKey(const Key('deal')));
      } else if (luca.yourTurn && luca.moves.isNotEmpty) {
        await tester.tap(find.byKey(Key(luca.round!.current.total < 12 ? 'hit' : 'stand')));
        moves++;
        if (moves == 1) await shot(tester, 'bj_showdown_play');
      }
      if (sam.canDeal) {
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
    // Both phones played back the same five rounds.
    expect(lucaSaw.keys.toSet(), {1, 2, 3, 4, 5});
    expect(samSaw, lucaSaw);
    // And end on the referee's chips.
    final chips = ((p.luca.match!['state']! as Map)['chips']! as List).cast<int>();
    expect([for (var s = 0; s < 3; s++) luca.seats[s].chips], chips);
    expect([for (var s = 0; s < 3; s++) sam.seats[s].chips], chips);
    await p.wait(500);
    expect(find.text('Back to party'), findsWidgets);
    await shot(tester, 'bj_showdown_over');
    sam.dispose();
    samLink.dispose();
  });

  testWidgets('one leaves mid-game: alone among bots, the game ends', (tester) async {
    final p = await setUpParty(tester);
    final luca = lucaTable(tester);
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
