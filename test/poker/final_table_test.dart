import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/achievements.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/lounge/lounge_play.dart';
import 'package:duel/games/poker/lounge/lounge_screen.dart';
import 'package:duel/games/poker/ui/final_table.dart';
import 'package:duel/games/poker/ui/lounge_games.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/sit_and_go.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'poker_screen_test.dart' show settleButtons, shuffleAndDeal, yourTurn;

Widget _app(Account account, Widget home) => AccountScope(
  account: account,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

/// One Final Table between bots: seat 0 a solid Hard player (no truce for
/// it), seats 1 to 5 the bosses as they play there ([truce]: keeping it).
/// Seat 0's finishing place.
int _simulate(int seed, {required bool truce, required bool bosses}) {
  final rng = Random(seed);
  final g = SitAndGo(names: List.generate(6, (i) => 'p$i'), config: SitAndGoConfig.forPlayers(6), rng: rng);
  final bots = [
    PokerBot(style: BotStyle.grinder, difficulty: Difficulty.hard, rng: rng),
    for (var i = 1; i <= 5; i++)
      bosses
          ? FinalTable.bot(FinalTable.at(i), rng, null)
          : PokerBot(style: FinalTable.at(i).rival.style, difficulty: Difficulty.hard, rng: rng),
  ];
  if (bosses) {
    for (final p in g.players.skip(1)) {
      p.stack = FinalTable.bossStack;
    }
  }
  final reads = TableReads(6);
  var hands = 0;
  while (!g.isOver && g.players[0].place == null && hands++ < 1000) {
    final h = g.startHand();
    reads.startHand(h, g.handSeats);
    while (h.result == null) {
      if (h.toAct == null) {
        h.nextStreet();
        continue;
      }
      final seat = g.handSeats[h.toAct!];
      var m = bots[seat].think(h, reads: reads, seats: g.handSeats).move;
      final left = g.players.where((p) => p.seat != 0 && p.place == null).length;
      if (truce && seat != 0 && left >= FinalTable.truceUntil) {
        final k = g.handSeats.indexOf(0);
        final you = k < 0 ? null : h.players[k];
        final p = h.players[h.toAct!];
        m = FinalTable.truced(
          m,
          youIn: you != null && !you.folded,
          youAllIn: you != null && you.allIn,
          shove: m.kind == MoveKind.raise && m.amount >= p.stack + p.bet,
          toCall: h.legalMoves().callAmount,
          roll: rng.nextDouble(),
        );
      }
      reads.observe(h, g.handSeats, m);
      h.apply(m);
    }
    reads.endHand(h, g.handSeats, number: hands);
    g.finishHand();
  }
  return g.players[0].place ?? 1;
}

void main() {
  test('the truce: no betting into each other with you out; checked down with you all in; shoves stand', () {
    const raise = Move.raiseTo(300);
    Move t({bool youIn = false, bool allIn = false, bool shove = false, int toCall = 0, double roll = 0.5}) =>
        FinalTable.truced(raise, youIn: youIn, youAllIn: allIn, shove: shove, toCall: toCall, roll: roll);
    expect(t().kind, MoveKind.check);
    expect(t(toCall: 50).kind, MoveKind.call);
    expect(t(roll: 0.95).kind, MoveKind.raise, reason: 'now and then they forget');
    expect(
      t(youIn: true, allIn: true, roll: 0.95).kind,
      MoveKind.check,
      reason: 'all in: always checked down',
    );
    expect(t(youIn: true).kind, MoveKind.raise, reason: 'you in the hand: poker as usual');
    expect(t(shove: true).kind, MoveKind.raise);
    expect(
      FinalTable.truced(
        const Move.fold(),
        youIn: false,
        youAllIn: false,
        shove: false,
        toCall: 9,
        roll: 0,
      ).kind,
      MoveKind.fold,
    );
  });

  test('whole Final Tables play out between bots, truce, bigger boss stacks and all', () {
    const games = 8;
    var place = 0;
    for (var s = 0; s < games; s++) {
      final p = _simulate(s, truce: true, bosses: true);
      expect(p, inInclusiveRange(1, 6));
      place += p;
    }
    // ignore: avoid_print
    print('a solid Hard bot in seat 0: average place ${place / games} of 6');
  });

  test('the table: five bosses up the ladder, a sharper level each, last one standing', () {
    final c = PokerController(bots: 5, difficulty: Difficulty.hard, pace: 0, rng: Random(1), finale: true);
    expect([for (final p in c.personas.skip(1)) p.name], [for (final b in Boss.ladder) b.name]);
    expect(c.styles.skip(1), [for (final b in Boss.ladder) b.rival.style]);
    expect(c.title, FinalTable.name);
    expect(c.bossAt(0), isNull);
    expect(c.bossAt(5), Boss.ladder.last);
    expect(c.truce, isTrue);
    expect(
      [for (final p in c.game.players) p.stack],
      [1500, for (var i = 0; i < 5; i++) FinalTable.bossStack],
    );
    expect(c.rival, isNull);
    c.dispose();
  });

  testWidgets('hidden until Madame Nine is beaten: no row, trophy, achievement or tip', (tester) async {
    usePhone(tester, phones['small']!);
    final account = Account()
      ..setBalance(100000)
      ..bossBeaten(3);
    await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 3)));
    await tester.pump();
    expect(find.byKey(const Key('lounge row finale')), findsNothing);
    expect(find.byKey(const Key('finale tip')), findsNothing);
    expect(find.textContaining('Final Table'), findsNothing);
    expect(find.text('Worth knowing'), findsNothing);
    await tester.pumpWidget(_app(account, const LoungeScreen()));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const Key('trophy shelf')), 300);
    expect(find.byKey(const Key('trophy finale')), findsNothing);
    await tester.scrollUntilVisible(find.textContaining('Achievements  '), 300);
    expect(find.textContaining('/ ${Achievement.values.length - 1}'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('achievement mainEvent')), 300);
    await tester.pump();
    expect(find.byKey(const Key('achievement finalTable')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('once open: the trophy and achievement show; won, the title too', (tester) async {
    usePhone(tester, phones['small']!);
    final account = Account()..bossBeaten(4);
    await tester.pumpWidget(_app(account, const LoungeScreen()));
    await tester.pump();
    expect(find.byKey(const Key('lounge title')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('trophy finale')), 300);
    expect(find.byKey(const Key('trophy finale')), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Achievements  '), 300);
    expect(find.textContaining('/ ${Achievement.values.length}'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('achievement finalTable')), 300);
    account
      ..earn(Achievement.finalTable)
      ..rivalResult(FinalTable.record, won: true);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(account, const LoungeScreen()));
    await tester.pump();
    expect(find.byKey(const Key('lounge title')), findsOneWidget);
    expect(find.text(FinalTable.title), findsWidgets);
    await shot(tester, 'finale_lounge_title_small');
    await tester.pumpWidget(const SizedBox());
  });

  for (final phone in ['small', 'small_land']) {
    testWidgets('$phone: Madame Nine beaten: the warning, then the Final Table against all five bosses', (
      tester,
    ) async {
      usePhone(tester, phones[phone]!);
      final account = Account()
        ..setBalance(60000)
        ..bossBeaten(4);
      await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 4)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const Key('finale tip')), findsOneWidget);
      expect(find.textContaining("They aren't too happy about it"), findsOneWidget);
      await shot(tester, 'finale_tip_$phone');
      await tester.tap(find.byKey(const Key('intro ok')));
      for (var k = 0; k < 8; k++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('finale tip')), findsNothing);
      expect(account.sawTip(FinalTable.tip), isTrue);
      expect(find.byKey(const Key('lounge row finale')), findsOneWidget);
      await shot(tester, 'finale_row_$phone');

      await tester.ensureVisible(find.byKey(const Key('play finale')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('play finale')));
      for (var k = 0; k < 12; k++) {
        await tester.pump(const Duration(milliseconds: 70));
      }
      expect(find.byType(PokerScreen), findsOneWidget);
      expect(account.balance, 60000 - FinalTable.stake);
      expect(account.loungeGame()?['finale'], isTrue);
      Finder atTable(String text) => find.descendant(of: find.byType(PokerScreen), matching: find.text(text));
      expect(atTable(FinalTable.name), findsOneWidget);
      for (final b in Boss.ladder) {
        expect(atTable(b.name), findsOneWidget);
      }
      // The bosses say hello, one after another (the first bubble settled).
      await tester.pump(const Duration(milliseconds: 500));
      await shot(tester, 'finale_table_$phone');

      // All in every hand until it's over.
      for (var i = 0; i < 40000; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        if (find.byKey(const Key('over title')).evaluate().isNotEmpty) break;
        if (await shuffleAndDeal(tester)) continue;
        if (!yourTurn()) continue;
        await settleButtons(tester);
        final raise = tester.widget<ToonButton>(find.byKey(const Key('raise')));
        if (raise.onPressed != null) {
          await tester.tap(find.byKey(const Key('raise')));
          await settleButtons(tester);
          if (find.byKey(const Key('quick All-in')).evaluate().isNotEmpty) {
            await tester.tap(find.byKey(const Key('quick All-in')));
            await tester.pump();
          }
          if (find.byKey(const Key('confirm raise')).evaluate().isNotEmpty) {
            await tester.tap(find.byKey(const Key('confirm raise')));
          }
        } else {
          await tester.tap(find.byKey(const Key('call')));
        }
      }
      expect(find.byKey(const Key('over title')), findsOneWidget);
      expect(find.byKey(const Key('last word')), findsOneWidget);
      await tester.pump(const Duration(seconds: 1)); // the card fades in
      await shot(tester, 'finale_over_$phone');
      final rec = account.rivalRecord(FinalTable.record);
      expect(rec.wins + rec.losses, 1);
      expect(account.loungeGame(), isNull);
      expect(account.memoryOf('Captain Chaos').hands, greaterThan(0), reason: 'every boss remembers you');
      final won = rec.wins == 1;
      expect(account.earned.containsKey(Achievement.finalTable), won);
      if (!won) expect(account.balance, 60000 - FinalTable.stake);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  for (final phone in ['small', 'small_land']) {
    testWidgets('$phone: the bosses greet you, one after another, as they remember you', (tester) async {
      usePhone(tester, phones[phone]!);
      final account = Account()
        ..bossBeaten(4)
        ..rivalResult(FinalTable.record, won: false);
      await tester.pumpWidget(_app(account, PokerScreen.lounge(lounge: const LoungeGame.finale(), seed: 2)));
      final said = <String>{};
      for (var k = 0; k < 60; k++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (k == 25) await shot(tester, 'finale_hello_$phone');
        for (final line in ['Attempt number 2', "Couldn't stay away", 'saved you a biscuit']) {
          if (find.textContaining(line).evaluate().isNotEmpty) said.add(line);
        }
      }
      expect(said, hasLength(3), reason: 'they remember last time');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });
  }

  testWidgets('a Final Table left mid-way carries on: the same bosses, no second stake', (tester) async {
    usePhone(tester, phones['small']!);
    final account = Account()
      ..setBalance(60000)
      ..bossBeaten(4)
      ..tipShown(FinalTable.tip);
    await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 5)));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('play finale')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('play finale')));
    for (var k = 0; k < 6; k++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 20000; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (((account.loungeGame()?['game'] as Map?)?['hands'] as int? ?? 0) >= 2) break;
      if (await shuffleAndDeal(tester)) continue;
      if (yourTurn()) {
        await settleButtons(tester);
        await tester.tap(find.byKey(const Key('fold')));
      }
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    final game = LoungeGame.fromSave(account.loungeGame());
    expect(game?.finale, isTrue);
    expect(game?.label, FinalTable.name);
    await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 5)));
    await tester.pump();
    expect(find.byKey(const Key('lounge continue')), findsOneWidget);
    await shot(tester, 'finale_continue_small');
    await tester.tap(find.byKey(const Key('continue lounge game')));
    for (var k = 0; k < 10; k++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(FinalTable.name), findsOneWidget);
    expect(account.balance, 60000 - FinalTable.stake);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
