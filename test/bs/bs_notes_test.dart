import 'dart:math';

import 'package:duel/games/bs/bs_notes.dart';
import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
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

  test('last plays stopped, big piles called and picked up: as the table saw them', () {
    final rng = Random(6);
    var stops = 0;
    for (var game = 0; game < 12; game++) {
      final n = 2 + game % 3;
      final g = BsGame.deal(n, BsGame.shuffled(rng), first: game % n);
      final bots = [for (var p = 0; p < n; p++) BsBot(me: p, difficulty: Difficulty.hard, rng: rng)];
      final stopped = List.filled(n, 0), big = List.filled(n, 0), worst = List.filled(n, 0);
      while (!g.isOver) {
        if (g.phase == BsPhase.play) {
          g.play(g.turn, bots[g.turn].play(g));
          continue;
        }
        final had = [for (final h in g.hands) h.length], play = g.last!, at = g.events.length;
        for (final p in g.waitingOn) {
          if (g.phase == BsPhase.answer) g.answer(p, call: bots[p].call(g));
        }
        final e = g.events.skip(at).whereType<BsResolved>().single;
        if (!e.called) continue;
        final taker = e.taker!, pile = e.taken.fold(0, (s, x) => s + x.count);
        worst[taker] = max(worst[taker], pile);
        if (play.honest) continue;
        if (had[play.player] == 0) stopped[e.callers.first]++;
        if (pile >= 8) big[e.callers.first]++;
      }
      final t = bsTraits(g);
      expect([for (final x in t) x['stopped'] ?? 0], stopped, reason: 'game $game');
      expect([for (final x in t) x['bigCalls'] ?? 0], big, reason: 'game $game');
      expect([for (final x in t) x['worst'] ?? 0], worst, reason: 'game $game');
      stops += stopped.fold(0, (a, b) => a + b);
    }
    expect(stops, greaterThan(0));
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
