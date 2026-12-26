import 'dart:math';
import 'dart:typed_data';

import 'cards.dart';

/// Quick card sums for the bots that play a hand out in their head
/// (Spades, Hearts): a hand is four 13-bit masks, one a suit, bit 0 the
/// Two and bit 12 the Ace.
abstract final class Bits {
  static final Uint8List _count = Uint8List.fromList([
    for (var m = 0; m < 1 << 13; m++)
      () {
        var n = 0;
        for (var x = m; x != 0; x &= x - 1) {
          n++;
        }
        return n;
      }(),
  ]);

  static int count(int m) => _count[m];
  static int top(int m) => m.bitLength - 1;
  static int low(int m) => (m & -m).bitLength - 1;

  /// The cards of [m] under rank [r], and over it.
  static int under(int m, int r) => m & ((1 << r) - 1);
  static int over(int m, int r) => m & ~((2 << r) - 1);

  static int of(PlayingCard c) => c.suit.index * 13 + c.rank - 2;
  static PlayingCard card(int c) => PlayingCard(c % 13 + 2, Suit.values[c ~/ 13]);
}

/// Everyone's cards as one player might guess them: [me]'s own, [fixed]
/// ones known to sit with someone, and the rest dealt at random to where
/// they could be ([voids]: suits a player has shown they're out of, as
/// bits). [spare]: cards that may be nobody's.
class DealGuess {
  DealGuess({
    required this.players,
    required this.me,
    required List<PlayingCard> mine,
    required Iterable<PlayingCard> unseen,
    required this.sizes,
    required this.voids,
    this.fixed = const [],
  }) : _own = Int32List(4) {
    for (final c in mine) {
      _own[c.suit.index] |= 1 << (c.rank - 2);
    }
    final held = {for (final (_, c) in fixed) c};
    _pool = [
      for (final c in unseen)
        if (!held.contains(c)) Bits.of(c),
    ];
  }

  final int players, me;

  /// How many cards each player holds.
  final List<int> sizes;
  final List<int> voids;
  final List<(int, PlayingCard)> fixed;
  final Int32List _own;
  late final List<int> _pool;

  /// A deal: [player * 4 + suit] masks.
  Int32List deal(Random rng) {
    final out = Int32List(players * 4);
    for (var s = 0; s < 4; s++) {
      out[me * 4 + s] = _own[s];
    }
    final room = [for (var p = 0; p < players; p++) p == me ? 0 : sizes[p]];
    void give(int p, int c) {
      out[p * 4 + c ~/ 13] |= 1 << (c % 13);
      room[p]--;
    }

    for (final (p, c) in fixed) {
      give(p, Bits.of(c));
    }
    final pool = _pool;
    for (var i = pool.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final t = pool[i];
      pool[i] = pool[j];
      pool[j] = t;
    }
    // The suits fewest could hold go first, each card to someone with room
    // for it (more room, likelier).
    final could = [
      for (var s = 0; s < 4; s++)
        () {
          var n = 0;
          for (var p = 0; p < players; p++) {
            if (p != me && voids[p] & (1 << s) == 0) n++;
          }
          return n;
        }(),
    ];
    final order = [0, 1, 2, 3]..sort((a, b) => could[a].compareTo(could[b]));
    final spare = pool.length - room.fold<int>(0, (a, b) => a + b);
    int nobody = spare;
    for (final s in order) {
      for (final c in pool) {
        if (c ~/ 13 != s) continue;
        var sum = nobody;
        for (var p = 0; p < players; p++) {
          if (p != me && voids[p] & (1 << s) == 0) sum += room[p];
        }
        if (sum <= 0) {
          _squeeze(out, room, c, give, () => nobody--);
          continue;
        }
        var k = rng.nextInt(sum);
        if (k < nobody) {
          nobody--;
          continue;
        }
        k -= nobody;
        for (var p = 0; p < players; p++) {
          if (p == me || voids[p] & (1 << s) != 0) continue;
          k -= room[p];
          if (k < 0) {
            give(p, c);
            break;
          }
        }
      }
    }
    return out;
  }

  /// A card with nowhere left to go: swap it for one that can move.
  void _squeeze(Int32List out, List<int> room, int c, void Function(int, int) give, void Function() drop) {
    final s = c ~/ 13;
    final to = [
      for (var p = 0; p < players; p++)
        if (room[p] > 0) p,
    ];
    if (to.isEmpty) return drop();
    final q = to.first;
    for (var p = 0; p < players; p++) {
      if (p == me || p == q || voids[p] & (1 << s) != 0) continue;
      for (var t = 0; t < 4; t++) {
        if (voids[q] & (1 << t) != 0 || out[p * 4 + t] == 0) continue;
        final r = Bits.low(out[p * 4 + t]);
        if (fixed.any((f) => Bits.of(f.$2) == t * 13 + r)) continue;
        out[p * 4 + t] &= ~(1 << r);
        room[p]++;
        give(p, c);
        give(q, t * 13 + r);
        return;
      }
    }
    // Can't be (someone broke the rules): let them have it.
    give(q, c);
  }

  /// Who has shown to be out of what, as bits by player, from [tricks]
  /// (each the cards in the order they fell).
  static List<int> voidsFrom(int players, Iterable<List<(int, PlayingCard)>> tricks) {
    final out = List.filled(players, 0);
    for (final t in tricks) {
      if (t.isEmpty) continue;
      final led = t.first.$2.suit;
      for (final (p, c) in t.skip(1)) {
        if (c.suit != led) out[p] |= 1 << led.index;
      }
    }
    return out;
  }
}
