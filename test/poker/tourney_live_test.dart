import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/ui/lounge_games.dart';
import 'package:duel/games/poker/ui/poker_controller.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/poker/ui/tourney_live.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/tournament.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

Widget _app(Account account, Widget home) => AccountScope(
  account: account,
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
);

Future<void> _frames(WidgetTester tester, {int n = 8, int ms = 100}) async {
  for (var k = 0; k < n; k++) {
    await tester.pump(Duration(milliseconds: ms));
  }
}

List<({String name, String look, String style})> _bots(int n) => [
  for (var i = 0; i < n; i++)
    (name: 'Bot$i', look: 'cap', style: BotStyle.values[i % BotStyle.values.length].name),
];

/// A tournament some way in, you out in 18th: the hole cam's on.
TourneyFeed _outFeed({int minutes = 4}) {
  final rng = Random(5);
  final t = Tournament.fresh(you: 'You', yourLook: 'headband', bots: _bots(17), rng: rng);
  t.you
    ..stack = 0
    ..place = 18;
  final bots = <String, PokerBot>{};
  PokerBot bot(Entrant e) =>
      bots[e.name] ??= PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: rng);
  t.advance(minutes * 60000, bot: bot, rng: rng, budget: 5000);
  return TourneyFeed(t, you: const Persona.you(), title: 'Regular', pool: 9000);
}

