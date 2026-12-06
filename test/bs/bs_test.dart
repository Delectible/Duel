import 'dart:math';

import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/bs/bs_phone.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

/// BS: claims, calls, who takes the pile, fours to the Ghost, Ghost turns,
/// a phone's view, and bots that finish games (Hard beats Easy).
void main() {
  List<PlayingCard> cards(String s) => PlayingCard.parseAll(s);

  test('deals: hand sizes by table, the rest to the Ghost', () {
    expect(bsHandSize(2), 17);
    expect(bsGhostSize(2), 18);
    expect(bsGhostSize(3), 13);
    expect(bsGhostSize(4), 8);
    final g = BsGame.deal(3, BsGame.shuffled(Random(1)));
    expect(g.hands.fold<int>(0, (n, h) => n + h.length) + g.ghostCount, 52);
    expect(g.rank, 14, reason: 'Aces first');
  });

  test('the ranks go round: Aces, 2s … Kings, Aces', () {
    expect(bsNext(14), 2);
    expect(bsNext(13), 14);
    expect(bsAfter(12, 3), 2);
    expect(bsClaim(2, 7), 'Two 7s');
    expect(bsClaim(1, 14), 'One Ace');
    expect(bsClaim(3, 12), 'Three Queens');
  });

  test('a truth called: the caller takes the pile', () {
    final g = BsGame(hands: [cards('AS AH 2C 3D'), cards('5S 6S 7S 8S'), cards('9S TS JS QS')]);
    g.play(0, cards('AS AH'));
    expect(g.phase, BsPhase.answer);
    expect(g.waitingOn, [1, 2]);
    g.answer(2, call: true);
    g.answer(1, call: false);
    final e = g.events.whereType<BsResolved>().single;
    expect(e.lied, isFalse);
    expect(e.taker, 2);
    expect(g.hands[2].length, 6);
    expect(g.turn, 1);
    expect(g.rank, 2);
    expect(g.badCalls[2], 1);
  });

  test('a lie called: the liar takes it all; first caller round from them', () {
    final g = BsGame(hands: [cards('AS 2C 3D'), cards('2S 6S 7S'), cards('9S TS JS')]);
    g.play(0, cards('AS')); // honest Ace
    g.answer(1, call: false);
    g.answer(2, call: false);
    g.play(1, cards('6S 7S')); // two "2s": a lie
    g.answer(0, call: true);
    g.answer(2, call: true);
    final e = g.events.whereType<BsResolved>().last;
    expect(e.lied, isTrue);
    expect(e.caller, 2, reason: '2 sits right after 1');
    expect(e.taker, 1);
    expect(g.hands[1].length, 1 + 3);
    expect(g.liesCaught[1], 1);
    expect(g.goodCalls[2], 1);
    expect(g.pile, isEmpty);
  });

  test('going out: only if the last play survives', () {
    final g = BsGame(hands: [cards('AS'), cards('5S 6S'), cards('9S TS')]);
    g.play(0, cards('AS'));
    g.answer(1, call: true);
    g.answer(2, call: false);
    expect(g.winner, 0, reason: 'the call was wrong');

    final h = BsGame(hands: [cards('KS'), cards('5S 6S'), cards('9S TS')]);
    h.play(0, cards('KS'));
    h.answer(1, call: true);
    h.answer(2, call: false);
    expect(h.winner, isNull);
    expect(h.hands[0], cards('KS'));
  });

  test('four of a kind goes to the Ghost; then that rank is a Ghost turn', () {
    final g = BsGame(hands: [cards('AS 7C'), cards('2S 2H 2D 9C 9D'), cards('2C 3S')]);
    g.play(0, cards('AS'));
    g.answer(1, call: true);
    g.answer(2, call: false);
    // 1 called a true Ace and picked up the pile: no four there.
    expect(g.booked, isEmpty);
    expect(g.turn, 1);
    expect(g.rank, 2);
    g.play(1, cards('2S 2H 2D')); // three 2s, true
    g.answer(2, call: false);
    g.answer(0, call: false);
    expect(g.turn, 2);
    g.play(2, cards('2C')); // claims a 3: a lie
    g.answer(0, call: true);
    g.answer(1, call: false);
    // 2 takes the pile: AS, 2S 2H 2D, 2C → four 2s go to the Ghost.
    expect(g.booked, [2]);
    expect(g.hands[2].where((c) => c?.rank == 2), isEmpty);
    expect(g.events.whereType<BsBooked>().single.player, 2);

    // Round to 2s again: a Ghost turn, one card, nobody answers.
    final k = BsGame(hands: [cards('5S 6S'), cards('7S 8S')])..booked.add(2);
    k.rank = 2;
    expect(k.ghostTurn, isTrue);
    k.play(0, cards('6S'));
    expect(k.phase, BsPhase.play);
    expect(k.turn, 1);
    expect(k.fed, 1);
    expect(k.ghostCount, 4 + 1);
  });

  test('a phone sees counts, then the cards that turn up', () {
    final ref = BsGame.deal(2, BsGame.shuffled(Random(5)));
    final opening = [for (final e in ref.events.whereType<BsBooked>()) (e.player, e.rank)];
    final dealt = BsGame.deal(2, BsGame.shuffled(Random(5))).hands[1].cast<PlayingCard>();
    final phone = BsPhone.start(
      players: 2,
      first: 0,
      me: 1,
      dealt: [...dealt],
      ghost: bsGhostSize(2),
      opening: opening,
    );
    expect(phone.game.hands[0].length, ref.hands[0].length);
    final card = ref.hands[0].first!;
    ref.play(0, [card]);
    phone.apply({'p': 0, 'kind': 'play', 'n': 1}, played: const [], got: const []);
    expect(phone.game.hands[0].length, ref.hands[0].length);
    ref.answer(1, call: true);
    final entry = {
      'p': 0,
      'kind': 'resolve',
      'callers': [1],
      'shown': ['$card'],
      'books': [for (final e in ref.events.skip(opening.length).whereType<BsBooked>()) e.rank],
    };
    final taker = ref.events.whereType<BsResolved>().last.taker;
    expect(phone.takerOf(entry), taker);
    final got = taker == 1
        ? [
            <PlayingCard>[card],
          ]
        : <List<PlayingCard>>[];
    expect(phone.ready(entry, played: const [], got: got), isTrue);
    phone.apply(entry, played: const [], got: got);
    expect(phone.game.hands[0].length, ref.hands[0].length);
    expect(phone.game.hands[1].length, ref.hands[1].length);
    if (taker == 0) {
      expect(phone.game.hands[0].whereType<PlayingCard>(), [card], reason: 'the shown card is known');
    }
    expect(phone.game.turn, ref.turn);
  });

  test('bots: lie odds rise with the claim; they call sometimes, not always', () {
    final rng = Random(3);
    var calls = 0, answers = 0;
    for (var i = 0; i < 30; i++) {
      final g = BsGame.deal(3, BsGame.shuffled(rng), first: i % 3);
      final bots = [for (var p = 0; p < 3; p++) BsBot(me: p, difficulty: Difficulty.normal, rng: rng)];
      var guard = 0;
      while (!g.isOver && guard++ < 3000) {
        if (g.phase == BsPhase.play) {
          g.play(g.turn, bots[g.turn].play(g));
        } else {
          final p = g.waitingOn.first;
          final yes = bots[p].call(g);
          answers++;
          if (yes) calls++;
          g.answer(p, call: yes);
        }
      }
    }
    expect(calls, greaterThan(answers * 0.1), reason: 'not a pushover');
    expect(calls, lessThan(answers * 0.5), reason: 'not calling everything');

    // Holding all four Aces, any Ace claim is a lie.
    final g = BsGame(hands: [cards('AS AH AD AC 5S'), cards('2S 3S')], first: 1);
    g.play(1, cards('2S'));
    expect(BsBot(me: 0, difficulty: Difficulty.hard).lieOdds(g), 1.0);
  });

  test('bot games end, and Hard beats Easy', () {
    final rng = Random(11);
    var hardWins = 0, games = 0;
    for (var i = 0; i < 60; i++) {
      final g = BsGame.deal(2, BsGame.shuffled(rng), first: i % 2);
      final bots = [
        BsBot(me: 0, difficulty: Difficulty.hard, style: BsStyle.values[i % 3], rng: rng),
        BsBot(me: 1, difficulty: Difficulty.easy, style: BsStyle.values[(i + 1) % 3], rng: rng),
      ];
      var guard = 0;
      while (!g.isOver && guard++ < 3000) {
        if (g.phase == BsPhase.play) {
          g.play(g.turn, bots[g.turn].play(g));
        } else {
          final p = g.waitingOn.first;
          g.answer(p, call: bots[p].call(g));
        }
      }
      expect(g.isOver, isTrue);
      games++;
      if (g.winner == 0) hardWins++;
    }
    expect(hardWins / games, greaterThan(0.6));
  });
}
