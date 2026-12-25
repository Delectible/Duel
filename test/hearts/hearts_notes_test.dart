import 'dart:math';

import 'package:duel/games/hearts/hearts_banter.dart';
import 'package:duel/games/hearts/hearts_notes.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/hearts/hearts.dart';
import 'package:flutter_test/flutter_test.dart';

TrickTaken trick(int taker, int leader, String cards, {int number = 1}) => TrickTaken(taker, [
  for (final (i, c) in PlayingCard.parseAll(cards).indexed) ((leader + i) % 4, c),
], number);

void main() {
  test('traits: points, the Queen, clean hands and moons, hand by hand', () {
    final g = Hearts(players: 4, rng: Random(1));
    g.events
      ..clear()
      ..addAll([
        // 1 led, 0 threw her on it, 2 took it.
        trick(2, 1, '9d Kd 4d Qs'),
        trick(3, 3, 'Ah 2h 3h 4h'),
        const HandScored(taken: [0, 0, 13, 13], points: [0, 0, 13, 13], scores: [0, 0, 13, 13]),
        const HandScored(taken: [26, 0, 0, 0], points: [0, 26, 26, 26], scores: [0, 26, 39, 39], moon: 0),
      ]);
    g.winners = [0];
    final t = heartsTraits(g);
    expect([t[0]['given'], t[0]['moons'], t[0]['clean'], t[0]['wins'], t[0]['points']], [1, 1, 1, 1, 26]);
    expect([t[2]['queens'], t[2]['under'], t[2]['hearts']], [1, 1, null]);
    expect([t[3]['hearts'], t[3]['ledHigh'], t[3]['queens']], [4, 1, null]);
    const notes = HeartsNotes();
    expect(notes.tips(t[0], players: 4, won: true).map((c) => c.title), contains('Shot the moon'));
    expect(
      notes.tips(t[2], players: 4, won: false).map((c) => c.title),
      containsAll(['Mind the Queen', 'Stop the moon']),
    );
    expect(notes.notes(t[0], players: 4), contains('Has shot the moon'));
    expect(notes.feats('hearts').map((f) => f.id), ['hearts.moon', 'hearts.queenless', 'hearts.clean']);
  });

  test('a word for the Queen changing hands, and for a moon; nothing for a plain trick', () {
    expect(trickMoment(trick(2, 1, '9d Kd 4d 5d'), taken: [0, 0, 0, 0], tricks: 13), isNull);
    final given = trick(2, 1, '9d Kd 4d Qs');
    expect(trickMoment(given, taken: [0, 0, 13, 0], tricks: 13)!.seat, 2);
    final yours = trick(0, 0, 'Kd 9d 4d Qs');
    expect(trickMoment(yours, taken: [13, 0, 0, 0], tricks: 13)!.seat, 3, reason: 'who gave her to you');
    expect(trickMoment(trick(0, 0, 'Qs 9s 4s 5s'), taken: [13, 0, 0, 0], tricks: 13), isNull);
    final last = trick(3, 0, '2d 9d 4d Ad', number: 13);
    expect(trickMoment(last, taken: [0, 0, 0, 26], tricks: 13)!.seat, 3);
    expect(trickMoment(trick(0, 0, 'Ad 9d 4d 2d', number: 13), taken: [26, 0, 0, 0], tricks: 13), isNotNull);
  });
}
