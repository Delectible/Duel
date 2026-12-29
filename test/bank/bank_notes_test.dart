import 'dart:math';

import 'package:duel/games/bank/bank_notes.dart';
import 'package:duel_engine/bank/bank.dart';
import 'package:duel_engine/bank/bank_bot.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

/// A game played through the tally, as the controller does.
class _Play {
  _Play(int players, int rounds) : g = BankGame(players: players, rounds: rounds), tally = BankTally(players);

  final BankGame g;
  final BankTally tally;

  void roll(int a, int b) {
    final roller = g.roller;
    tally.rolled(g, roller, g.roll(a, b));
  }

  void bank(int p) {
    g.bankFor(p);
    tally.banked(g, p);
  }
}

void main() {
  test('traits: banks, safe-roll banks, the last one in, a 7 that threw the game away', () {
    final x = _Play(2, 2);
    x.roll(3, 4); // a safe 7: 70
    x.bank(1); // in the safe rolls
    x.roll(2, 3);
    x.roll(1, 2);
    x.roll(2, 2); // doubled: 156
    x.bank(0); // the last one in
    x.g.nextRound();
    x.roll(1, 1);
    x.roll(2, 1);
    x.roll(3, 3);
    x.roll(1, 6); // the 7: both still in
    expect(x.g.isOver, isTrue);
    final t = x.tally.finish(x.g);
    expect(
      [t[0]['banks'], t[0]['banked'], t[0]['bestBank'], t[0]['latest'], t[0]['lastIn']],
      [1, 156, 156, 4, 1],
    );
    expect([t[1]['banks'], t[1]['freeBanks'], t[1]['banked']], [1, 1, 70]);
    expect([t[0]['busts'], t[0]['lost'], t[1]['busts'], t[1]['lost']], [1, 11, 1, 11]);
    expect(t[0]['threwWin'], 1, reason: 'banking before the 7 would have won');
    expect(t[1]['threwWin'], isNull);
    expect(t[0]['wins'], 1);
    expect(t[0]['rounds'], 2);
    expect([t[0]['topBanks'], t[1]['topBanks']], [1, null], reason: 'round 2: nobody banked');
    expect([t[0]['score'], t[0]['ahead'], t[1]['score'], t[1]['ahead']], [156, 86, 70, null]);
    expect(t[0]['justInTime'], isNull);
    expect(t[0]['rolls']! + t[1]['rolls']!, 8);
    final tips = const BankNotes().tips(t[1], players: 2, won: false).map((c) => c.title);
    expect(tips, containsAll(['Ride the safe rolls']));
    expect(
      const BankNotes().tips(t[0], players: 2, won: true).map((c) => c.title),
      contains('Play to the scores'),
    );
  });

  test('a bank on the last roll before the 7', () {
    final x = _Play(2, 2);
    x.roll(1, 1);
    x.roll(2, 1);
    x.bank(1);
    x.roll(3, 3);
    x.bank(0);
    final t = x.tally.finish(x.g);
    expect([t[0]['justInTime'], t[1]['justInTime']], [null, null], reason: 'no 7 came');
    x.g.nextRound();
    x.roll(1, 1);
    x.roll(2, 1);
    x.roll(3, 3);
    x.bank(0);
    x.roll(1, 6);
    final u = x.tally.finish(x.g);
    expect([u[0]['justInTime'], u[1]['justInTime'], u[0]['topBanks']], [1, null, 2]);
  });

  test('banking short of someone who has banked more in the last round locks in the loss', () {
    final x = _Play(2, 1);
    for (var i = 0; i < 4; i++) {
      x.roll(2, 3);
    }
    x.bank(0);
    expect(x.tally.traits[0]['lockedLoss'], isNull);
    x.roll(2, 3);
    x.bank(1);
    expect(x.tally.traits[1]['lockedLoss'], isNull, reason: 'ahead after banking');
    final y = _Play(2, 1);
    y.g.scores[0] = 500;
    for (var i = 0; i < 4; i++) {
      y.roll(2, 3);
    }
    y.bank(0);
    y.bank(1);
    expect(y.tally.traits[1]['lockedLoss'], 1);
  });

  test('a whole game with bots: every player has traits; notes and tips read them', () {
    final rng = Random(3);
    final x = _Play(4, 10);
    final bots = [
      for (var p = 0; p < 4; p++)
        BankBot(me: p, style: BankStyle.values[p % 3], difficulty: Difficulty.normal, rng: rng),
    ];
    while (!x.g.isOver) {
      if (x.g.roundOver) x.g.nextRound();
      x.roll(1 + rng.nextInt(6), 1 + rng.nextInt(6));
      if (x.g.roundOver) continue;
      for (var p = 0; p < 4; p++) {
        if (x.g.canBank(p) && bots[p].wantsToBank(x.g)) x.bank(p);
      }
    }
    final t = x.tally.finish(x.g);
    for (var p = 0; p < 4; p++) {
      expect(t[p]['rounds'], 10);
      expect((t[p]['banks'] ?? 0) + (t[p]['busts'] ?? 0), 10, reason: 'each round: banked or caught');
      expect(t[p]['banked'] ?? 0, x.g.scores[p]);
      const BankNotes().notes(t[p], players: 4);
      const BankNotes().tips(t[p], players: 4, won: false);
    }
  });
}
