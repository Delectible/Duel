import 'dart:convert';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/profile_merge.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/sound/sound.dart';
import 'package:duel/core/store/cosmetics.dart';
import 'package:duel/core/store/daily.dart';
import 'package:duel/core/store/shop.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/profile/face_screen.dart';
import 'package:duel/core/theme/sleeve.dart';
import 'package:duel/features/store/record_shop.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/shop_prices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

Widget _wrap(Widget home, Account a) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

void main() {
  testWidgets('the record player: the needle sits on the grooves while it plays, off them at rest', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    for (final (width, height) in [(260.0, 96.0), (340.0, 96.0), (400.0, 110.0), (400.0, 80.0)]) {
      for (final playing in [false, true]) {
        await tester.pumpWidget(
          _wrap(
            Scaffold(
              body: Center(
                child: SizedBox(
                  width: width,
                  height: height,
                  child: Turntable(track: Track.values.last, height: height, playing: playing),
                ),
              ),
            ),
            Account(),
          ),
        );
        // (The record never stops spinning.)
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final record = tester.getRect(
          find.descendant(of: find.byType(Turntable), matching: find.byType(SpinningRecord)),
        );
        final arm = tester.renderObject<RenderBox>(
          find.descendant(of: find.byKey(const Key('arm')), matching: find.byType(CustomPaint)),
        );
        final needle = arm.localToGlobal(Offset(arm.size.width / 2, arm.size.height * 0.88));
        final out = (needle - record.center).distance / (record.width / 2);
        await shot(tester, 'turntable_${width.round()}x${height.round()}_$playing');
        expect(out, playing ? inInclusiveRange(0.5, 0.9) : greaterThan(1.1), reason: '$width x $height');
      }
    }
  });

  tearDown(() {
    CardBack.chosen = CardBack.classic;
    TableFelt.chosen = TableFelt.classic;
  });

  test('buying takes the pips, owns and wears the item; no credit', () {
    final a = Account()..setBalance(500);
    final crown = Shop.byId['hat.crown']!;
    expect(a.owns(crown), isFalse);
    expect(a.buy(crown), isNull, reason: 'not enough pips');
    final cowboy = Shop.byId['hat.cowboy']!;
    expect(a.buy(Shop.byId['hat.bow']!), isEmpty);
    expect(a.balance, 200);
    expect(a.avatar.hat, Hat.bow);
    expect(a.buy(cowboy), isNull);
    expect(a.buy(Shop.byId['hat.bow']!), isNull, reason: 'already yours');
  });

  test('music: the first five are free, Duel\'s own cost 2,500 and play once bought', () {
    final a = Account(store: MemoryStore())..setBalance(3000);
    expect(a.owns(ShopItem.ofTrack(Track.tiki)), isTrue);
    final deal = Shop.byId['music.lateDeal']!;
    expect(deal.price, 2500);
    expect(a.owns(deal), isFalse);
    expect(a.buy(deal), isEmpty);
    expect(a.balance, 500);
    expect(a.music, Track.lateDeal);
    expect(a.wearing(deal), isTrue);
    expect(a.buy(Shop.byId['music.penthouse']!), isNull, reason: 'no credit');
    expect(Shop.forSale(ItemKind.music), hasLength(Track.values.where((t) => t.onShelf).length));
  });

  test('card backs and felts change what the tables draw', () {
    final a = Account()..setBalance(1500);
    a.buy(Shop.byId['back.ghost']!);
    a.buy(Shop.byId['felt.ocean']!);
    expect(CardBack.chosen, CardBack.ghost);
    expect(Toon.felt, TableFelt.ocean.felt);
    // Saved and back on the next launch.
    final store = MemoryStore();
    final b = Account(store: store)..setBalance(1000);
    b.buy(Shop.byId['back.stars']!);
    CardBack.chosen = CardBack.classic;
    final again = Account(store: store);
    expect(again.cardBack, CardBack.stars);
    expect(CardBack.chosen, CardBack.stars);
    expect(again.owns(Shop.byId['back.stars']!), isTrue);
  });

  test('dice, chips and saved looks: worn, saved and back, and off again', () {
    addTearDown(() {
      DiceStyle.chosen = DiceStyle.classic;
      ChipStyle.chosen = ChipStyle.classic;
    });
    final store = MemoryStore();
    final a = Account(store: store)..setBalance(5000);
    a.buy(Shop.byId['dice.cherry']!);
    a.buy(Shop.byId['chips.suits']!);
    a.saveLook(1, a.avatar);
    expect(DiceStyle.chosen, DiceStyle.cherry);
    expect(ChipStyle.chosen, ChipStyle.suits);
    DiceStyle.chosen = DiceStyle.classic;
    final again = Account(store: store);
    expect(again.dice, DiceStyle.cherry);
    expect(DiceStyle.chosen, DiceStyle.cherry);
    expect(again.chipStyle, ChipStyle.suits);
    expect(again.look(1), a.avatar);
    expect(again.look(0), isNull);
    // And they follow you to another device.
    final other = ProfileMerge.of(jsonDecode(store.data!) as Map<String, Object?>);
    expect(other['dice'], 'cherry');
    expect(other['chips'], 'suits');
    expect(other['looks'], isNotNull);
    again.wear(Shop.byId['dice.classic']!);
    expect(DiceStyle.chosen, DiceStyle.classic);
  });

  test('every price is an item, every item has the price the referee knows', () {
    for (final MapEntry(:key, :value) in shopPrices.entries) {
      expect(Shop.byId[key]?.price, value, reason: key);
    }
    expect(Shop.all.where((i) => !i.free).length, shopPrices.length);
  });

  test('the deal: something you lack, cheaper all day, gone tomorrow', () {
    Shop.deals = true;
    addTearDown(() => Shop.deals = false);
    final store = MemoryStore();
    final a = Account(store: store)..setBalance(5000);
    final deal = a.deal!;
    expect(deal.free, isFalse);
    expect(a.priceOf(deal), Shop.dealPrice(deal));
    expect(a.priceOf(deal), lessThan(deal.price));
    final other = Shop.all.firstWhere((i) => !i.free && i != deal);
    expect(a.priceOf(other), other.price);
    final before = a.balance;
    final sets = a.buy(deal)!;
    expect(sets, isEmpty);
    expect(a.balance, before - Shop.dealPrice(deal));
    // Bought: the same one is on the card all day, next launch too.
    expect(a.deal, deal);
    expect(Account(store: store).deal, deal);
    // Every day picks something; having it all, nothing.
    final picks = {for (var d = 10; d < 28; d++) Shop.dealFor('2026-12-$d', a.owns)};
    expect(picks.length, greaterThan(8));
    expect(picks.contains(deal), isFalse);
    expect(Shop.dealFor('2026-12-26', (_) => true), isNull);
  });

  test('what you wore before the store opened is yours', () {
    final store = MemoryStore()..data = '{"name":"Old","face":{"hat":"crown","extra":"monocle"},"balance":5}';
    final a = Account(store: store);
    expect(a.owns(Shop.byId['hat.crown']!), isTrue);
    expect(a.owns(Shop.byId['extra.monocle']!), isTrue);
    expect(a.owns(Shop.byId['hat.halo']!), isFalse);
  });

  test('finishing a set pays its prize once', () {
    final a = Account()..setBalance(5000);
    final pirate = Shop.collections.firstWhere((c) => c.id == 'pirate');
    for (final id in pirate.items.take(3)) {
      expect(a.buy(Shop.byId[id]!), isEmpty);
    }
    final before = a.balance;
    final last = Shop.byId[pirate.items.last]!;
    expect(a.buy(last), [pirate]);
    expect(a.balance, before - last.price + pirate.prize);
    expect(a.collectionsDone, [pirate]);
  });

  test('daily challenges count games and pay once', () {
    final a = Account();
    final today = a.daily;
    expect(today, hasLength(3));
    // Play every game a few times, winning on Hard with a stake.
    for (var round = 0; round < 6; round++) {
      for (final (id, _) in dailyGames) {
        if (id == 'blackjack') {
          a.payout(id, staked: 10, back: 20);
        } else {
          a.settle(gameId: id, stake: 1, outcome: Outcome.win, opponents: 1, difficulty: Difficulty.hard);
        }
      }
    }
    for (var i = 0; i < 3; i++) {
      expect(a.dailyDone(i), isTrue, reason: today[i].title);
    }
    final before = a.balance;
    expect(a.claimDaily(0), isTrue);
    expect(a.claimDaily(0), isFalse);
    expect(a.balance, before + today[0].reward);
    expect(a.dailyReady, 2);
  });

  test('every set names real items, every day has three challenges', () {
    for (final c in Shop.collections) {
      for (final id in c.items) {
        expect(Shop.byId[id], isNotNull, reason: id);
        expect(Shop.byId[id]!.free, isFalse, reason: id);
      }
    }
    for (var d = 1; d <= 28; d++) {
      final day = Challenge.forDay('2026-12-${d.toString().padLeft(2, '0')}');
      expect(day.map((c) => c.title).toSet(), hasLength(3));
    }
  });

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('store on $phone: try on, buy, wear; every shelf', (tester) async {
      usePhone(tester, size);
      final a = Account()..setBalance(1650);
      await tester.pumpWidget(_wrap(const StoreScreen(), a));
      await tester.pumpAndSettle();
      await shot(tester, 'store_daily_$phone');

      Future<void> tap(String key) async {
        // The shelves scroll; the tabs are at their top.
        if (key.startsWith('store ')) {
          await tester.drag(find.byType(ListView).last, const Offset(0, 3000));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      await tap('store face');
      await tap('shelf hat');
      await tap('item hat.cowboy');
      await tap('shelf extra');
      await tap('item extra.shades');
      expect(find.byKey(const Key('buy look')), findsOneWidget);
      await shot(tester, 'store_look_$phone');
      await tap('item extra.shades');
      expect(find.byKey(const Key('buy look')), findsNothing, reason: 'tapped again: off');
      await tap('shelf hat');
      await tap('item hat.cowboy');
      await tap('item hat.cowboy');
      // Tried on, not bought.
      expect(a.avatar.hat, isNot(Hat.cowboy));
      await tester.ensureVisible(find.byKey(const Key('buy')));
      await tester.pumpAndSettle();
      await shot(tester, 'store_face_$phone');
      await tester.tap(find.byKey(const Key('buy')));
      await tester.pumpAndSettle();
      expect(a.avatar.hat, Hat.cowboy);
      expect(a.balance, 900);
      expect(find.byKey(const Key('wear')), findsOneWidget);

      await tap('store backs');
      await tap('item back.ghost');
      await shot(tester, 'store_backs_$phone');
      await tap('store felts');
      await tap('item felt.midnight');
      await shot(tester, 'store_felts_$phone');
      await tap('store gameplay');
      await shot(tester, 'store_gameplay_$phone');
      await tap('store sets');
      await shot(tester, 'store_sets_$phone');

      // Music: picking a track is quiet; Listen plays it (its record turns,
      // so no settling) for previewTime, then stops by itself.
      a.setBalance(3000);
      await tap('store music');
      await tester.ensureVisible(find.byKey(const Key('item music.ghostLight')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('item music.ghostLight')));
      await tester.pumpAndSettle();
      expect(a.music, isNot(Track.ghostLight));
      expect(find.byTooltip('Listen'), findsOneWidget);
      await shot(tester, 'store_shop_$phone');
      await tester.ensureVisible(find.byKey(const Key('listen')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('listen')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byTooltip('Stop'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('buy')));
      await tester.pump(const Duration(milliseconds: 400));
      await shot(tester, 'store_music_$phone');
      await tester.pump(previewTime);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Listen'), findsOneWidget);
      await tester.tap(find.byKey(const Key('buy')));
      await tester.pumpAndSettle();
      expect(a.music, Track.ghostLight);
      expect(a.balance, 500);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('Buy all: the shelf on show, after asking; what you wear stays', (tester) async {
    usePhone(tester, phones['small']!);
    final a = Account()..setBalance(1000000);
    final hat = a.avatar.hat;
    await tester.pumpWidget(_wrap(const StoreScreen(tab: StoreTab.face), a));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shelf hat')));
    await tester.pumpAndSettle();
    final hats = Shop.forSale(ItemKind.face, part: FacePart.hat);
    final cost = hats.fold(0, (s, i) => s + i.price);
    expect(find.textContaining('Buy all ${hats.length}'), findsOneWidget);
    await tester.tap(find.byKey(const Key('buy all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy all no')));
    await tester.pumpAndSettle();
    expect(hats.where(a.owns), isEmpty, reason: 'Not now buys nothing');
    await tester.tap(find.byKey(const Key('buy all')));
    await tester.pumpAndSettle();
    await shot(tester, 'store_buy_all');
    await tester.tap(find.byKey(const Key('buy all yes')));
    await tester.pumpAndSettle();
    expect(hats.every(a.owns), isTrue);
    expect(a.avatar.hat, hat, reason: 'still wearing the same');
    expect(a.balance, greaterThanOrEqualTo(1000000 - cost), reason: 'set prizes may add some back');
    expect(find.byKey(const Key('buy all')), findsNothing, reason: 'nothing left on this shelf');
    // Music: no change to what plays.
    await tester.tap(find.byKey(const Key('store music')));
    await tester.pumpAndSettle();
    final music = a.music;
    await tester.tap(find.byKey(const Key('buy all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy all yes')));
    await tester.pumpAndSettle();
    expect(Shop.forSale(ItemKind.music).every(a.owns), isTrue);
    expect(a.music, music);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('leaving Face shows none of its part buttons on the next shelf; nothing moves', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final a = Account()..setBalance(1000000);
    await tester.pumpWidget(_wrap(const StoreScreen(tab: StoreTab.face), a));
    await tester.pumpAndSettle();
    final parts = tester.getRect(find.byKey(const Key('shelf hat')));
    final nav = tester.getRect(find.byKey(const Key('store daily')));
    // Everything on the shelf bought: the parts stay where they were.
    await tester.tap(find.byKey(const Key('buy all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy all yes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('buy all')), findsNothing);
    expect(tester.getRect(find.byKey(const Key('shelf hat'))), parts);
    await tester.tap(find.byKey(const Key('shelf eyes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('buy all')), findsOneWidget);
    expect(tester.getRect(find.byKey(const Key('shelf hat'))), parts);
    await tester.tap(find.byKey(const Key('store daily')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byKey(const Key('shelf hat')), findsNothing);
      expect(tester.getRect(find.byKey(const Key('store daily'))), nav);
    }
  });

  testWidgets('Extra Hard: bought once, kept, and merged like everything you own', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final store = MemoryStore();
    final a = Account(store: store)..setBalance(24000);
    await tester.pumpWidget(_wrap(const StoreScreen(tab: StoreTab.gameplay), a));
    await tester.pumpAndSettle();
    expect(find.text('1,000 pips to go'), findsOneWidget);
    expect(a.buyExtraHard(), isFalse);
    a.setBalance(25500);
    await tester.pumpAndSettle();
    await shot(tester, 'store_gameplay_afford');
    await tester.tap(find.byKey(const Key('buy extra_hard')));
    await tester.pumpAndSettle();
    expect(a.hasExtraHard, isFalse, reason: 'asks first');
    await tester.tap(find.byKey(const Key('buy extra_hard yes')));
    await tester.pumpAndSettle();
    expect(a.hasExtraHard, isTrue);
    expect(a.balance, 500);
    expect(Account(store: store).hasExtraHard, isTrue);
  });

  testWidgets('a set finished in one go', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final a = Account()..setBalance(5000);
    await tester.pumpWidget(_wrap(const StoreScreen(tab: StoreTab.sets), a));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('finish pirate')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy all yes')));
    await tester.pumpAndSettle();
    expect(a.collectionsDone.map((c) => c.id), ['pirate']);
    expect(find.byKey(const Key('finish pirate')), findsNothing);
  });

  testWidgets('dark, and a desktop window', (tester) async {
    addTearDown(() => Toon.dark = false);
    for (final (name, size, dark) in [
      ('dark', phones['pixel9pro']!, true),
      ('desktop', const Size(1440, 900), false),
    ]) {
      usePhone(tester, size);
      Toon.dark = dark;
      final a = Account()..setBalance(3000);
      for (final t in [StoreTab.face, StoreTab.music, StoreTab.gameplay, StoreTab.sets]) {
        await tester.pumpWidget(_wrap(StoreScreen(key: ValueKey('$name$t'), tab: t), a));
        await tester.pumpAndSettle();
        await shot(tester, 'store_${name}_${t.name}');
      }
      await tester.pumpWidget(_wrap(FaceScreen(key: ValueKey(name)), a));
      await tester.pumpAndSettle();
      await shot(tester, 'store_${name}_faces');
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("Buy all is off when you can't afford the lot", (tester) async {
    usePhone(tester, phones['small']!);
    final a = Account()..setBalance(100);
    await tester.pumpWidget(_wrap(const StoreScreen(tab: StoreTab.backs), a));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('buy all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('buy all yes')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
