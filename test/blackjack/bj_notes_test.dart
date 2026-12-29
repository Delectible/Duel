import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/blackjack/bj_notes.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter_test/flutter_test.dart';

List<PlayingCard> c(String s) => PlayingCard.parseAll(s);
BjHand hand(String s) => BjHand(10)..cards.addAll(c(s));
PlayingCard up(String s) => PlayingCard.parse(s);

const hs = [BjMove.hit, BjMove.stand];
const hsd = [BjMove.hit, BjMove.stand, BjMove.double];
const all = [BjMove.hit, BjMove.stand, BjMove.double, BjMove.split];

void main() {
  test('slips: each move compared with the book', () {
    expect(bjSlip(hand('Ts 6h'), up('Kd'), hsd, BjMove.hit), isNull);
    expect(bjSlip(hand('Ts 6h'), up('Kd'), hsd, BjMove.stand), BjSlip.standShouldHit);
    expect(bjSlip(hand('Ts 3h'), up('5c'), hsd, BjMove.hit), BjSlip.hitShouldStand);
    expect(bjSlip(hand('6s 5h'), up('6c'), hsd, BjMove.hit), BjSlip.noDouble);
    expect(bjSlip(hand('6s 5h'), up('6c'), hs, BjMove.hit), isNull, reason: "couldn't double");
    expect(bjSlip(hand('9s 3h'), up('4c'), hsd, BjMove.double), BjSlip.badDouble);
    expect(bjSlip(hand('Ts Th'), up('6c'), all, BjMove.split), BjSlip.badSplit);
    expect(bjSlip(hand('8s 8h'), up('Tc'), all, BjMove.hit), BjSlip.noSplit);
    expect(
      bjSlip(hand('As 7h'), up('4c'), hsd, BjMove.stand),
      BjSlip.noDouble,
      reason: 'soft 18 against a 4',
    );
    const sur = [...hsd, BjMove.surrender];
    expect(bjSlip(hand('Ts 6h'), up('Ac'), sur, BjMove.hit), BjSlip.noSurrender);
    expect(bjSlip(hand('Ts 6h'), up('Ac'), sur, BjMove.surrender), isNull);
    expect(bjSlip(hand('Ts 2h'), up('Ac'), sur, BjMove.surrender), BjSlip.badSurrender);
  });

  test('a round: moves replayed through a split, your play against the book, everyone\'s traits', () {
    // Deal order: seat 0, seat 1 (you), dealer; again (the hole card).
    final r = BjRound(
      shoe: Shoe(Random(1), stacked: c('Ts 8s 9c 6h 8h Td 3d Kh Tc')),
      bets: [10, 20],
    );
    final s = BjSession();
    r.act(BjMove.stand); // the bot: 16 against a 9
    for (final m in [BjMove.split, BjMove.double, BjMove.stand]) {
      expect(r.turn?.$1, 1);
      s.decided(r.current, r.upCard, r.moves(), m);
      r.act(m);
    }
    expect(r.settled, isTrue);
    expect(bjMovesOf(r).map((m) => (m.seat, m.cards.length, m.move)), [
      (0, 2, BjMove.stand),
      (1, 2, BjMove.split),
      (1, 2, BjMove.double),
      (1, 2, BjMove.stand),
    ]);
    final bot = Persona.bot('Rex', Look.cap);
    s.settled(r, 1, [(who: bot, bot: true), null]);
    expect([s.you['decisions'], s.you['byBook'], s.you['slips']], [3, 3, null]);
    expect(
      [s.you['splits'], s.you['doubles'], s.you['stands'], s.you['hands'], s.you['rounds']],
      [1, 1, 1, 2, 1],
    );
    expect(s.you['bookRun'], 1);
    expect(s.net, 20, reason: 'won the doubled 21, lost the 18 to 19');
    final rex = s.others['Rex']!;
    expect([rex.traits['stiffStands'], rex.traits['hands'], rex.net], [1, 1, -10]);
  });

  test('a session: a recap after five rounds; by the book earns the feat; insurance is off the book', () {
    final rng = Random(7);
    final shoe = Shoe(rng);
    final s = BjSession();
    final bots = [Persona.bot('Ann', Look.cap), Persona.bot('Bo', Look.shades)];
    GameRecap? recap() => s.recap(me: const Persona.you(), money: (n) => '$n', difficulty: Difficulty.easy);
    for (var i = 0; i < 25; i++) {
      if (i == 4) expect(recap(), isNull);
      final r = BjRound(shoe: shoe, bets: [10, 10, 10]);
      if (r.insuring) {
        s.insured(false);
        r.insure({});
      }
      while (r.playing) {
        final m = bjBook(r.current, r.upCard, r.moves());
        if (r.turn!.$1 == 1) s.decided(r.current, r.upCard, r.moves(), m);
        r.act(m);
      }
      s.settled(r, 1, [(who: bots[0], bot: true), null, (who: bots[1], bot: true)]);
    }
    final g = recap()!;
    expect(g.players.length, 3);
    expect(g.you!.traits['rounds'], 25);
    expect(g.you!.traits['bookRun'], 25);
    expect(g.you!.place == 1, s.net > 0);
    expect(g.allFeats.firstWhere((f) => f.id == 'blackjack.book').check(g, PlayRecord()), isTrue);
    final tips = g.tips;
    expect(tips.where((t) => !t.good), isEmpty);
    expect(tips.map((t) => t.title), contains('By the book'));
    expect(const BjNotes().notes(g.you!.traits, players: 3), contains('Plays by the book'));

    s.insured(true, trueCount: 0);
    s.insured(true, trueCount: 4);
    expect(s.you['badInsure'], 1);
    expect(const BjNotes().tips(s.you, players: 3, won: false).first.title, 'Skip insurance');
  });

  test('your rank goes by what your decisions give away, not by the cards', () {
    BjTally play(BjMove Function(BjHand h, PlayingCard up, List<BjMove> can) choose, {int rounds = 60}) {
      final shoe = Shoe(Random(3)), t = BjTally();
      for (var i = 0; i < rounds; i++) {
        if (shoe.due) shoe.shuffle();
        final r = BjRound(shoe: shoe, bets: [10], rules: const BjRules(insurance: false));
        while (r.playing) {
          final m = choose(r.current, r.upCard, r.moves());
          t.decided(r.current, r.upCard, r.moves(), m);
          r.act(m);
        }
      }
      return t;
    }

    final book = play(bjBook);
    expect(book.lost, 0);
    expect(book.worth, closeTo(1290, 1));
    // Never busting is a real leak; mimicking the dealer another.
    final timid = play((h, up, can) => h.total >= 12 ? BjMove.stand : BjMove.hit);
    expect(timid.worth, lessThan(900));
    expect(play(bjBook, rounds: 5).weight, lessThan(0.12), reason: 'five rounds say little');
    expect(book.weight, greaterThan(0.45));
  });

  test('a slip costs what it\'s worth: a crumb, or half a bet', () {
    double cost(String hand, String up, BjMove m) {
      final h = BjHand(10)..cards.addAll(c(hand));
      final t = BjTally()
        ..decided(h, c(up).single, BjMove.values.where((x) => x != BjMove.split).toList(), m);
      return t.lost;
    }

    // 12 against a 3: hit or stand, nearly the same.
    expect(cost('Ts 2d', '3c', BjMove.stand), inInclusiveRange(0.0, 0.04));
    // Hitting a made 20: no.
    expect(cost('Ts Kd', '6c', BjMove.hit), greaterThan(1));
    // Not doubling 11 against a 6.
    expect(cost('6s 5d', '6c', BjMove.hit), inInclusiveRange(0.2, 0.45));
  });

  test('beating a Hard table takes twenty rounds and leaving up', () {
    GameRecap sitting(int rounds, {required bool up}) {
      final s = BjSession();
      s.you['rounds'] = rounds;
      s.net = up ? 50 : -50;
      return s.recap(me: const Persona.you(), money: (n) => '$n', difficulty: Difficulty.hard)!;
    }

    int hard(GameRecap g) => (Notebook()..write(g)).record('blackjack').hardWins;
    expect(hard(sitting(bjHardRounds, up: true)), 1);
    expect(hard(sitting(bjHardRounds - 1, up: true)), 0);
    expect(hard(sitting(40, up: false)), 0);
  });
}
