import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';
import 'package:flutter_test/flutter_test.dart';

/// In the browser (no isolates) the bot thinks in slices: it must pick
/// exactly the move the phone's isolate would, at every level.
void main() {
  test('the sliced search picks the same move as the plain one', () async {
    final pos = Random(7);
    var checked = 0, pauses = 0;
    for (var i = 0; i < 80; i++) {
      final g = FourInARow(first: i % 2);
      final n = pos.nextInt(24);
      for (var k = 0; k < n && !g.isOver; k++) {
        g.drop(g.openColumns[pos.nextInt(g.openColumns.length)]);
      }
      if (g.isOver) continue;
      for (final d in Difficulty.values) {
        for (final seed in [i, i + 1000]) {
          final plain = RowBot(difficulty: d, rng: Random(seed), me: g.turn).decide(g);
          final sliced = await RowBot(difficulty: d, rng: Random(seed), me: g.turn).decideSliced(
            g,
            // Stop as often as it can, to cross every kind of node.
            slice: Duration.zero,
            pause: () async => pauses++,
          );
          expect(sliced, plain, reason: 'position $i (${g.moves}), ${d.label}, seed $seed');
          checked++;
        }
      }
    }
    expect(checked, greaterThan(300));
    expect(pauses, greaterThan(1000), reason: 'it never stopped to let the page draw');
  });

  test('the sliced search leaves the game alone', () async {
    final g = FourInARow()
      ..drop(3)
      ..drop(3)
      ..drop(2);
    final before = [
      for (final c in g.board) [...c],
    ];
    await RowBot(difficulty: Difficulty.hard, rng: Random(1), me: g.turn).decideSliced(g, pause: () async {});
    expect(g.board, before);
  });
}
