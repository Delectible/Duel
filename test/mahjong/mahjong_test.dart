import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:duel_engine/mahjong/mahjong_bot.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> t(String s) => parseTiles(s);
int one(String s) => parseTiles(s).single;

Set<String> names(List<Fan> fans) => {for (final f in fans) f.name};

/// A game with the hands set by hand: seat 0's turn, about to discard.
Mahjong rigged(List<String> hands, {int dealer = 0}) {
  final g = Mahjong(seed: 1, firstDealer: dealer);
  for (var p = 0; p < 4; p++) {
    g.concealed[p]
      ..clear()
      ..addAll(t(hands[p]));
    g.melds[p].clear();
    g.flowers[p].clear();
    g.rivers[p].clear();
  }
  g.turn = 0;
  g.phase = MjPhase.turn;
  g.drawn = g.concealed[0].last;
  return g;
}

/// Plays a whole game with bots in every seat.
Mahjong botGame(int seed, {int hands = 1, Difficulty level = Difficulty.normal}) {
  final rng = Random(seed);
  final bots = [for (var i = 0; i < 4; i++) MahjongBot(difficulty: level, rng: rng)];
  final g = Mahjong(
    seed: seed,
    rules: MahjongRules(hands: hands),
  );
  while (!g.isOver) {
    switch (g.phase) {
      case MjPhase.turn:
        g.apply(bots[g.turn].turn(g, g.turn));
      case MjPhase.claims:
        g.resolve({
          for (var p = 0; p < 4; p++)
            if (p != g.discarder) p: ?bots[p].claim(g, p),
        });
      case MjPhase.handOver:
        g.nextHand();
      case MjPhase.over:
        break;
    }
  }
  return g;
}

