import 'dart:math';

import 'package:duel/games/catalog.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/hearts/hearts.dart';
import 'package:duel_engine/hearts/hearts_bot.dart';
import 'package:flutter_test/flutter_test.dart';

List<PlayingCard> cards(String s) => PlayingCard.parseAll(s);
PlayingCard c(String s) => PlayingCard.parse(s);

/// Deals [hands] in place of the shuffled ones and starts play with nobody
/// having passed.
Hearts dealt(List<String> hands, {int turn = 0, bool broken = false, int tricksPlayed = 1, int target = 50}) {
  final g = Hearts(players: hands.length, rng: Random(1), target: target);
  g.hands = [for (final h in hands) cards(h)];
  g
    ..phase = HeartsPhase.play
    ..turn = turn
    ..heartsBroken = broken
    ..tricksPlayed = tricksPlayed;
  return g;
}

/// Plays a whole game with bots in every seat, checking every move.
Hearts botGame(List<Difficulty> levels, {required int seed, int target = 50}) {
  final rng = Random(seed);
  final n = levels.length;
  final g = Hearts(players: n, target: target, rng: rng, dealer: seed % n);
  final bots = [for (final d in levels) HeartsBot(difficulty: d, rng: rng)];
  for (var guard = 0; guard < 100000 && !g.isOver; guard++) {
    switch (g.phase) {
      case HeartsPhase.pass:
        final picks = [
          if (g.passBy != 0)
            for (final (p, b) in bots.indexed) b.pass(g, p),
        ];
        for (final (p, three) in picks.indexed) {
          expect(g.canPass(p, three), isTrue);
        }
        g.swap(picks);
        expect(g.hands[g.turn], contains(Hearts.two));
        expect(g.hands.expand((h) => h).toSet(), hasLength(n == 4 ? 52 : 51));
      case HeartsPhase.play:
        final card = bots[g.turn].play(g, g.turn);
        expect(g.legal(g.turn), contains(card));
        g.play(g.turn, card);
      case HeartsPhase.handOver:
        g.nextHand();
      case HeartsPhase.gameOver:
        break;
    }
  }
  expect(g.isOver, isTrue);
  return g;
}

