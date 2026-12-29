import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/debug/developer.dart';
import 'package:duel/core/recap/player_card.dart';
import 'package:duel/core/recap/rating.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/core/store/gameplay.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/poker_notes.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/poker/ui/table_view.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'poker_screen_test.dart' show settleButtons, shuffleAndDeal, yourTurn;

Future<void> _slide(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<PokerController> _table(WidgetTester tester, Difficulty d, {bool ranks = false}) async {
  final account = Account()..setBalance(50000);
  if (ranks) {
    Developer.grantAll.value = true;
    expect(account.buyGameplay(rankings), isTrue);
    Developer.grantAll.value = false;
  }
  await tester.pumpWidget(
    AccountScope(
      account: account,
      child: MaterialApp(
        theme: Toon.theme(),
        home: PokerScreen(bots: 3, difficulty: d, pace: 0.05, seed: 3),
      ),
    ),
  );
  for (var i = 0; i < 4000 && !yourTurn(); i++) {
    await tester.pump(const Duration(milliseconds: 20));
    await shuffleAndDeal(tester);
  }
  await settleButtons(tester);
  return tester.widget<TableView>(find.byType(TableView)).c;
}

void main() {
  for (final phone in ['pixel9pro', 'small_land']) {
    testWidgets('$phone: Extra Hard is played from memory: no odds, no reads, no past hands', (tester) async {
      usePhone(tester, phones[phone]!);
      final c = await _table(tester, Difficulty.extraHard, ranks: true);
      expect(c.fromMemory, isTrue);
      expect(find.byKey(const Key('odds')), findsNothing);
      expect(find.text('Odds are off at Extra Hard'), findsOneWidget, reason: 'said once, the first hand');
      await shot(tester, 'memory_table_$phone');
      // Past hands: why not.
      await tester.tap(find.byKey(const Key('history')));
      await _slide(tester);
      expect(find.textContaining('Past hands are off'), findsOneWidget);
      await shot(tester, 'memory_hands_$phone');
      await tester.tapAt(const Offset(20, 40));
      await _slide(tester);
      // Someone's card: who they are and their rank, nothing noticed for you.
      await tester.tap(find.byKey(const Key('read 1')));
      await _slide(tester);
      expect(find.byType(RankPanel), findsOneWidget);
      expect(find.byKey(const Key('no help note')), findsWidgets);
      expect(find.textContaining('a read in ~'), findsNothing);
      expect(find.textContaining('your first game together'), findsOneWidget);
      await shot(tester, 'memory_card_$phone');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('any other level keeps its help', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final c = await _table(tester, Difficulty.hard);
    expect(c.fromMemory, isFalse);
    expect(find.byKey(const Key('odds')), findsOneWidget);
    expect(find.byType(NoHelpNote), findsNothing);
    await tester.tap(find.byKey(const Key('read 1')));
    await _slide(tester);
    expect(find.byType(NoHelpNote), findsNothing);
    expect(find.byType(RankPanel), findsNothing, reason: 'ranks aren\'t theirs yet');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  group('cash tables and your rank', () {
    test('fifty hands move it once, by how they went, and not by much', () {
      double after(double won) {
        final a = Account();
        for (var i = 0; i < CashRun.block - 1; i++) {
          a.cashHand(won, 1000, null);
        }
        expect(a.notebook.record('holdem').rating.games, 0);
        a.cashHand(won, 1000, null);
        final r = a.notebook.record('holdem').rating;
        expect(r.games, 1);
        expect(a.notebook.record('holdem').cash.hands, 0);
        return r.value;
      }

      final up = after(1), down = after(-1);
      expect(up, greaterThan(Ratings.start));
      expect(down, lessThan(Ratings.start));
      expect(up - Ratings.start, lessThan(40), reason: 'one evening is mostly luck');
    });

    test('getting up and sitting down again throws nothing away', () {
      final a = Account();
      for (var i = 0; i < 20; i++) {
        a.cashHand(-2, 1200, 'high $i');
      }
      // The same hand shown again (the app reopened) isn't another.
      a.cashHand(-2, 1200, 'high 19');
      final cash = a.notebook.record('holdem').cash;
      expect([cash.hands, cash.won, cash.table], [20, -40, 24000]);
      expect(CashRun.fromJson(cash.toJson()).toJson(), cash.toJson());
      expect(a.notebook.record('holdem').played, 0, reason: 'no game won or lost');
    });
  });

  test('a tournament counts the whole field, and weighs more than a table', () {
    GameRecap game(int players, List<({double rating, double score})> field) => GameRecap(
      gameId: 'holdem',
      title: 'Poker',
      difficulty: Difficulty.normal,
      notes: const PokerNotes(),
      weight: pokerWeight(players),
      field: field,
      players: [
        for (var i = 0; i < 2; i++)
          RecapPlayer(who: const Persona.you(), place: i + 1, line: '', traits: const {}, you: i == 0),
      ],
    );
    double gain(GameRecap g) {
      final a = Account()..recordGame(g);
      return a.notebook.record('holdem').rating.value - Ratings.start;
    }

    final alone = gain(game(2, const []));
    final field = gain(game(18, List.filled(16, (rating: 1000.0, score: 1.0))));
    expect(field, greaterThan(alone * 2));
    expect(pokerWeight(27), greaterThan(pokerWeight(18)));
    // Out in the middle of it: about nothing.
    final middle = gain(game(18, [for (var i = 0; i < 16; i++) (rating: 1000.0, score: i < 7 ? 1.0 : 0.0)]));
    expect(middle.abs(), lessThan(field / 4));
  });
}
