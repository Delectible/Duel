import 'package:duel_engine/chip_table/chip_table.dart';
import 'package:flutter_test/flutter_test.dart';

/// The chip bank's rules: bets, the pot, paying winners, splits with odd
/// chips, top ups, fixes, undo, rights.
void main() {
  ChipTable table([int start = 100]) => ChipTable(start: start)
    ..apply({
      'op': 'setup',
      'start': start,
      'players': ['Ann', 'Ben', 'Cat'],
    });

  test('bets, the pot and a winner', () {
    final t = table();
    final [a, b, c] = t.seats;
    t.apply({'op': 'bet', 'p': a.id, 'n': 10});
    t.apply({'op': 'bet', 'p': b.id, 'n': 25});
    expect(t.toCall(a), 15);
    expect(t.toCall(c), 25);
    expect(() => t.apply({'op': 'bet', 'p': c.id, 'n': 101}), throwsA(isA<ChipError>()));
    t.apply({'op': 'back', 'p': b.id});
    expect(b.stack, 100);
    t.apply({'op': 'gather'});
    expect(t.pot, 10);
    expect(a.bet, 0);
    t.apply({'op': 'bet', 'p': c.id, 'n': 5});
    t.apply({'op': 'win', 'p': c.id});
    expect(c.stack, 110);
    expect(t.pot, 0);
    expect(t.total, 300);
    expect(t.log.last, 'Cat won 15');
  });

  test('split: whole chips, odd ones from the dealer\'s left', () {
    expect(splitShares(100, 3), [34, 33, 33]);
    expect(splitShares(110, 3, unit: 5), [40, 35, 35]);
    expect(splitShares(7, 2, unit: 5), [7, 0]);
    final t = table();
    final [a, b, c] = t.seats;
    t.apply({'op': 'button', 'p': a.id});
    t.apply({'op': 'ante', 'n': 1});
    expect(t.middle, 3);
    // Odd chip to Ben (the dealer's left), not Cat.
    t.apply({
      'op': 'split',
      'ps': [c.id, b.id],
    });
    expect(b.stack, 101);
    expect(c.stack, 100);
    expect(a.stack, 99);
    // The button moved on after the pot.
    expect(t.button, b.id);
  });

  test('top up, fix, side pot, remove, reset', () {
    final t = table();
    final [a, b, c] = t.seats;
    t.apply({'op': 'topup', 'p': a.id, 'n': 50});
    expect(a.stack, 150);
    expect(a.bought, 150);
    t.apply({'op': 'set', 'p': b.id, 'n': 80});
    expect(b.net, -20);
    t.apply({'op': 'bet', 'p': a.id, 'n': 40});
    t.apply({'op': 'bet', 'p': b.id, 'n': 40});
    t.apply({'op': 'take', 'p': c.id, 'n': 30});
    expect(c.stack, 130);
    expect(t.pot, 50);
    t.apply({'op': 'remove', 'p': c.id});
    expect(t.seats, hasLength(2));
    t.apply({'op': 'add', 'name': 'Dan'});
    expect(t.seats.last.stack, 100);
    t.apply({'op': 'reset'});
    expect([for (final s in t.seats) s.stack], [100, 100, 100]);
    expect(t.pot, 0);
  });

  test('undo, resends and rights', () {
    final t = ChipTable(start: 50)
      ..apply({
        'op': 'setup',
        'players': [
          {'name': 'Ann', 'uid': 'ann'},
          {'name': 'Ben', 'uid': 'ben'},
          {'name': 'Gran'},
        ],
      }, by: 'ann');
    expect(
      () => t.apply({'op': 'bet', 'p': 'ben', 'n': 5}, by: 'ann', host: false),
      throwsA(isA<ChipError>()),
    );
    t.apply({'op': 'bet', 'p': 'ben', 'n': 5}, by: 'ben', host: false);
    // Someone without a phone: the host (the banker) moves their chips.
    expect(
      () => t.apply({'op': 'bet', 'p': t.seats[2].id, 'n': 5}, by: 'ben', host: false),
      throwsA(isA<ChipError>()),
    );
    t.apply({'op': 'bet', 'p': t.seats[2].id, 'n': 5, 'id': 'x'}, by: 'ann');
    t.apply({'op': 'bet', 'p': t.seats[2].id, 'n': 5, 'id': 'x'}, by: 'ann');
    expect(t.seats[2].bet, 5);
    // The pot, the button, top-ups and antes: the host's too.
    for (final op in [
      {'op': 'gather'},
      {'op': 'win', 'p': 'ben'},
      {'op': 'button', 'p': 'ben'},
      {'op': 'topup', 'p': 'ben', 'n': 10},
      {'op': 'ante', 'n': 1},
      {'op': 'setup'},
    ]) {
      expect(() => t.apply(op, by: 'ben', host: false), throwsA(isA<ChipError>()), reason: '${op['op']}');
    }
    expect(t.mayUndo('ben', host: false), isFalse);
    expect(() => t.apply({'op': 'undo'}, by: 'ben', host: false), throwsA(isA<ChipError>()));
    expect(() => t.apply({'op': 'undo', 'last': t.moves - 1}, by: 'ann'), throwsA(isA<ChipError>()));
    t.apply({'op': 'undo', 'last': t.moves}, by: 'ann');
    expect(t.seats[2].bet, 0);
    // Then Ben's bet (his own), and back to nothing.
    t.apply({'op': 'undo'}, by: 'ben', host: false);
    expect(t.seats[1].stack, 50);
    expect(t.canUndo, isFalse);
    expect(() => t.apply({'op': 'reset'}, by: 'ben', host: false), throwsA(isA<ChipError>()));
    // Saved and loaded, it's the same table.
    final back = ChipTable.fromJson(t.toJson());
    expect(back.toJson(), t.toJson());
  });

  test('stacks break down into chips players would hold', () {
    final kinds = chipPresets.first.chips;
    final (chips, left) = breakDown(500, kinds);
    expect(left, 0);
    expect(chips.fold(0, (a, c) => a + c.$1.value * c.$2), 500);
    expect(chips.every((c) => c.$2 > 0), isTrue);
    final (odd, rest) = breakDown(7, const [ChipKind('red', 5)]);
    expect(odd.single.$2, 1);
    expect(rest, 2);
  });
}