void main() {
  group('tiles', () {
    test('a full set is 144 tiles, 4 of each kind and the 8 bonus tiles once', () {
      final set = fullSet();
      expect(set.length, 144);
      expect(fullSet(bonus: false).length, 136);
      expect(countsOf(set).every((n) => n == 4), isTrue);
    });

    test('codes read and write', () {
      expect(t('123d'), [0, 1, 2]);
      expect(t('9b'), [17]);
      expect(t('1z5z7z'), [mjEast, mjRed, mjWhite]);
      expect(t('1f8f'), [34, 41]);
      expect(tilesCode(t('312d 55z 9c')), '123d9c55z');
      expect(tileName(one('5d')), '5 Dots');
      expect(tileName(one('6z')), 'Green Dragon');
      expect(rankOf(one('7c')), 7);
      expect(isOrphan(one('9b')) && isOrphan(one('4z')) && !isOrphan(one('2c')), isTrue);
    });
  });

  group('winning hands', () {
    test('four sets and a pair', () {
      expect(isComplete(t('123d 456d 789b 111c 55z'), 0), isTrue);
      expect(isComplete(t('123d 456d 789b 111c 56z'), 0), isFalse);
      // With melds down: fewer tiles in hand.
      expect(isComplete(t('789b 111c 55z'), 2), isTrue);
      expect(isComplete(t('123d 456d 789b 111c 55z'), 1), isFalse, reason: 'wrong count');
    });

    test('seven pairs (all different) and thirteen orphans', () {
      expect(isComplete(t('11d 22d 33b 44b 55c 66c 77z'), 0), isTrue);
      expect(
        isComplete(t('11d 11d 33b 44b 55c 66c 77z'), 0),
        isFalse,
        reason: 'four of a kind is not two pairs',
      );
      expect(isComplete(t('19d 19b 19c 1234567z 1z'), 0), isTrue);
      expect(isComplete(t('19d 19b 19c 1234567z 2d'), 0), isFalse);
      expect(isComplete(t('11d 22d 33b 44b 55c 66c 77z'), 1), isFalse, reason: 'only with nothing claimed');
    });

    test('tricky waits', () {
      // Nine gates: any dot.
      expect(waitsFor(t('1112345678999d'), 0), t('123456789d'));
      // 2223: the 3 alone, or 22 + 23 waiting on 1 or 4.
      expect(waitsFor(t('123b 456b 789c 2223d'), 0), t('134d'));
      // Thirteen orphans, thirteen ways.
      expect(waitsFor(t('19d 19b 19c 1234567z'), 0).length, 13);
      // Seven pairs: the single.
      expect(waitsFor(t('11d 22d 33b 44b 55c 66c 7z'), 0), [mjWhite]);
      // Four 1 Dots: one in a pung, one in a chow; only the 9 Crak pairs.
      expect(waitsFor(t('1111d 23d 456b 789b 9c'), 0), t('9c'));
      // Two pairs: either makes the pung.
      expect(waitsFor(t('123d 456d 789b 11c 55z'), 0), [one('1c'), mjRed]);
    });

    test('shanten', () {
      expect(shanten(t('123d 456d 789b 111c 55z'), 0), -1);
      expect(shanten(t('123d 456d 789b 111c 5z'), 0), 0);
      expect(shanten(t('123d 456d 789b 11c 5z 7z'), 0), 1);
      expect(shanten(t('11d 22d 33b 44b 55c 66c 7z'), 0), 0);
      expect(shanten(t('19d 19b 19c 1234567z'), 0), 0);
      // With two melds down, 7 tiles in hand.
      expect(shanten(t('12d 45d 789b'), 2), 1);
      // Nothing fits together, but ten orphans: three from thirteen orphans.
      expect(shanten(t('159d 159b 159c 1357z'), 0), 3);
    });
  });

  group('scoring', () {
    const east = WinSituation(seatWind: 0);
    const south = WinSituation(seatWind: 1);

    test('a plain hand is a Chicken Hand worth 1 point', () {
      final f = scoreHand(t('123d 456b 789c 111c 99d'), const [], south);
      // Concealed (nothing claimed) is worth 1.
      expect(names(f), {'Concealed Hand'});
      final open = scoreHand(t('456b 789c 111c 99d'), [
        const Meld(MeldKind.chow, 0, from: 3, claimed: 0),
      ], south);
      expect(open.single.name, 'Chicken Hand');
      expect(totalFan(open), 0);
      expect(pointsFor(0), 1);
    });

    test('flushes, all pungs, all chows', () {
      final full = scoreHand(t('123d 456d 789d 111d 99d'), const [], south);
      expect(names(full), containsAll(['Full Flush', 'Concealed Hand']));
      final half = scoreHand(t('123b 456b 789b 99b 555z'), const [], south);
      expect(names(half), containsAll(['Half Flush', 'Red Dragon']));
      final pungs = scoreHand(t('111d 999b 222c 99d'), [
        const Meld(MeldKind.pung, 30, from: 1, claimed: 30),
      ], south);
      expect(names(pungs), contains('All Pungs'));
      final chows = scoreHand(t('123d 456d 789b 234c 99c'), const [], south);
      expect(names(chows), containsAll(['All Chows', 'Concealed Hand']));
    });

    test('dragons and winds', () {
      final little = scoreHand(t('555z 666z 77z 123d 456d'), const [], south);
      expect(names(little), containsAll(['Little Three Dragons', 'Red Dragon', 'Green Dragon']));
      final big = scoreHand(t('555z 666z 777z 123d 99d'), const [], south);
      expect(names(big), contains('Big Three Dragons'));
      expect(names(big), isNot(contains('Red Dragon')));
      // East's own wind in the East round counts twice.
      final eastWind = scoreHand(t('111z 123d 456d 789b 99c'), const [], east);
      expect(names(eastWind), containsAll(['Seat Wind', 'Round Wind']));
      expect(names(scoreHand(t('111z 123d 456d 789b 99c'), const [], south)), {
        'Round Wind',
        'Concealed Hand',
      });
      final allHonours = scoreHand(t('111z 222z 333z 555z 66z'), const [], south);
      expect(names(allHonours), contains('All Honours'));
      expect(totalFan(allHonours), limitFan);
    });

    test('seven pairs, thirteen orphans and the situation', () {
      expect(names(scoreHand(t('11d 22d 33b 44b 55c 66c 77z'), const [], south)), contains('Seven Pairs'));
      final orphans = scoreHand(t('19d 19b 19c 1234567z 1z'), const [], south);
      expect(totalFan(orphans), limitFan);
      expect(pointsFor(totalFan(orphans)), 128);
      final lucky = scoreHand(
        t('123d 456d 789b 111c 55z'),
        const [],
        WinSituation(seatWind: 2, selfDrawn: true, lastTile: true, afterKong: true, flowers: t('3f 7f 1f')),
      );
      expect(names(lucky), containsAll(['Self-drawn', 'Last Tile', 'Win on a Kong', 'Own Flower']));
      // West's flower and season: two Own Flowers; plum isn't West's.
      expect(lucky.where((f) => f.name == 'Own Flower').length, 2);
    });

    test('the best reading counts', () {
      // 111 222 333 can be three pungs or three chows: pungs score more
      // here (All Pungs with the rest).
      final f = scoreHand(t('111d 222d 333d 555z 99b'), const [], south);
      expect(names(f), contains('All Pungs'));
    });
  });

  group('claims', () {
    test('a win beats a pung, a pung beats a chow', () {
      final g = rigged(['5d 1z', '46d 11b', '55d 9b 9c', '123d 789d 789b 99c 46d']);
      g.discardTile(0, one('5d'));
      expect(g.claimOptions(1), [Claim.chow(one('4d'))]);
      expect(g.claimOptions(2), [const Claim.pung()]);
      expect(g.claimOptions(3), [const Claim.win()]);
      expect(g.winningClaim({1: Claim.chow(one('4d')), 2: const Claim.pung()}), (2, const Claim.pung()));
      expect(g.winningClaim({1: Claim.chow(one('4d'))}), (1, Claim.chow(one('4d'))));
      g.resolve({1: Claim.chow(one('4d')), 2: const Claim.pung(), 3: const Claim.win()});
      expect(g.lastResult!.winner, 3);
      expect(g.lastResult!.from, 0);
      expect(g.rivers[0], isEmpty, reason: 'the winning tile is taken');
    });

    test('two wins on one tile: the next in turn from the thrower', () {
      final g = rigged(['9c 1z', '7z', '123d 456d 789b 111b 9c', '123c 456c 678c 222b 9c']);
      g.discardTile(0, one('9c'));
      expect(g.winningClaim({2: const Claim.win(), 3: const Claim.win()})!.$1, 2);
      g.resolve({2: const Claim.win(), 3: const Claim.win()});
      expect(g.lastResult!.winner, 2);
    });

    test('only the next player may chow; a false claim is ignored', () {
      final g = rigged(['5d 1z', '1z', '46d', '46d']);
      g.discardTile(0, one('5d'));
      expect(g.claimOptions(2), isEmpty);
      expect(g.winningClaim({2: Claim.chow(one('4d'))}), isNull);
    });

    test('a pung: the claimer discards next, without drawing', () {
      final g = rigged(['5d 1z', '1z', '55d 9b 9c', '2z']);
      g.discardTile(0, one('5d'));
      g.resolve({2: const Claim.pung()});
      expect(g.turn, 2);
      expect(g.phase, MjPhase.turn);
      expect(g.drawn, isNull);
      expect(g.melds[2].single, const Meld(MeldKind.pung, 4, from: 0, claimed: 4));
      expect(g.concealed[2], t('9b 9c'));
      expect(g.canSelfDraw(2), isFalse);
    });

    test('passing: the next player draws from the front', () {
      final g = rigged(['5d 1z', '1z', '2z', '3z']);
      final front = g.wall.first;
      g.discardTile(0, one('5d'));
      g.resolve(const {});
      expect(g.turn, 1);
      expect(g.drawn, isBonus(front) ? isNot(front) : front);
    });
  });

  group('the wall', () {
    test('kongs draw from the back; the dead wall ends the hand', () {
      final g = rigged(['1111d 2z', '1z', '2z', '3z']);
      g.wall
        ..clear()
        ..addAll([...List.filled(deadWall + 1, one('9c')), one('8c')]);
      expect(g.kongOptions(0), [0]);
      g.kong(0, 0);
      expect(g.melds[0].single.concealed, isTrue);
      expect(g.drawn, one('8c'), reason: 'the replacement comes off the back');
      expect(g.live, 1);
      g.discardTile(0, one('2z'));
      g.resolve(const {});
      expect(g.turn, 1);
      expect(g.live, 0);
      g.discardTile(1, g.drawn!);
      g.resolve(const {});
      // Nothing left before the dead wall: a draw, nobody pays.
      expect(g.phase, MjPhase.handOver);
      expect(g.lastResult!.drawn, isTrue);
      expect(g.scores, [0, 0, 0, 0]);
      expect(g.events.last, isA<WallEmpty>());
    });

    test('a flower drawn is set aside and replaced from the back', () {
      final g = rigged(['5d', '1z', '2z', '3z']);
      g.wall
        ..clear()
        ..addAll([one('2f'), ...List.filled(deadWall, one('9c')), one('8b')]);
      g.discardTile(0, one('5d'));
      g.resolve(const {});
      expect(g.flowers[1], [one('2f')]);
      expect(g.drawn, one('8b'));
    });

    test('a pung topped up to a kong on your turn', () {
      final g = rigged(['5d 1z 2z', '1z', '2z', '3z']);
      g.melds[0].add(const Meld(MeldKind.pung, 4, from: 2, claimed: 4));
      g.drawn = one('5d');
      expect(g.kongOptions(0), [4]);
      g.kong(0, 4);
      expect(g.melds[0].single, const Meld(MeldKind.kong, 4, from: 2, claimed: 4));
      expect(g.events.whereType<Konged>().single.added, isTrue);
      expect(g.concealed[0].length, 3, reason: 'two left and the replacement');
    });

    test('the deal: 13 each, East 14, flowers replaced; 144 tiles in all', () {
      for (var seed = 0; seed < 20; seed++) {
        final g = Mahjong(seed: seed);
        for (var p = 0; p < 4; p++) {
          expect(g.concealed[p].length, p == g.dealer ? 14 : 13);
          expect(g.concealed[p].any(isBonus), isFalse);
        }
        final all = [
          ...g.wall,
          for (var p = 0; p < 4; p++) ...g.concealed[p],
          for (final f in g.flowers) ...f,
        ];
        expect(all.length, 144);
      }
    });
  });

  group('payments and games', () {
    test('self-drawn: everyone pays; off a discard: the thrower pays three times', () {
      final g = rigged(['123d 456d 789b 111c 5z 5z', '1z', '2z', '3z']);
      g.selfDraw(0);
      final r = g.lastResult!;
      expect(r.selfDrawn, isTrue);
      final pts = r.points;
      expect(r.payments, [3 * pts, -pts, -pts, -pts]);

      final h = rigged(['9c 1z', '7z', '123d 456d 789b 111b 9c', '3z']);
      h.discardTile(0, one('9c'));
      h.resolve({2: const Claim.win()});
      final s = h.lastResult!;
      expect(s.payments, [-3 * s.points, 0, 3 * s.points, 0]);
      expect(h.scores.reduce((a, b) => a + b), 0);
    });

    test('an East round: four hands, the deal goes round', () {
      final g = botGame(3, hands: 4);
      expect(g.results.length, 4);
      expect([for (final r in g.results) r.dealer], [for (var i = 0; i < 4; i++) (g.firstDealer + i) % 4]);
      expect(g.scores.reduce((a, b) => a + b), 0);
      expect(g.isOver, isTrue);
    });

    test('a game replays the same from its seed and moves', () {
      final g = botGame(7, hands: 2);
      final again = Mahjong(seed: 7, rules: const MahjongRules(hands: 2));
      for (final m in g.moves) {
        again.apply(m);
      }
      expect(again.scores, g.scores);
      expect(again.results.map((r) => r.winner), g.results.map((r) => r.winner));
      expect(again.isOver, isTrue);
    });

    test('bots finish hands quickly and win in every seat', () {
      final wins = [0, 0, 0, 0];
      var draws = 0;
      for (var seed = 0; seed < 40; seed++) {
        final r = botGame(seed).lastResult!;
        if (r.drawn) {
          draws++;
        } else {
          wins[r.winner!]++;
        }
      }
      expect(draws, lessThan(10));
      expect(wins.every((w) => w > 0), isTrue);
    });
  });
}