void main() {
  test('the deal: 13 each, or 17 each without the 2 of diamonds', () {
    final four = Hearts(players: 4, rng: Random(1));
    expect(four.hands.map((h) => h.length), everyElement(13));
    final three = Hearts(players: 3, rng: Random(1));
    expect(three.hands.map((h) => h.length), everyElement(17));
    expect(three.hands.expand((h) => h), isNot(contains(c('2d'))));
  });

  test('passing: left, right, across, none; three players left, right, none', () {
    expect([for (var h = 1; h <= 5; h++) Hearts.passes(4, h)], [1, 3, 2, 0, 1]);
    expect([for (var h = 1; h <= 4; h++) Hearts.passes(3, h)], [1, 2, 0, 1]);
    final g = Hearts(players: 4, rng: Random(3));
    final picks = [for (final h in g.hands) h.take(3).toList()];
    expect(() => g.swap([picks[0], picks[1], picks[2], picks[2]]), throwsArgumentError, reason: 'not theirs');
    expect(() => g.swap([picks[0].take(2).toList(), ...picks.skip(1)]), throwsArgumentError);
    expect(g.canPass(0, [picks[0][0], picks[0][0], picks[0][1]]), isFalse, reason: 'one card twice');
    g.swap(picks);
    for (var p = 0; p < 4; p++) {
      expect(g.hands[(p + 1) % 4], containsAll(picks[p]));
      expect(g.received[(p + 1) % 4], picks[p]);
      expect(g.hands[p], hasLength(13));
    }
    expect(g.hands[g.turn], contains(c('2c')));
    expect(g.legal(g.turn), [c('2c')], reason: 'the 2 of clubs leads');
  });

  test('the first trick: no hearts and no Queen, unless there is nothing else', () {
    final g = dealt(['2c 5c', 'Qs 3h 4d', 'Qs 3h', '9c 2h'], tricksPlayed: 0);
    g.play(0, c('2c'));
    expect(g.legal(1), [c('4d')]);
    g.play(1, c('4d'));
    expect(g.legal(2), cards('Qs 3h'), reason: 'nothing else to play');
  });

  test('hearts can not be led until broken, unless they are all you have', () {
    final g = dealt(['2h 5c Qs', '3h 4c 5d', '4h 6c 6d', '5h 7c 7d']);
    expect(g.legal(0), cards('5c Qs'));
    g.heartsBroken = true;
    expect(g.legal(0), cards('2h 5c Qs'));
    expect(dealt(['2h 5h', '3h 4c', '4h 6c', '5h 7c']).legal(0), cards('2h 5h'));
  });

  test('a trick: follow suit, the highest of it takes it, points and all', () {
    final g = dealt(['5d 2s', 'Kd 3s', 'Ah 3c', '9d 4s']);
    g.play(0, c('5d'));
    expect(g.legal(1), [c('Kd')]);
    expect(() => g.play(1, c('3s')), throwsStateError);
    g
      ..play(1, c('Kd'))
      ..play(2, c('Ah'))
      ..play(3, c('9d'));
    expect(g.heartsBroken, isTrue);
    expect(g.events.whereType<HeartsBroken>().single.player, 2);
    expect(g.taken, [0, 1, 0, 0]);
    expect(g.turn, 1);
    expect(g.events.whereType<TrickTaken>().single.points, 1);
  });

  test('scoring: a heart is 1, the Queen 13; all 26 shoots the moon', () {
    final g = Hearts(players: 4, rng: Random(1))..taken = [3, 13, 10, 0];
    g.scoreHand();
    expect(g.scores, [3, 13, 10, 0]);
    expect(g.phase, HeartsPhase.handOver);
    g
      ..nextHand()
      ..taken = [0, 0, 26, 0]
      ..scoreHand();
    expect(g.scores, [29, 39, 10, 26]);
    expect(g.events.whereType<HandScored>().last.moon, 2);
  });

  test('the end: someone at the target, the lowest wins, a tie shares it', () {
    final g = Hearts(players: 4, rng: Random(1))
      ..scores = [45, 20, 20, 30]
      ..taken = [6, 5, 5, 10];
    g.scoreHand();
    expect(g.isOver, isTrue);
    expect(g.scores, [51, 25, 25, 40]);
    expect(g.winners, [1, 2]);
    // A moon can end it for the others.
    final m = Hearts(players: 3, rng: Random(1))
      ..scores = [40, 30, 10]
      ..taken = [26, 0, 0]
      ..scoreHand();
    expect(m.scores, [40, 56, 36]);
    expect(m.winners, [2]);
  });

  for (final players in [3, 4]) {
    test('$players bots of every level play whole games by the rules', () {
      for (final d in Difficulty.values) {
        for (var seed = 0; seed < 25; seed++) {
          final g = botGame(List.filled(players, d), seed: seed, target: seed.isEven ? 50 : 100);
          final low = g.scores.reduce(min);
          expect([for (final w in g.winners!) g.scores[w]], everyElement(low));
          for (final h in g.events.whereType<HandScored>()) {
            expect(h.taken.fold(0, (a, b) => a + b), 26);
          }
        }
      }
    });

    test('Hard beats Easy, Normal in between ($players players)', () {
      double share(Difficulty me, Difficulty them, {int games = 600}) {
        var won = 0.0;
        for (var i = 0; i < games; i++) {
          final seat = i % players;
          final g = botGame([for (var p = 0; p < players; p++) p == seat ? me : them], seed: 1000 + i);
          if (g.winners!.contains(seat)) won += 1 / g.winners!.length;
        }
        return won / games;
      }

      final fair = 1 / players;
      expect(share(Difficulty.hard, Difficulty.easy), greaterThan(fair * 1.55));
      expect(share(Difficulty.normal, Difficulty.easy), greaterThan(fair * 1.15));
      expect(share(Difficulty.hard, Difficulty.normal), greaterThan(fair * 1.15));
      expect(share(Difficulty.easy, Difficulty.hard), lessThan(fair * 0.7));
    });
  }

  group('the bot', () {
    HeartsBot bot(Difficulty d) => HeartsBot(difficulty: d, rng: Random(1));

    test('passes the Queen when it has few low spades, keeps her when it has plenty', () {
      final g = Hearts(players: 4, rng: Random(1));
      g.hands[0] = cards('Qs 3s 4c 5c 6c 7c 2d 3d 4d 5d 2h 3h 4h');
      expect(bot(Difficulty.normal).pass(g, 0), contains(c('Qs')));
      expect(bot(Difficulty.hard).pass(g, 0), contains(c('Qs')));
      g.hands[0] = cards('Qs 2s 3s 4s 5s 7s Kc Ac Kd Ad 2h 3h 4h');
      expect(bot(Difficulty.hard).pass(g, 0), isNot(contains(c('Qs'))));
    });

    test('gives the Queen away when it can, and ducks', () {
      for (final d in [Difficulty.normal, Difficulty.hard]) {
        final g = dealt(['Kd 2c', 'Qs Ah 5c', '9d 3c', '4d 4c'])..play(0, c('Kd'));
        expect(bot(d).play(g, 1), c('Qs'));
        final duck = dealt(['Kd 2c', 'Ad 9d 3d 5c', '9h 3c', '4d 4c'])..play(0, c('Kd'));
        duck.trick.add((3, c('Ah')));
        expect(bot(d).play(duck, 1), c('9d'), reason: 'the highest that still loses');
        final under = dealt(['Ks 2c', 'Qs 2s 5c', '9h 3c', '4d 4c'])..play(0, c('Ks'));
        expect(bot(d).play(under, 1), c('Qs'), reason: 'onto their King');
      }
    });

    test('Hard takes a point off someone shooting the moon', () {
      final g = dealt(['Kh 2c', '5c Ah 3h', '9h 3c', '4d 4c'], broken: true)..taken = [20, 0, 0, 0];
      g.play(0, c('Kh'));
      expect(bot(Difficulty.hard).play(g, 1), c('Ah'));
      expect(bot(Difficulty.normal).play(g, 1), c('3h'));
    });
  });

  test('in the catalogue: 3 or 4, to 50 or 100', () {
    final game = gameById('hearts')!;
    expect([for (var n = 2; n <= 5; n++) game.fits(n)], [false, true, true, false]);
    expect(game.choice!.values, [50, 100]);
    expect(game.minutesFor(4, 100), game.minutesFor(4, 50) * 2);
  });
}
