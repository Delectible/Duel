import 'dart:math';
import 'dart:typed_data';

import '../cards.dart';
import '../thought.dart';
import '../tricks.dart';
import 'hearts.dart';

/// Extra Hard's Hearts: before every card it deals out what it can't see,
/// time after time, only the ways it could be (who ran out of what, the
/// three it passed and to whom), plays each hand to the end with everyone
/// playing sensibly, and picks the card that leaves it best off.
abstract final class HeartsThink {
  static int playBudget = 900, passBudget = 900;

  static DealGuess guess(Hearts g, int me, {List<PlayingCard> passed = const [], int to = 0}) {
    final mine = g.hands[me];
    final gone = {...g.seen, ...mine};
    return DealGuess(
      players: g.players,
      me: me,
      mine: mine,
      unseen: [
        for (final c in PlayingCard.fullDeck)
          if (!gone.contains(c) && (g.players == 4 || c != const PlayingCard(2, Suit.diamonds))) c,
      ],
      sizes: [for (final h in g.hands) h.length],
      voids: DealGuess.voidsFrom(g.players, [
        for (final e in g.handEvents.whereType<TrickTaken>()) e.cards,
        g.trick,
      ]),
      fixed: [
        for (final c in passed)
          if (!gone.contains(c)) (to, c),
      ],
    );
  }

  static Thought<PlayingCard> play(Hearts g, int me, Random rng) {
    final legal = g.legal(me);
    if (legal.length == 1) return Settled(legal.single);
    // Cards next to each other in hand are the same card.
    final moves = <PlayingCard>[];
    final sorted = [...legal]..sort((a, b) => a.id.compareTo(b.id));
    for (final c in sorted) {
      final twin = moves.any((m) {
        if (m.suit != c.suit || Hearts.worth(m) != Hearts.worth(c)) return false;
        for (var r = m.rank + 1; r < c.rank; r++) {
          final between = PlayingCard(r, c.suit);
          if (!g.seen.contains(between) && !g.hands[me].contains(between)) return false;
          if (g.trick.any((t) => t.$2 == between)) return false;
        }
        return true;
      });
      if (!twin) moves.add(c);
    }
    if (moves.length == 1) return Settled(moves.single);
    final deal = guess(g, me, passed: g.passed[me], to: g.passTo(me));
    return Playouts<Int32List, PlayingCard>(
      moves: moves,
      budget: playBudget,
      deal: () => deal.deal(rng),
      play: (world, c) {
        final sim = HeartsSim.from(g, world, rng)..play(Bits.of(c));
        return _worth(g, me, sim.finish());
      },
    );
  }

  /// How the scores would stand for [me] after a hand of [taken]: points
  /// are bad, more so near the end, and so is anyone else getting away.
  static double _worth(Hearts g, int me, Int32List taken) {
    final n = g.players;
    var moon = -1;
    for (var p = 0; p < n; p++) {
      if (taken[p] == Hearts.allPoints) moon = p;
    }
    int points(int p) => moon < 0 ? taken[p] : (p == moon ? 0 : Hearts.allPoints);
    final mine = g.scores[me] + points(me);
    var others = 0.0, lowest = 1 << 20, highest = mine;
    for (var p = 0; p < n; p++) {
      if (p == me) continue;
      final s = g.scores[p] + points(p);
      others += s;
      lowest = min(lowest, s);
      highest = max(highest, s);
    }
    // Over: won or lost is what counts.
    if (highest >= g.target) return mine < lowest ? 40 : (mine == lowest ? 20 : -20);
    return (0.6 * lowest + 0.4 * others / (n - 1) - mine).clamp(-60.0, 60.0) * 0.8;
  }

  /// Which three to pass: the likely ones ([order], most wanted gone
  /// first) three at a time, each hand played out.
  static Thought<List<PlayingCard>> pass(
    Hearts g,
    int me,
    Random rng,
    List<PlayingCard> usual,
    List<PlayingCard> order,
  ) {
    final some = order.take(7).toList();
    final sets = <List<PlayingCard>>[usual];
    for (var a = 0; a < some.length; a++) {
      for (var b = a + 1; b < some.length; b++) {
        for (var c = b + 1; c < some.length; c++) {
          if (a + b + c > 9) continue;
          final s = [some[a], some[b], some[c]];
          if (!s.every(usual.contains)) sets.add(s);
        }
      }
    }
    final deal = guess(g, me);
    final n = g.players;
    return Playouts<Int32List, List<PlayingCard>>(
      moves: sets,
      budget: passBudget,
      deal: () => deal.deal(rng),
      play: (world, mine) {
        final hands = Int32List.fromList(world);
        final all = [
          for (var p = 0; p < n; p++)
            p == me ? [for (final c in mine) Bits.of(c)] : HeartsSim.passFrom(world, p),
        ];
        for (var p = 0; p < n; p++) {
          for (final c in all[p]) {
            hands[p * 4 + c ~/ 13] &= ~(1 << (c % 13));
          }
        }
        var first = 0;
        for (var p = 0; p < n; p++) {
          final to = g.passTo(p);
          for (final c in all[p]) {
            hands[to * 4 + c ~/ 13] |= 1 << (c % 13);
          }
        }
        for (var p = 0; p < n; p++) {
          if (hands[p * 4] & 1 != 0) first = p;
        }
        final sim = HeartsSim(n, hands, rng)..turn = first;
        return _worth(g, me, sim.finish());
      },
    );
  }
}

