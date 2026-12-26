import '../cards.dart';
import '../tricks.dart';

/// How good the best five of these cards are, as a number that only means
/// something next to another (the same order as [evaluateHand]'s score):
/// for dealing hands out thousands of times.
int quickScore(List<PlayingCard> a, List<PlayingCard> b) {
  var c = 0, d = 0, h = 0, s = 0;
  void add(PlayingCard x) {
    final bit = 1 << (x.rank - 2);
    switch (x.suit) {
      case Suit.clubs:
        c |= bit;
      case Suit.diamonds:
        d |= bit;
      case Suit.hearts:
        h |= bit;
      case Suit.spades:
        s |= bit;
    }
  }

  for (var i = 0; i < a.length; i++) {
    add(a[i]);
  }
  for (var i = 0; i < b.length; i++) {
    add(b[i]);
  }
  final flush = Bits.count(c) >= 5
      ? c
      : Bits.count(d) >= 5
      ? d
      : Bits.count(h) >= 5
      ? h
      : Bits.count(s) >= 5
      ? s
      : 0;
  if (flush != 0) {
    final run = _straight(flush);
    if (run >= 0) return (8 << 20) | run;
  }
  final any = c | d | h | s;
  // Ranks held at least twice, three and four times.
  final two = (c & d) | (c & h) | (c & s) | (d & h) | (d & s) | (h & s);
  final three = (c & d & (h | s)) | (h & s & (c | d));
  final four = c & d & h & s;
  if (four != 0) {
    final q = Bits.top(four);
    return (7 << 20) | (q << 4) | _top(any & ~(1 << q));
  }
  if (three != 0) {
    final t = Bits.top(three);
    final pair = two & ~(1 << t);
    if (pair != 0) return (6 << 20) | (t << 4) | Bits.top(pair);
  }
  if (flush != 0) return (5 << 20) | _best(flush, 5);
  final run = _straight(any);
  if (run >= 0) return (4 << 20) | run;
  if (three != 0) {
    final t = Bits.top(three);
    return (3 << 20) | (t << 13) | _best(any & ~(1 << t), 2);
  }
  if (two != 0) {
    final p = Bits.top(two);
    final more = two & ~(1 << p);
    if (more != 0) {
      final q = Bits.top(more);
      return (2 << 20) | (p << 8) | (q << 4) | _top(any & ~(1 << p) & ~(1 << q));
    }
    return (1 << 20) | (p << 13) | _best(any & ~(1 << p), 3);
  }
  return _best(any, 5);
}

int _top(int m) => m == 0 ? 0 : Bits.top(m);

/// The highest [n] of [m]. (As a mask it sorts like the cards do.)
int _best(int m, int n) {
  for (var k = Bits.count(m); k > n; k--) {
    m &= m - 1;
  }
  return m;
}

/// The top card of the best straight in [m] (the wheel's is the Five, 3).
int _straight(int m) {
  for (var r = 12; r >= 4; r--) {
    if ((m >> (r - 4)) & 31 == 31) return r;
  }
  return m & 0x100F == 0x100F ? 3 : -1;
}
