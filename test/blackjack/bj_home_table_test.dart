import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/blackjack/ui/bj_controller.dart';
import 'package:duel/games/blackjack/ui/bj_lobby.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/bot_game_route.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

bool has(Key k) => find.byKey(k).evaluate().isNotEmpty;

bool on(WidgetTester t, Key k) => has(k) && t.widget<ToonButton>(find.byKey(k)).onPressed != null;

/// Plays [c] along (standing on 12 and up, no insurance) until [done].
Future<void> drive(WidgetTester tester, BjController c, bool Function() done, {int frames = 20000}) async {
  for (var i = 0; i < frames && !done(); i++) {
    await tester.pump(const Duration(milliseconds: 20));
    if (c.canInsure) c.insure(false);
    if (c.yourTurn) c.act(c.round!.current.total < 12 ? BjMove.hit : BjMove.stand);
  }
}

void main() {
  group('home setup', () {
    test('limits fit the stack; a bigger stack keeps them, a smaller one clamps', () {
      expect(HomeSetup.usual.valid, isTrue);
      expect(HomeSetup.limitsFor(500), [(5, 50), (10, 100), (25, 250)]);
      expect(HomeSetup.limitsFor(5000), homeLimits);
      final big = HomeSetup.usual.copyWith(stack: 5000, min: 100, max: 1000);
      expect(big.valid, isTrue);
      final small = big.copyWith(stack: 500);
      expect(small.valid, isTrue);
      expect(small.min * 10, lessThanOrEqualTo(500));
    });

    test('it round-trips, and a made-up one is turned away', () {
      const s = HomeSetup(stack: 5000, min: 25, max: 250, rules: BjRules(surrender: true, decks: 2));
      expect(HomeSetup.fromJson(s.toJson()), s);
      expect(HomeSetup.fromJson({'stack': 999999, 'min': 1, 'max': 1000000}), isNull);
      expect(HomeSetup.fromJson('nope'), isNull);
      final t = s.table();
      expect(t.playChips, isTrue);
      expect(t.unlock, 0);
      expect(isHomeTable(t.id), isTrue);
      expect(isHomeTable(homeTableId('abc')), isTrue);
      expect(homeTableParty(homeTableId('abc')), 'abc');
      expect(BjTable.ofDoc({'table': 'home-abc', 'home': s.toJson()})?.stack, 5000);
      expect(BjTable.ofDoc({'table': bjTables[1].id}), bjTables[1]);
    });
  });

  testWidgets('a home table plays with chips: pips and your Blackjack stats stay put; top up to the stack', (
    tester,
  ) async {
    final account = Account()..setBalance(300);
    const setup = HomeSetup(stack: 1000, min: 10, max: 100);
    final c = HomeBjController(setup: setup, account: account, rng: Random(3), pace: 0.02);
    expect(c.balance, 1000);
    expect(c.money(40), '40 chips');
    var hands = 0;
    for (var i = 0; i < 60000 && hands < 12 && c.balance >= setup.min; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (c.canDeal) {
        c.bet = min(100, c.maxBet);
        c.deal();
        hands++;
      }
      if (c.canInsure) c.insure(false);
      if (c.yourTurn) c.act(c.round!.current.total < 12 ? BjMove.hit : BjMove.stand);
    }
    await drive(tester, c, () => c.phase == BjPhase.betting);
    expect(hands, greaterThan(0));
    expect(account.balance, 300, reason: 'play chips never touch pips');
    expect(account.stats('blackjack').played, 0);
    if (c.balance < 1000) {
      expect(c.canTopUp, isTrue);
      c.topUp();
      expect(c.balance, 1000);
      expect(c.refills, 1);
    }
    expect(c.canTopUp, isFalse, reason: 'only up to the stack');
    final recap = c.endSession()!;
    expect(recap.title, 'Blackjack home table');
    c.dispose();
  });

  testWidgets('a broke home player is told to top up', (tester) async {
    final c = HomeBjController(setup: HomeSetup.usual, account: Account(), chips: 4, pace: 0.02);
    await tester.pump();
    expect(c.broke, isTrue);
    expect(c.canDeal, isFalse);
    expect(c.brokeLine, contains('Top up'));
    expect(c.canTopUp, isTrue);
    c.topUp();
    expect(c.broke, isFalse);
    c.dispose();
  });

  testWidgets('leaving a local table mid-hand: the dealer stands for you and pays the round', (tester) async {
    final account = Account()..setBalance(2000);
    final c = BjController(table: bjTables[1], account: account, rng: Random(9), pace: 0.02);
    for (var i = 0; i < 20000; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (c.canDeal) {
        c.bet = 50;
        c.deal();
      }
      if (c.canInsure) c.insure(false);
      // Your turn on a fresh hand (not a blackjack): walk away.
      if (c.yourTurn) break;
    }
    expect(c.yourTurn, isTrue);
    expect(account.balance, 1950);
    await c.leaveTable();
    expect(c.round!.settled, isTrue);
    expect(account.stats('blackjack').played, 1);
    expect(account.balance - 2000, account.stats('blackjack').net, reason: 'paid as the round ends');
    c.dispose();
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('home table on $phone: set it up, play a hand, leave; it comes back', (tester) async {
      usePhone(tester, size);
      final account = Account()..setBalance(800);
      await tester.pumpWidget(
        AccountScope(
          account: account,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            home: BjLobby(pace: 0.05, seed: 2, now: () => 0),
          ),
        ),
      );
      await tester.pump();
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const Key('home sit')), 120, scrollable: list);
      await tester.pump();
      await shot(tester, 'bj_home_card_$phone');
      await tester.tap(find.byKey(const Key('home sit')));
      await tester.pumpAndSettle();
      expect(has(const Key('home setup')), isTrue);
      await tester.tap(find.byKey(const Key('home stack 2')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('home bets 3')));
      await tester.tap(find.byKey(const Key('home bets 3')));
      await tester.pump();
      await shot(tester, 'bj_home_setup_$phone');
      await tester.ensureVisible(find.byKey(const Key('home go')));
      await tester.tap(find.byKey(const Key('home go')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(BjScreen), findsOneWidget);
      expect(find.textContaining('Home table'), findsWidgets);
      final saved = account.botGame!;
      expect(saved['home'], const HomeSetup(stack: 5000, min: 100, max: 1000).toJson());
      expect(saved['chips'], 5000);
      await shot(tester, 'bj_home_bet_$phone');
      var hands = 0, shotPlay = false;
      for (var i = 0; i < 30000; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(tester.takeException(), isNull);
        if (on(tester, const Key('deal'))) {
          if (hands == 3) break;
          await tester.tap(find.byKey(const Key('deal')));
          hands++;
        } else if (on(tester, const Key('no insurance'))) {
          await tester.tap(find.byKey(const Key('no insurance')));
        } else if (on(tester, const Key('stand'))) {
          if (!shotPlay) {
            shotPlay = true;
            await shot(tester, 'bj_home_play_$phone');
          }
          await tester.tap(find.byKey(const Key('stand')));
        }
      }
      expect(hands, 3);
      expect(account.balance, 800, reason: 'pips untouched');
      expect(account.botGame!['chips'], isNot(5000), reason: 'the save keeps your chips');
      if (on(tester, const Key('top up'))) await shot(tester, 'bj_home_topup_$phone');
      // Launch again: straight back to the home table with those chips.
      final chips = account.botGame!['chips'];
      final screen = savedBotGame(account);
      expect(screen, isNotNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(
        AccountScope(
          account: account,
          child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: screen),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(BjScreen), findsOneWidget);
      expect(account.botGame!['chips'], chips);
      await tester.tap(find.byTooltip('Leave game'));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(account.botGame, isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    });
  }
}