/// A bare hand of Hearts for playing out: everyone ducks, throws what
/// hurts and minds the Queen.
class HeartsSim {
  HeartsSim(this.players, this.hands, this.rng) : taken = Int32List(players), out = Int32List(4) {
    for (var p = 0; p < players; p++) {
      for (var s = 0; s < 4; s++) {
        out[s] |= hands[p * 4 + s];
        left += Bits.count(hands[p * 4 + s]);
      }
    }
  }

  factory HeartsSim.from(Hearts g, Int32List world, Random rng) {
    final sim = HeartsSim(g.players, Int32List.fromList(world), rng)
      ..turn = g.turn
      ..broken = g.heartsBroken
      ..first = g.tricksPlayed == 0;
    for (var p = 0; p < g.players; p++) {
      sim.taken[p] = g.taken[p];
    }
    for (final (p, c) in g.trick) {
      sim._lay(p, Bits.of(c));
    }
    return sim;
  }

  static const _hearts = 2, _spades = 3, _queen = 3 * 13 + 10;

  final int players;
  final Int32List hands, taken;

  /// Every card still in someone's hand.
  final Int32List out;
  final Random rng;
  int turn = 0, left = 0;
  bool broken = false, first = true;

  int _n = 0, _led = -1, _high = -1, _holder = -1, _points = 0;

  void _lay(int p, int c) {
    final s = c ~/ 13, r = c % 13;
    if (_n == 0) {
      _led = s;
      _high = r;
      _holder = p;
    } else if (s == _led && r > _high) {
      _high = r;
      _holder = p;
    }
    if (s == _hearts) {
      _points++;
      broken = true;
    } else if (c == _queen) {
      _points += 13;
    }
    _n++;
  }

  void play(int c) {
    final bit = ~(1 << (c % 13)), s = c ~/ 13;
    hands[turn * 4 + s] &= bit;
    out[s] &= bit;
    left--;
    _lay(turn, c);
    if (_n < players) {
      turn = turn + 1 == players ? 0 : turn + 1;
      return;
    }
    taken[_holder] += _points;
    turn = _holder;
    _n = 0;
    _points = 0;
    first = false;
  }

  Int32List finish() {
    while (left > 0) {
      play(_choose(turn));
    }
    return taken;
  }

  /// Anyone with every point so far, and plenty.
  int get _shooter {
    var who = -1;
    for (var p = 0; p < players; p++) {
      if (taken[p] == 0) continue;
      if (who >= 0) return -1;
      who = p;
    }
    return who >= 0 && taken[who] >= 8 ? who : -1;
  }

  int _choose(int p) {
    final at = p * 4;
    if (_n == 0) return _lead(p, at);
    final m = hands[at + _led];
    if (m == 0) return _throw(p, at);
    if (m & (m - 1) == 0) return _led * 13 + Bits.top(m);
    final last = _n == players - 1;
    final base = _led * 13;
    final under = Bits.under(m, _high);
    if (_led == _spades) {
      // The Queen under the King or the Ace; never otherwise if it helps.
      if (under & (1 << 10) != 0) return _queen;
      final fine = m & ~(1 << 10);
      final low = Bits.under(fine, _high);
      if (last && _points == 0) return base + Bits.top(fine);
      final queenOut = out[_spades] & ~hands[at + _spades] & (1 << 10) != 0;
      final below = Bits.under(fine, 10);
      if (queenOut && !last && below != 0) return base + Bits.top(low & below != 0 ? low & below : below);
      if (low != 0) return base + Bits.top(low);
      return base + (last ? Bits.top(fine) : Bits.low(fine));
    }
    if (_points > 0 && _points < 13 && _shooter == _holder) {
      final over = Bits.over(m, _high);
      if (over != 0) return base + (last ? Bits.low(over) : Bits.top(over));
    }
    if (last && _points == 0) return base + Bits.top(m);
    if (first) return base + Bits.top(m);
    if (under != 0) return base + Bits.top(under);
    if (last) return base + Bits.top(m);
    return base + Bits.low(m);
  }

