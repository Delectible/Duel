import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/store/cosmetics.dart';
import 'package:duel/core/store/daily.dart';
import 'package:duel/core/store/shop.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/features/friends/friends_screen.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_server.dart';
import '../online/social_fakes.dart';
import '../screens.dart';

/// Presents between friends and home's strip on screen: Luca's phone is the
/// one showing, Sam's is driven by its services.
void main() {
  late FakeServer srv;
  late WidgetTester t;
  late Phone luca, sam;

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 4; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 4));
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

  Future<void> open(WidgetTester tester, Size size, {bool dark = false}) async {
    t = tester;
    usePhone(tester, size);
    srv = socialServer();
    final account = Account()
      ..theme = dark ? ThemeChoice.dark : ThemeChoice.light
      ..name = 'Luca'
      ..setBalance(8000);
    account.setDeviceNote('age', 'yes');
    luca = Phone(srv, account: account);
    sam = Phone(
      srv,
      account: Account()
        ..name = 'Sam'
        ..setBalance(8000),
    );
    for (final p in [luca, sam]) {
      p.social.start();
      await run(() => p.social.hello(force: true));
      await run(p.party.syncWallet);
    }
    expect(await run(() => sam.social.friends.addByCode(luca.social.friendCode!)), isNull);
    await run(() => luca.social.friends.refresh());
    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: luca.party),
        party: luca.party,
      ),
    );
    await wait(1200);
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    luca.dispose();
    sam.dispose();
    addTearDown(() {
      Toon.dark = false;
      DiceStyle.chosen = DiceStyle.classic;
      ChipStyle.chosen = ChipStyle.classic;
    });
    await t.pump(const Duration(seconds: 1));
  }

  Future<void> go(Widget screen) async {
    unawaited(
      Navigator.of(t.element(find.byType(HomeScreen))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    await wait(600);
  }

  for (final (phone, dark) in [
    ('small', false),
    ('small_land', false),
    ('pixel9pro', false),
    ('pixel9pro', true),
    ('pixel9pro_land', true),
  ]) {
    final name = '$phone${dark ? '_dark' : ''}';
    testWidgets('$name: a present given in the store, and one opened from home', (tester) async {
      await open(tester, phones[phone]!, dark: dark);
      // Sam gives Luca some dice: on home at once.
      final gold = Shop.byId['dice.gold']!;
      expect(await run(() => sam.social.friends.give(luca.party.uid!, gold, 'gift-from-sam')), isNull);
      expect(sam.account.balance, 8000 - gold.price);
      await wait(1000);
      expect(find.byKey(const Key('strip gift')), findsOneWidget);
      await shot(tester, 'strip_gift_$name');
      await tester.tap(find.byKey(const Key('strip gift go')));
      await wait(1000);
      await shot(tester, 'gift_wrapped_$name');
      await tester.tap(find.byKey(const Key('gift open')));
      await wait(1200);
      await shot(tester, 'gift_opened_$name');
      expect(tester.takeException(), isNull);
      expect(luca.account.owns(gold), isTrue);
      await tester.tap(find.byKey(const Key('gift wear')));
      await wait(1000);
      expect(luca.account.dice, DiceStyle.gold);
      expect(find.byKey(const Key('strip gift')), findsNothing);
      expect(luca.account.balance, 8000, reason: 'a present is never pips');

      // Back to Sam, from their tile in Friends.
      await go(const FriendsScreen());
      await tester.tap(find.byKey(const Key('friend menu Sam')));
      await wait(600);
      await shot(tester, 'gift_menu_$name');
      await tester.tap(find.byKey(const Key('menu gift')));
      await wait(800);
      expect(find.text('For Sam'), findsOneWidget);
      expect(find.byKey(const Key('buy all')), findsNothing);
      await tester.tap(find.byKey(const Key('store felts')));
      await wait(600);
      await tester.tap(find.byKey(const Key('shelf chips')));
      await wait(600);
      await tester.ensureVisible(find.byKey(const Key('item chips.stars')));
      await wait();
      await tester.tap(find.byKey(const Key('item chips.stars')));
      await wait(600);
      await tester.ensureVisible(find.byKey(const Key('give')));
      await wait();
      await shot(tester, 'gift_store_$name');
      await tester.tap(find.byKey(const Key('give')));
      await wait(800);
      await shot(tester, 'gift_confirm_$name');
      await tester.tap(find.byKey(const Key('gift yes')));
      await wait(2000);
      expect(find.byType(StoreScreen), findsNothing, reason: 'back where you were');
      expect(luca.account.balance, 8000 - Shop.byId['chips.stars']!.price);
      expect(luca.account.ownsId('chips.stars'), isFalse);
      expect(sam.social.friends.gifts.single.item.id, 'chips.stars');
      expect(sam.social.friends.open(sam.social.friends.gifts.single), isFalse);
      await wait();
      expect(sam.account.ownsId('chips.stars'), isTrue);
      expect(tester.takeException(), isNull);
      await close();
    });
  }

  testWidgets('one they have already: the pips come back to the giver', (tester) async {
    await open(tester, phones['pixel9pro']!);
    final crown = Shop.byId['hat.crown']!;
    luca.account.buy(crown);
    await run(luca.party.syncWallet);
    expect(await run(() => sam.social.friends.give(luca.party.uid!, crown, 'gift-again-1')), isNull);
    expect(sam.account.balance, 3000);
    await wait(1000);
    await tester.tap(find.byKey(const Key('strip gift go')));
    await wait(1000);
    await tester.tap(find.byKey(const Key('gift open')));
    await wait(1200);
    expect(find.textContaining('You have one already'), findsOneWidget);
    await shot(tester, 'gift_had');
    expect(sam.account.balance, 8000);
    expect(luca.account.balance, 3000);
    await close();
  });

  testWidgets('from the store: pick a friend, then give', (tester) async {
    await open(tester, phones['small']!);
    await go(StoreScreen(item: Shop.byId['hat.crown']));
    await shot(tester, 'store_give_small');
    await tester.tap(find.byKey(const Key('give')));
    await wait(800);
    await shot(tester, 'gift_friends_small');
    await tester.tap(find.byKey(const Key('gift to Sam')));
    await wait(800);
    await tester.tap(find.byKey(const Key('gift yes')));
    await wait(1500);
    expect(find.byType(StoreScreen), findsOneWidget);
    expect(sam.social.friends.gifts.single.item.id, 'hat.crown');
    expect(tester.takeException(), isNull);
    await close();
  });

  testWidgets('larger text on a small phone: a record to give, the strip', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, phones['small']!);
    await shot(tester, 'strip_large_text');
    await go(StoreScreen(item: Shop.byId['music.ghostLight']));
    await shot(tester, 'store_give_music');
    expect(find.byKey(const Key('give')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close();
  });

  for (final phone in ['small', 'pixel9pro_land']) {
    testWidgets('$phone: home\'s strip: a friend on, then the rest, one at a time', (tester) async {
      await open(tester, phones[phone]!);
      expect(find.byKey(const Key('strip friend')), findsOneWidget);
      expect(find.byKey(const Key('strip dots')), findsNothing, reason: 'nothing else yet');
      await shot(tester, 'strip_friend_$phone');

      // Played a bit: a finished challenge first, the next one and the boss
      // after the friend.
      final a = luca.account;
      final today = a.daily;
      final (id, _) = dailyGames.firstWhere((g) => g.$1 == today.first.game);
      for (var i = 0; i < today.first.goal; i++) {
        id == 'blackjack'
            ? a.payout(id, staked: 10, back: 0)
            : a.settle(
                gameId: id,
                stake: 0,
                outcome: Outcome.loss,
                opponents: 1,
                difficulty: Difficulty.easy,
              );
      }
      a.settle(gameId: 'holdem', stake: 0, outcome: Outcome.loss, opponents: 1, difficulty: Difficulty.easy);
      await wait(800);
      expect(find.byKey(const Key('strip ready')), findsOneWidget);
      await shot(tester, 'strip_ready_$phone');
      final before = a.balance;
      await tester.tap(find.byKey(const Key('strip ready go')));
      await wait(800);
      expect(a.balance, before + today.first.reward);
      expect(find.byKey(const Key('strip friend')), findsOneWidget);
      // A swipe shows the next, the dots the one after.
      await tester.fling(find.byKey(const Key('strip friend')), const Offset(-200, 0), 900);
      await wait(800);
      expect(find.byKey(const Key('strip challenge')), findsOneWidget);
      await shot(tester, 'strip_challenge_$phone');
      await tester.tap(find.byKey(const Key('strip dots')));
      await wait(800);
      expect(find.byKey(const Key('strip boss')), findsOneWidget);
      await shot(tester, 'strip_boss_$phone');
      await tester.tap(find.byKey(const Key('strip dots')));
      await wait(800);
      // One tap on Invite: a party, and over to it.
      await tester.tap(find.byKey(const Key('strip friend go')));
      await wait(1500);
      expect(luca.party.inParty, isTrue);
      expect(tester.takeException(), isNull);
      await close();
    });
  }

  for (final (phone, open_) in [('small', 3), ('pixel9pro', 2), ('pixel9pro', 1), ('pixel9pro_land', 3)]) {
    testWidgets('$phone: home at its busiest, $open_ to go back to', (tester) async {
      await open(tester, phones[phone]!);
      final a = luca.account;
      a.settle(gameId: 'holdem', stake: 0, outcome: Outcome.loss, opponents: 1, difficulty: Difficulty.easy);
      for (final id in ['spades', 'hearts', 'crazy8'].take(open_)) {
        a
          ..saveBotGame({
            'game': id,
            'bots': 3,
            'difficulty': 'hard',
            'stake': 10,
            'opponents': 3,
            'data': const <String, Object?>{},
          })
          ..keepBotGame(id);
      }
      await wait(800);
      expect(find.byKey(const Key('strip friend')), findsOneWidget);
      expect(find.byKey(const Key('jump back in')), findsOneWidget);
      await shot(tester, 'busy_${phone}_$open_');
      // Every game to go back to is on one line, however many.
      expect(tester.getSize(find.byKey(const Key('jump back in'))).height, lessThan(90));
      await tester.tap(find.byKey(const Key('strip dots')));
      await wait(800);
      expect(find.byKey(const Key('strip challenge')), findsOneWidget);
      expect(find.textContaining('Daily challenge'), findsOneWidget);
      await shot(tester, 'busy_challenge_${phone}_$open_');
      // No boss on top of games to go back to.
      await tester.tap(find.byKey(const Key('strip dots')));
      await wait(800);
      expect(find.byKey(const Key('strip friend')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close();
    });
  }

  test('a present is kept once, and asked again answers the same', () {
    final a = Account(store: MemoryStore());
    final crown = Shop.byId['hat.crown']!;
    expect(a.receive(crown, 'g1'), isFalse);
    expect(a.owns(crown), isTrue);
    expect(a.receive(crown, 'g1'), isFalse, reason: 'the same present, its thanks lost on the way');
    expect(a.receive(crown, 'g2'), isTrue, reason: 'another one: had it');
    expect(a.receive(crown, 'g2'), isTrue);
    expect(a.balance, Account.startingBalance);
    expect(a.avatar.hat, isNot(Hat.crown), reason: 'not put on by itself');
  });
}
