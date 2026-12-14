import 'package:duel/games/bs/bs_notes.dart';
import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/cards.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('traits: plays, calls right and wrong, lies caught and got away with, proven lies', () {
    final g = BsGame(
      hands: [
        PlayingCard.parseAll('Ah Ad 2c 3c 5h'),
        PlayingCard.parseAll('As 2d 4c 9h'),
        PlayingCard.parseAll('Kc 2h 3d 7s'),
      ],
    );
    g.play(0, PlayingCard.parseAll('Ah Ad')); // Aces, true
    g.answer(1, call: true);
    g.answer(2, call: false);
    g.play(1, PlayingCard.parseAll('9h')); // "One 2": a lie
    final lie = g.last!;
    g.answer(2, call: true);
    g.answer(0, call: true);
    g.play(2, PlayingCard.parseAll('3d')); // 3s, true
    g.answer(0, call: false);
    g.answer(1, call: false);
    g.play(0, PlayingCard.parseAll('5h')); // "One 4": a lie nobody calls
    g.answer(1, call: false);
    g.answer(2, call: false);
    final t = bsTraits(g, proven: {lie});
    expect([t[0]['plays'], t[0]['lies'], t[0]['escapes'], t[0]['callsRight']], [2, 1, 1, 1]);
    expect([t[0]['proven'], t[0]['provenCalled'], t[0]['answers']], [1, 1, 2]);
    expect([t[1]['callsWrong'], t[1]['caught'], t[1]['pickups'], t[1]['picked']], [1, 1, 2, 3]);
    expect([t[2]['calls'], t[2]['callsRight'], t[2]['plays']], [1, 1, 1]);
    final tips = const BsNotes().tips(t[0], players: 3, won: false).map((c) => c.title);
    expect(tips, contains('Did the maths'));
    expect(tips, isNot(contains('Count the cards')));
    final missed = const BsNotes().tips({...t[0], 'provenCalled': 0}, players: 3, won: false);
    expect(missed.map((c) => c.title), contains('Count the cards'));
  });

  test('notes read rates, summed over games', () {
    const notes = BsNotes();
    expect(notes.notes({'plays': 1, 'answers': 2, 'calls': 2}, players: 3), isEmpty, reason: 'too little');
    expect(
      notes.notes({
        'games': 3,
        'plays': 20,
        'answers': 40,
        'calls': 14,
        'callsRight': 11,
        'lies': 2,
      }, players: 3),
      containsAll(['Calls are usually right', 'Calls BS a lot', 'Mostly honest']),
    );
  });
}