  int _throw(int p, int at) {
    final spades = hands[at + _spades];
    if (!first && spades & (1 << 10) != 0) return _queen;
    if (spades >> 11 != 0 && out[_spades] & ~spades & (1 << 10) != 0) return _spades * 13 + Bits.top(spades);
    final hearts = first ? 0 : hands[at + _hearts];
    if (_shooter == _holder && _points >= 0) {
      // Not a point for them.
      for (var s = 0; s < 4; s++) {
        final m = hands[at + s];
        if (s != _hearts && m != 0) return s * 13 + Bits.top(m);
      }
    }
    var best = -1;
    var most = -1.0;
    for (var s = 0; s < 4; s++) {
      final m = s == _hearts ? hearts : hands[at + s];
      if (m == 0) continue;
      final r = Bits.top(m);
      if (s == _spades && first && r == 10) continue;
      // What it would catch: more of theirs under it than over it.
      final theirs = out[s] & ~m;
      final n = Bits.count(theirs);
      final risk = n == 0 ? 1.0 : Bits.count(Bits.under(theirs, r)) / n;
      final v = risk * (s == _hearts ? 14 : 10) + (s == _hearts ? 3 : 0) + (m & (m - 1) == 0 ? 2 : 0);
      if (v > most) {
        most = v;
        best = s * 13 + r;
      }
    }
    if (best >= 0) return best;
    // Nothing but points on the first trick.
    for (var s = 3; s >= 0; s--) {
      if (hands[at + s] != 0) return s * 13 + Bits.top(hands[at + s]);
    }
    throw StateError('empty hand');
  }

  int _lead(int p, int at) {
    if (first && hands[at] & 1 != 0) return 0; // the Two of clubs
    var best = -1;
    var least = double.infinity;
    final queenOut = out[_spades] & ~hands[at + _spades] & (1 << 10) != 0;
    // Everyone's points: go on taking them.
    final shooting = _shooter == p;
    for (var s = 0; s < 4; s++) {
      final m = hands[at + s];
      if (m == 0) continue;
      if (s == _hearts && !broken && (hands[at] | hands[at + 1] | hands[at + 3]) != 0) continue;
      final theirs = out[s] & ~m;
      final n = Bits.count(theirs);
      if (shooting) {
        final r = Bits.top(m);
        final v = Bits.over(theirs, r) == 0 ? -5.0 - r : 20.0 - r;
        if (v < least) {
          least = v;
          best = s * 13 + r;
        }
        continue;
      }
      var r = Bits.low(m);
      if (s == _spades) {
        final fishing = m & ~(1 << 10) & ((1 << 10) - 1);
        if (r == 10 && Bits.count(m) > 1) r = Bits.low(m & ~(1 << 10));
        if (queenOut && fishing != 0 && m >> 10 == 0) {
          final v = -1.0 + rng.nextDouble();
          if (v < least) {
            least = v;
            best = s * 13 + Bits.top(fishing);
          }
          continue;
        }
      }
      if (n == 0) {
        final v = 9.0 + rng.nextDouble();
        if (v < least) {
          least = v;
          best = s * 13 + r;
        }
        continue;
      }
      final risk = Bits.count(Bits.under(theirs, r)) / n;
      var v = s == _hearts ? risk * 5 + 0.4 : risk * (n >= (players - 1) * 2.4 ? 1.5 : 5);
      if (s == _spades && r >= 10) v += queenOut || r == 10 ? 12 : 1;
      if (s != _hearts && queenOut) v += risk * 2;
      v += rng.nextDouble() * 0.8;
      if (v < least) {
        least = v;
        best = s * 13 + r;
      }
    }
    return best;
  }

  /// Three to pass, the usual way: the Queen and what catches her when
  /// they're not looked after, then the highest.
  static List<int> passFrom(Int32List hands, int p) {
    final m = [for (var s = 0; s < 4; s++) hands[p * 4 + s]];
    final out = <int>[];
    for (var k = 0; k < 3; k++) {
      var best = -1;
      var most = -100.0;
      for (var s = 0; s < 4; s++) {
        for (var x = m[s]; x != 0;) {
          final r = Bits.top(x);
          x &= ~(1 << r);
          final lower = Bits.count(Bits.under(m[s], r));
          final double v;
          if (s == _spades) {
            final guards = Bits.count(Bits.under(m[s], 10));
            v = r < 10 ? -10 : (guards >= 4 ? 4 : (r == 10 ? 40 : 26.0 + r));
          } else if (s == _hearts) {
            v = (r + 2) * 1.15 + 2 - (lower >= 3 ? 5 : 0);
          } else {
            v = r + 2 - lower * 1.6 + (4 - Bits.count(m[s])) * 1.5;
          }
          if (v > most) {
            most = v;
            best = s * 13 + r;
          }
        }
      }
      out.add(best);
      m[best ~/ 13] &= ~(1 << (best % 13));
    }
    return out;
  }
}
