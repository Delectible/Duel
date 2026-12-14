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
}
