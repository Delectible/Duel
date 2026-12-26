import 'dart:convert';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/poker_room.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/lounge/lounge_modes.dart';
import 'package:duel/games/poker/lounge/lounge_play.dart';
import 'package:duel/games/poker/lounge/lounge_room.dart';
import 'package:duel/games/poker/lounge/lounge_screen.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel/games/poker/ui/lounge_games.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

/// The lounge's Hold'em / five-card draw switch (1.17): one setting for
/// all four ways in, remembered, the room red instead of blue.
void main() {
  Widget app(Account account, Widget home) => AccountScope(
    account: account,
    child: PlaySetupScope(
      setup: PlaySetup(),
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
    ),
  );

  Future<void> away(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }

  for (final MapEntry(key: phone, value: size) in phones.entries) {
    testWidgets('$phone: the switch lights the room red, for every table', (tester) async {
      usePhone(tester, size);
      final account = Account()..bonus('test', 400000);
      await tester.pumpWidget(app(account, const LoungeScreen()));
      await tester.pump(const Duration(milliseconds: 400));
      final blue = Lounge.navy;
      expect(PokerRoom.red, 0);
      await tester.tap(find.byKey(const Key('poker draw')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(PokerRoom.red, inExclusiveRange(0, 1), reason: 'it goes over smoothly');
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        isNot(anyOf(blue, const Color(0xFF3A0F1C))),
      );
      await shot(tester, 'five_mid_$phone');
      await tester.pumpAndSettle();
      expect(PokerRoom.red, 1);
      expect(account.poker, PokerVariant.draw);
      await shot(tester, 'five_lounge_$phone');

      Future<void> open(String id) async {
        await tester.ensureVisible(find.byKey(Key('lounge $id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('lounge $id')));
        await tester.pumpAndSettle();
        await shot(tester, 'five_${id}_$phone');
      }

      await open('sitgo');
      expect(find.text('Five-card draw'), findsWidgets);
      expect(find.byKey(const Key('choice 1')), findsNothing);
      await tester.tap(find.byKey(const Key('nevermind')));
      await tester.pumpAndSettle();

      await open('cash');
      expect(find.byKey(const Key('table drawKitchen')), findsOneWidget);
      expect(find.byKey(const Key('table drawPenthouse')), findsOneWidget);
      expect(find.byKey(const Key('table kitchen')), findsNothing);
      await tester.tap(find.byKey(const Key('lobby back')));
      await tester.pumpAndSettle();

      for (final id in ['tournament', 'bosses']) {
        await open(id);
        await tester.tap(find.byKey(const Key('mode back')));
        await tester.pumpAndSettle();
      }
      // And back again.
      await tester.drag(find.byKey(const Key('lounge')), const Offset(0, 900));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('poker holdem')));
      await tester.pumpAndSettle();
      expect(PokerRoom.red, 0);
      expect(Lounge.navy, blue);
      expect(tester.takeException(), isNull);
      await away(tester);
    });

    testWidgets('$phone: a five-card cash table: dealt five, the swap, a red cloth', (tester) async {
      usePhone(tester, size);
      final account = Account()
        ..bonus('test', 400000)
        ..poker = PokerVariant.draw;
      await tester.pumpWidget(app(account, const CashLobbyScreen(pace: 0.05)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.byKey(const Key('table drawPenthouse')));
      await tester.pumpAndSettle();
      await shot(tester, 'five_cash_low_$phone');
      final locked = Account()..poker = PokerVariant.draw;
      expect(LocalCashTables.at(0, locked.poker), hasLength(4));
      final stake = LocalCashTables.at(0, PokerVariant.draw).first;
      await tester.pumpWidget(
        app(account, CashScreen(table: stake, buyIn: 1000, seat: null, pace: 0.05, seed: 3)),
      );
      await tester.pump();
      PokerController table() => tester.widget<TableView>(find.byType(TableView)).c;
      expect(table().isDraw, isTrue);
      expect(PokerRoom.red, 1);
      var swaps = 0, hands = 0;
      for (var i = 0; i < 1500 && hands < 4; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        final c = table();
        if (c.phase == TablePhase.shuffle) {
          c.shuffleDeck();
          c.deal();
        }
        if (c.yourSwap) {
          expect(c.handPlayer(0)!.hole, hasLength(5));
          if (swaps == 0) await shot(tester, 'five_cash_swap_$phone');
          c.act(const Move.swap(3));
          swaps++;
        } else if (c.yourTurn) {
          final legal = c.hand!.legalMoves();
          c.act(legal.canCheck ? const Move.check() : const Move.call());
        }
        if (c.waitingForYou) {
          hands++;
          c.nextHand();
        }
      }
      expect(swaps, greaterThan(0));
      expect(tester.takeException(), isNull);
      await away(tester);
    });
  }

  testWidgets('a boss and the Final Table play five-card draw, kept apart from Hold’em’s', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final store = MemoryStore();
    final account = Account(store: store)
      ..bonus('test', 400000)
      ..poker = PokerVariant.draw;
    final boss = LoungeGame.boss(Boss.ladder.first, variant: PokerVariant.draw);
    await tester.pumpWidget(app(account, PokerScreen.lounge(lounge: boss, pace: 0.05, seed: 3)));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await shot(tester, 'five_boss');
    expect(tester.widget<TableView>(find.byType(TableView)).c.isDraw, isTrue);
    for (var i = 0; i < 1500 && account.loungeGame('bosses.draw') == null; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      final c = tester.widget<TableView>(find.byType(TableView)).c;
      if (c.phase == TablePhase.shuffle) {
        c.shuffleDeck();
        c.deal();
      }
      if (c.yourSwap) {
        c.act(const Move.swap(0));
      } else if (c.yourTurn) {
        c.act(const Move.fold());
      }
      if (c.waitingForYou) c.nextHand();
    }
    expect(account.loungeGame('bosses.draw'), isNotNull);
    expect(account.loungeGame('bosses'), isNull);
    await away(tester);

    // Saved and read back: Continue shows with this poker only.
    final again = Account(store: store);
    expect(again.poker, PokerVariant.draw);
    expect(LoungeGame.fromSave(again.loungeGame('bosses.draw'))!.variant, PokerVariant.draw);
    await tester.pumpWidget(app(again, const BossTablesScreen()));
    await tester.pump();
    expect(find.byKey(const Key('continue lounge game')), findsOneWidget);
    await shot(tester, 'five_bosses_continue');
    again.poker = PokerVariant.holdem;
    await tester.pump();
    expect(find.byKey(const Key('continue lounge game')), findsNothing);

    await tester.pumpWidget(
      app(
        account,
        PokerScreen.lounge(lounge: const LoungeGame.finale(variant: PokerVariant.draw), pace: 0.05, seed: 3),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    final c = tester.widget<TableView>(find.byType(TableView)).c;
    expect(c.isDraw, isTrue);
    expect(c.personas, hasLength(6));
    expect(tester.takeException(), isNull);
    await away(tester);
  });

  for (final phone in ['pixel9pro', 'small', 'small_land', 'pixel9pro_land']) {
    testWidgets('$phone: the four rooms are laid out alike; "How it works" is a few short lines', (
      tester,
    ) async {
      usePhone(tester, phones[phone]!);
      final account = Account()..bonus('test', 9000000);
      for (var r = 0; r < Boss.ladder.length; r++) {
        account.bossBeaten(r);
      }
      await tester.pumpWidget(app(account, const LoungeScreen()));
      await tester.pump(const Duration(milliseconds: 400));
      for (final (id, mode) in [
        ('sitgo', LoungeMode.sitAndGo),
        ('cash', LoungeMode.cash),
        ('tournament', LoungeMode.tournament),
        ('bosses', LoungeMode.bosses),
      ]) {
        await tester.ensureVisible(find.byKey(Key('lounge $id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('lounge $id')));
        await tester.pumpAndSettle();
        expect(find.byType(LoungeRoom), findsOneWidget);
        expect(find.byType(LoungeOffer), findsWidgets);
        await shot(tester, 'room_${id}_$phone');
        if (id == 'bosses') {
          await tester.ensureVisible(find.byKey(const Key('play finale')));
          await tester.pumpAndSettle();
          await shot(tester, 'room_finale_$phone');
          await tester.ensureVisible(find.text('How it works'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('How it works'));
        await tester.pumpAndSettle();
        await shot(tester, 'how_${id}_$phone');
        for (final line in mode.how) {
          expect(line.length, lessThan(110), reason: line);
        }
        await tester.tap(find.byKey(const Key('how back')));
        await tester.pumpAndSettle();
        final back = find.byTooltip('Back').first;
        await tester.ensureVisible(back);
        await tester.pumpAndSettle();
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(find.byType(LoungeRoom), findsNothing);
      }
      expect(tester.takeException(), isNull);
      await away(tester);
    });
  }

  test('a five-card tournament saved by 1.16 finds its own place', () {
    final store = MemoryStore()
      ..save(
        jsonEncode({
          'lounge': {
            'kind': 'tournament',
            'tier': 'regular',
            'stake': 500,
            'game': {'game': 'draw'},
          },
        }),
      );
    final a = Account(store: store);
    expect(a.loungeGame('tournament'), isNull);
    expect(a.loungeGame('tournament.draw'), isNotNull);
  });
}
