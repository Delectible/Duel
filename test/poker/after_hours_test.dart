import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/debug/developer.dart';
import 'package:duel/core/store/gameplay.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/poker/lounge/lounge_play.dart';
import 'package:duel/games/poker/ui/lounge_games.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/hand_eval.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';

/// An account that owns After Hours.
Account _late() {
  Developer.grantAll.value = true;
  final a = Account()..setBalance(100000);
  expect(a.buyGameplay(afterHours), isTrue);
  Developer.grantAll.value = false;
  return a;
}

Widget _app(Account account, Widget home) => AccountScope(
  account: account,
  child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
);

PokerBot _bot(int rung, int seed) {
  final b = Boss.lateLadder[rung];
  return PokerBot(style: b.rival.style, difficulty: b.difficulty, rng: Random(seed), quirk: b.quirk);
}

/// Heads-up, seat 1 to act on the last card: both checked it down, or
/// ([quiet] false) the turn was bet and called. [bet]: seat 0 bets that
/// share of the pot into them.
(PokerHand, TableReads) _river(int seed, {double? bet, bool quiet = true}) {
  final h = PokerHand(
    players: [HandPlayer(seat: 0, stack: 4000), HandPlayer(seat: 1, stack: 4000)],
    // Seat 0 acts first after the flop when seat 1 has the button.
    button: 1,
    smallBlind: 10,
    bigBlind: 20,
    rng: Random(seed),
  );
  final reads = TableReads(2)..startHand(h, const [0, 1]);
  void go(Move m) {
    reads.observe(h, const [0, 1], m);
    h.apply(m);
  }

  // (Raised and called, so there's a pot to bet at.)
  go(const Move.raiseTo(160));
  while (true) {
    if (h.toAct == null) {
      h.nextStreet();
      continue;
    }
    if (h.street == Street.river) break;
    if (!quiet && h.street == Street.turn && h.currentBet == 0) {
      go(Move.raiseTo(h.pot));
    } else {
      go(h.legalMoves().canCheck ? const Move.check() : const Move.call());
    }
  }
  if (h.toAct == 0) go(bet == null ? const Move.check() : Move.raiseTo(max(20, (h.pot * bet).round())));
  expect(h.toAct, 1);
  return (h, reads);
}