void main() {
  for (final phone in ['pixel9pro', 'small', 'small_land']) {
    testWidgets(
      '$phone: the seat draw, then the LIVE board: every table, the clock, standings; watch a table',
      (tester) async {
        usePhone(tester, phones[phone]!);
        final account = Account()..setBalance(1000);
        await tester.pumpWidget(
          _app(
            account,
            PokerScreen.lounge(
              lounge: const LoungeGame.tournament(TournamentTier.regular),
              pace: 0.2,
              seed: 4,
            ),
          ),
        );
        await _frames(tester);
        // The draw: your table and seat, who's with you.
        expect(find.byKey(const Key('seat draw')), findsOneWidget);
        expect(find.byKey(const Key('your draw')), findsOneWidget);
        await shot(tester, 'tourney_draw_$phone');
        await tester.tap(find.byKey(const Key('intro ok')));
        await _frames(tester, n: 30);
        expect(find.byKey(const Key('seat draw')), findsNothing);
        expect(find.byKey(const Key('tourney clock')), findsOneWidget);
        expect(find.textContaining('18 left'), findsWidgets);
        // On its side: the news desk in the panel's spare room.
        await shot(tester, 'tourney_table_$phone');
        // Upright: the ticker; no news desk.
        if (!phone.endsWith('_land')) expect(find.byKey(const Key('news desk')), findsNothing);

        // The board: three tables, the leaderboard, the prizes.
        await tester.tap(find.byKey(const Key('live board')));
        await _frames(tester);
        expect(find.byKey(const Key('tourney board')), findsOneWidget);
        expect(find.byKey(const Key('board left')), findsOneWidget);
        for (var n = 0; n < tournamentTables; n++) {
          expect(find.byKey(Key('watch table $n')), findsOneWidget);
        }
        await shot(tester, 'tourney_board_$phone');
        await tester.scrollUntilVisible(find.byKey(const Key('standing 0')), 200);
        await shot(tester, 'tourney_board_standings_$phone');
        await tester.scrollUntilVisible(find.byKey(const Key('watch table 0')), -200);

        // Watch another table: its hands as they're played, cards down
        // (you're still in).
        final board = tester.widget<TourneyBoardScreen>(find.byType(TourneyBoardScreen));
        final mine = board.feed.me!.table;
        final other = [0, 1, 2].firstWhere((n) => n != mine);
        await tester.tap(find.byKey(Key('watch table $other')));
        await _frames(tester, n: 40);
        expect(find.byType(WatchTableScreen), findsOneWidget);
        expect(find.byKey(const Key('hole cam')), findsNothing, reason: "you're still in");
        await shot(tester, 'tourney_watch_$phone');
        // Back to the board, and back to your table.
        await tester.tap(find.byKey(const Key('watch back')));
        await _frames(tester);
        await tester.tap(find.byKey(const Key('board back')));
        await _frames(tester);
        expect(find.byType(TourneyBoardScreen), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      },
    );
  }

  for (final phone in ['pixel9pro', 'small_land']) {
    testWidgets('$phone: out of it, the hole cam: every hand face up with its chances', (tester) async {
      usePhone(tester, phones[phone]!);
      final feed = _outFeed();
      final t = feed.t;
      final watched = t.liveTables.first;
      await tester.pumpWidget(_app(Account(), WatchTableScreen(feed: feed, table: watched)));
      // The tournament's clock runs; the table plays on.
      var seen = false;
      for (var k = 0; k < 300 && !seen; k++) {
        t.advance(
          t.now + 100,
          bot: (e) => PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: Random(k)),
          rng: Random(k),
        );
        feed.changed();
        await tester.pump(const Duration(milliseconds: 100));
        seen =
            find.byKey(const Key('hole cam')).evaluate().isNotEmpty &&
            find.textContaining('%').evaluate().isNotEmpty;
      }
      expect(seen, isTrue, reason: 'cards up with chances');
      // On its side: the news from every table, newest first, in the panel.
      if (phone.endsWith('_land')) {
        expect(find.byKey(const Key('news desk')), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('news '),
          ),
          findsWidgets,
        );
      } else {
        expect(find.byKey(const Key('news desk')), findsNothing);
      }
      for (var k = 0; k < 30; k++) {
        t.advance(
          t.now + 100,
          bot: (e) => PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: Random(k)),
          rng: Random(k),
        );
        feed.changed();
        await tester.pump(const Duration(milliseconds: 100));
      }
      await shot(tester, 'tourney_holecam_$phone');
      expect(tester.takeException(), isNull);
      feed.dispose();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('the board once it\'s over: the champion and the prize places', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final feed = _outFeed();
    final rng = Random(2);
    feed.t.finishFast(
      bot: (e) => PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: rng),
      rng: rng,
    );
    expect(feed.t.over, isTrue);
    await tester.pumpWidget(_app(Account(), TourneyBoardScreen(feed: feed)));
    await _frames(tester, n: 20);
    expect(find.byKey(const Key('champion')), findsOneWidget);
    expect(find.textContaining('4,500'), findsWidgets, reason: 'the winner\'s prize');
    await shot(tester, 'tourney_champion');
    expect(tester.takeException(), isNull);
  });

  testWidgets('between hands: chips as the hand left them, before the referee settles it', (tester) async {
    // A tournament with a hand just played out at some table (on the
    // clock, not yet settled: its chips are still where they started).
    final rng = Random(9);
    final t = Tournament.fresh(you: 'You', yourLook: 'headband', bots: _bots(17), rng: rng);
    t.you
      ..stack = 0
      ..place = 18;
    PokerBot bot(Entrant e) => PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: rng);
    LiveHand? played() {
      for (final tt in t.tables) {
        final h = tt.hand;
        if (h != null && h.over && !h.settled && h.after!.indexed.any((x) => x.$2 != h.stacks[x.$1])) {
          return h;
        }
      }
      return null;
    }

    for (var k = 0; k < 2000 && played() == null; k++) {
      t.advance(t.now + 50, bot: bot, rng: rng);
    }
    final lh = played()!;
    final table = t.tables.indexWhere((x) => identical(x.hand, lh));
    // This phone's clock is past the hand's end; the referee hasn't
    // settled it yet.
    final feed = TourneyFeed(t, you: const Persona.you(), title: 'Regular', pool: 0)
      ..clock = () => lh.ends! + 500;
    final c = LiveTableController.watch(feed, table);
    for (final (k, seat) in lh.seats.indexed) {
      final p = c.game.players[seat];
      if (lh.after![k] == 0) {
        expect(p.empty, isTrue, reason: 'out: gone from the table');
      } else {
        expect(
          p.stack,
          lh.after![k],
          reason: 'seat $seat: the chips it won or lost, not what it started with',
        );
      }
    }
    c.dispose();
    feed.dispose();
  });

  testWidgets('opening a table mid-hand: straight to where it is, not played through', (tester) async {
    final rng = Random(4);
    final t = Tournament.fresh(you: 'You', yourLook: 'headband', bots: _bots(17), rng: rng);
    t.you
      ..stack = 0
      ..place = 18;
    PokerBot bot(Entrant e) => PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: rng);
    // A table whose hand is all played (its moves timed up to [t]), still
    // on the screen until it ends.
    LiveHand? long() {
      for (final tt in t.tables) {
        final h = tt.hand;
        if (h != null && h.over && !h.settled && h.moves.length >= 8 && h.board.length >= 3) return h;
      }
      return null;
    }

    for (var k = 0; k < 4000 && long() == null; k++) {
      t.advance(t.now + 50, bot: bot, rng: rng);
    }
    final lh = long()!;
    final table = t.tables.indexWhere((x) => identical(x.hand, lh));
    final feed = TourneyFeed(t, you: const Persona.you(), title: 'Regular', pool: 0)
      ..clock = () => lh.t + 300;
    final c = LiveTableController.watch(feed, table)..start();
    for (var k = 0; k < 4; k++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(c.hand?.result, isNotNull, reason: 'the hand as it stands: played out');
    expect(c.phase, TablePhase.payout);
    c.dispose();
    feed.dispose();
    await tester.pump(const Duration(seconds: 10));
  });

  test('the ticker in words', () {
    const bust = TourneyEvent(1, 'bust', t: 0, table: 1, who: 'Finn', place: 12, text: 'Ada');
    expect(tickerLine(bust), 'Finn is out in 12th, by Ada · Table 2');
    expect(tickerLine(bust, me: 'Finn'), 'You are out in 12th, by Ada · Table 2');
    expect(
      tickerLine(const TourneyEvent(2, 'double', t: 0, table: 0, who: 'Ada', amount: 3200, text: 'Two pair')),
      'Ada doubles up to 3,200 with two pair · Table 1',
    );
    expect(tickerLine(const TourneyEvent(3, 'move', t: 0, table: 0, who: 'Ada')), isNull);
    expect(tickerLine(const TourneyEvent(4, 'bust', t: 0, table: 0, who: 'Bo', place: 21)), contains('21st'));
  });

  test('alone at a table with the other one full: somebody comes over, nobody waits', () {
    final rng = Random(5);
    final t = Tournament.fresh(you: 'You', yourLook: 'headband', bots: _bots(11), rng: rng);
    // Five go at once from your table; the other six sit on.
    final mine = t.you.table;
    var place = 12;
    for (final e in t.entrants.where((e) => e.table == mine && !e.you).toList()) {
      t.you.stack += e.stack;
      e
        ..stack = 0
        ..place = place--;
    }
    final bots = <String, PokerBot>{};
    PokerBot bot(Entrant e) =>
        bots[e.name] ??= PokerBot(style: e.botStyle, difficulty: Difficulty.normal, rng: rng);
    for (var i = 0; i < 400 && t.playersAt(t.you.table).length < 2 && !t.over; i++) {
      t.advance(max(t.now, t.nextDue ?? t.now), bot: bot, rng: rng, budget: 1);
    }
    expect(t.left, 7, reason: 'nobody had to go out first');
    expect(t.events.where((e) => e.kind == 'break').length, lessThan(2));
  });
}
