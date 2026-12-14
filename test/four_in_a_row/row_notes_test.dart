import 'dart:math';

import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/games/four_in_a_row/row_notes.dart';
import 'package:duel/games/four_in_a_row/ui/row_controller.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';
import 'package:flutter_test/flutter_test.dart';

FourInARow play(List<int> moves, {int first = 0}) {
  final g = FourInARow(first: first);
  for (final m in moves) {
    g.drop(m);
  }
  return g;
}

void main() {
  test('a double threat across the bottom', () {
    final g = play([3, 3, 4, 4, 5, 0, 6]);
    final t = rowTraits(g);
    expect(t[0], containsPair('moves', 4));
    expect(t[0], containsPair('doubles', 1));
    expect(t[0], containsPair('across', 1));
    expect(t[0], containsPair('four', 1));
    expect(t[0], containsPair('wins', 1));
    expect(t[0], containsPair('first', 1));
    expect(t[1]['missedBlocks'], isNull, reason: 'two at once can\'t both be blocked');
    final feats = {
      for (final f in const RowNotes().feats('connect4'))
        if (f.check(
          GameRecap(
            gameId: 'connect4',
            title: 'Four in a Row',
            players: [RecapPlayer(who: const Persona.you(), place: 1, traits: t[0], you: true, bot: false)],
          ),
          PlayRecord(),
        ))
          f.id,
    };
    expect(feats, {'connect4.fork', 'connect4.quick'});
  });

  test('a missed block, and the tips for it', () {
    final g = play([3, 0, 3, 0, 3, 6, 3]);
    final t = rowTraits(g);
    expect(t[1], containsPair('missedBlocks', 1));
    expect(t[0], containsPair('upDown', 1));
    expect(t[0], containsPair('centre', 4));
    final tips = const RowNotes().tips(t[1], players: 2, won: false).map((c) => c.title);
    expect(tips, contains('Block their three'));
    expect(const RowNotes().notes(t[0], players: 2), contains('Plays the middle'));
  });

  test('a win by time goes to who the table says', () {
    final g = play([3, 0, 3]);
    final t = rowTraits(g, winner: 1);
    expect(t[1]['wins'], 1);
    expect(t[0]['wins'], isNull);
    expect(t[1]['four'], isNull);
  });

  test('a draw: both 1st, but nobody won', () {
    FourInARow? drawn;
    final rng = Random(3);
    while (drawn == null) {
      final g = FourInARow();
      while (!g.isOver) {
        final open = g.openColumns;
        // Never complete a four (unless forced).
        final safe = open.where((c) => !g.winningMoves(g.turn).contains(c)).toList();
        g.drop((safe.isEmpty ? open : safe)[rng.nextInt((safe.isEmpty ? open : safe).length)]);
      }
      if (g.draw) drawn = g;
    }
    final c = RowController(difficulty: Difficulty.easy, rng: Random(1), pace: 0.01)..game = drawn;
    final r = c.recap!;
    expect(r.drawn, isTrue);
    expect(r.players.map((p) => p.place), [1, 1]);
    expect(r.youWon, isFalse);
    expect(identical(c.recap, r), isTrue, reason: 'made once');
    c.dispose();
  });
}