void main() {
  group('what each of them does now', () {
    const hands = 80;

    test('Lou folds the river to a big bet, and still pays a small one', () {
      int folds(double bet) {
        var n = 0;
        for (var k = 0; k < hands; k++) {
          final (h, reads) = _river(k, bet: bet);
          if (_bot(0, k).think(h, reads: reads, seats: const [0, 1]).move.kind == MoveKind.fold) n++;
        }
        return n;
      }

      expect(folds(1), greaterThan(hands * 0.6));
      expect(folds(0.3), 0);
    });

    test('Granny bets the last card after a round nobody bet with nothing, and checks when she has it', () {
      // How often she'd win a showdown when she bets, and when she checks.
      ({double bets, double checks}) wins({required bool quiet}) {
        var bets = 0, betsWon = 0, checks = 0, checksWon = 0;
        for (var k = 0; k < 160; k++) {
          final (h, reads) = _river(k, quiet: quiet);
          final won =
              evaluateHand([
                ...h.players[1].hole,
                ...h.board,
              ]).compareTo(evaluateHand([...h.players[0].hole, ...h.board])) >
              0;
          if (_bot(1, k).think(h, reads: reads, seats: const [0, 1]).move.kind == MoveKind.raise) {
            bets++;
            if (won) betsWon++;
          } else {
            checks++;
            if (won) checksWon++;
          }
        }
        return (bets: betsWon / max(1, bets), checks: checksWon / max(1, checks));
      }

      final quiet = wins(quiet: true), loud = wins(quiet: false);
      expect(quiet.bets, lessThan(quiet.checks - 0.3), reason: 'she only bets there with nothing');
      expect(loud.bets, greaterThan(loud.checks), reason: 'anywhere else a bet means a hand');
    });

    test('Captain Chaos waits for hands, but not when somebody only called', () {
      int raises({required bool limped}) {
        var n = 0;
        for (var k = 0; k < hands; k++) {
          final h = PokerHand(
            players: [for (var s = 0; s < 6; s++) HandPlayer(seat: s, stack: 2000)],
            button: 0,
            smallBlind: 10,
            bigBlind: 20,
            rng: Random(k),
          );
          final reads = TableReads(6)..startHand(h, const [0, 1, 2, 3, 4, 5]);
          final m = limped ? const Move.call() : const Move.fold();
          reads.observe(h, const [0, 1, 2, 3, 4, 5], m);
          h.apply(m);
          final chaos = _bot(2, k).think(h, reads: reads, seats: const [0, 1, 2, 3, 4, 5]);
          if (chaos.move.kind == MoveKind.raise) n++;
        }
        return n;
      }

      expect(raises(limped: false), lessThan(hands * 0.35));
      expect(raises(limped: true), greaterThan(hands * 0.7));
    });

    test('The Mime thinks long over a very good hand, and over nothing else', () {
      final tempos = <double>{};
      for (var k = 0; k < 300; k++) {
        final (h, reads) = _river(k, bet: 0.5);
        final d = _bot(3, k).think(h, reads: reads, seats: const [0, 1]);
        tempos.add(d.tempo);
        if (d.tempo > 0.9) expect(d.move.kind, isNot(MoveKind.fold));
      }
      expect(tempos, {0.4, 0.95});
    });

    test('Madame Nine plays your last three hands: folded them, she believes a bet; bet them, she calls', () {
      int folds(ActionLabel yours) {
        var n = 0;
        for (var k = 0; k < hands; k++) {
          final (h, reads) = _river(k, bet: 0.7);
          for (var i = 0; i < 3; i++) {
            reads.history.add(
              HandRecord(
                number: i,
                actions: [ActionRecord(0, Street.preflop, yours, 0, 30)],
                board: const [],
                holes: {0: h.players[0].hole, 1: h.players[1].hole},
                shown: const {},
                won: const {1: 30},
                pot: 30,
              ),
            );
          }
          if (_bot(4, k).think(h, reads: reads, seats: const [0, 1]).move.kind == MoveKind.fold) n++;
        }
        return n;
      }

      final usual = folds(ActionLabel.call);
      expect(folds(ActionLabel.fold), greaterThan(usual + hands * 0.15));
      expect(folds(ActionLabel.bet), lessThan(usual));
    });
  });

  test('the second ladder: five rungs up from the first, dearer, no achievement twice', () {
    expect(Boss.lateLadder.length, Boss.ladder.length);
    for (final (r, b) in Boss.lateLadder.indexed) {
      final was = Boss.ladder[r];
      expect([b.name, b.rung, b.late], [was.name, r, true]);
      expect(b.quirk, isNot(was.quirk));
      expect(b.difficulty.index, greaterThanOrEqualTo(was.difficulty.index));
      expect(b.difficulty.sharp, isTrue);
      expect(b.stake, greaterThan(was.stake));
      expect(b.achievement, isNull);
      expect(b.record, isNot(was.record));
    }
    expect(Boss.lateLadder.last.difficulty, Difficulty.extraHard);
  });

  test('its progress is its own: saved, kept apart from the first ladder\'s, gone on a reset', () {
    final store = MemoryStore();
    final a = Account(store: store)..lateBossBeaten(0);
    expect([a.lateBossesBeaten, a.bossesBeaten], [1, 0]);
    // Beating the same one again doesn't move it.
    a.lateBossBeaten(0);
    expect(a.lateBossesBeaten, 1);
    a.bossBeaten(0);
    expect([a.lateBossesBeaten, a.bossesBeaten], [1, 1]);
    a.wipe();
    expect(a.lateBossesBeaten, 0);
  });

  for (final phone in ['pixel9pro', 'small_land']) {
    testWidgets('$phone: the switch is there once After Hours is yours, and opens the other ladder', (
      tester,
    ) async {
      usePhone(tester, phones[phone]!);
      await tester.pumpWidget(_app(Account()..setBalance(100000), const BossTablesScreen(pace: 0.05)));
      await tester.pump();
      expect(find.byKey(const Key('ladder switch')), findsNothing);
      expect(find.textContaining('After Hours'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      final account = _late()..lateBossBeaten(0);
      await tester.pumpWidget(_app(account, const BossTablesScreen(pace: 0.05, seed: 3)));
      await tester.pump();
      expect(find.byKey(const Key('ladder switch')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ladder late')));
      await tester.pumpAndSettle();
      await shot(tester, 'late_ladder_$phone');
      expect(tester.takeException(), isNull);
      final was = account.balance;
      await reveal(tester, find.byKey(const Key('play late 1')));
      await tester.tap(find.byKey(const Key('play late 1')));
      for (var k = 0; k < 10; k++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(PokerScreen), findsOneWidget);
      expect(account.balance, was - Boss.lateLadder[1].stake);
      // Closed and picked up again: still after hours.
      final saved = account.loungeGame()!;
      final again = LoungeGame.fromSave(saved)!;
      expect(again.boss, same(Boss.lateLadder[1]));
      await shot(tester, 'late_table_$phone');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  }
}
