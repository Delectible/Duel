import 'dart:math';
import 'dart:typed_data';

import '../cards.dart';
import '../thought.dart';
import '../tricks.dart';
import 'spades.dart';
import 'spades_bot.dart';

/// Extra Hard's Spades: deals out what it can't see, time after time, only
/// the ways it could be (who ran out of what, hands that fit what everyone
/// bid), plays each hand to the end and picks the bid, or the card, that
/// leaves its side best off.
abstract final class SpadesThink {
  static int playBudget = 900, bidBudget = 1100;

  static DealGuess _guess(Spades g, int me, Set<PlayingCard> dead) {
    final mine = g.hands[me];
    final gone = {...g.seen, ...mine, ...dead};
    return DealGuess(
      players: g.players,
      me: me,
      mine: mine,
      unseen: [
        for (final c in PlayingCard.fullDeck)
          if (!gone.contains(c)) c,
      ],
      sizes: [for (final h in g.hands) h.length],
      voids: DealGuess.voidsFrom(g.players, [
        for (final e in g.handEvents.whereType<TrickWon>()) e.cards,
        g.trick,
      ]),
    );
  }

  /// The one of a few deals that fits the bids best: what each has won and
  /// could still win against what they said.
  static Int32List _likely(Spades g, int me, DealGuess guess, Random rng) {
    Int32List? pick;
    var least = double.infinity;
    for (var k = 0; k < 3; k++) {
      final w = guess.deal(rng);
      var off = 0.0;
      for (var p = 0; p < g.players; p++) {
        final bid = g.bids[p];
        if (p == me || bid == null) continue;
        final d = g.tricksWon[p] + SpadesSim.estimate(w, p, g.players) - bid;
        off += bid == 0 ? (d > 0 ? 3 * d * d : 0) : d * d;
      }
      off += rng.nextDouble() * 1.5;
      if (off < least) {
        least = off;
        pick = w;
      }
    }
    return pick!;
  }

  /// The head start the usual card gets, in points, and for how many
  /// deals it counts.
  static double lean = 8, trust = 30;

  /// [usual]: what a good player would play without thinking, which takes
  /// some beating (not only luck in the deals).
  static Thought<PlayingCard> play(Spades g, int me, Random rng, Set<PlayingCard> dead, PlayingCard usual) {
    final legal = g.legal(me);
    if (legal.length == 1) return Settled(legal.single);
    final moves = <PlayingCard>[];
    for (final c in [...legal]..sort((a, b) => a.id.compareTo(b.id))) {
      if (!moves.any((m) => _same(g, me, m, c))) moves.add(c);
    }
    if (moves.length == 1) return Settled(moves.single);
    final guess = _guess(g, me, dead);
    return Playouts<Int32List, PlayingCard>(
      moves: moves,
      budget: playBudget,
      prior: [for (final m in moves) _same(g, me, m, usual) ? lean : 0],
      trust: trust,
      deal: () => _likely(g, me, guess, rng),
      play: (world, c) {
        final sim = SpadesSim.from(g, world, rng)..play(Bits.of(c));
        sim.finish();
        return _worth(g, me, sim);
      },
    );
  }

  /// Two cards of one suit with nothing between them that's still about.
  static bool _same(Spades g, int me, PlayingCard a, PlayingCard b) {
    if (a.suit != b.suit) return false;
    for (var r = min(a.rank, b.rank) + 1; r < max(a.rank, b.rank); r++) {
      final between = PlayingCard(r, a.suit);
      if (!g.seen.contains(between) && !g.hands[me].contains(between)) return false;
      if (g.trick.any((t) => t.$2 == between)) return false;
    }
    return true;
  }

  static Thought<int> bid(Spades g, int me, Random rng, Set<PlayingCard> dead) {
    final usual = SpadesBot.suggest(g.hands[me], g.players);
    final guess = _guess(g, me, dead);
    return Playouts<Int32List, int>(
      moves: [
        usual,
        for (final d in const [-3, -2, -1, 1, 2, 3])
          if (usual + d >= 1 && usual + d <= 13) usual + d,
        if (usual <= 4) 0,
      ],
      budget: bidBudget,
      deal: () => _likely(g, me, guess, rng),
      play: (world, b) {
        final sim = SpadesSim.from(g, world, rng);
        for (var p = 0; p < g.players; p++) {
          sim.bids[p] = p == me ? b : g.bids[p] ?? max(1, sim.usualBid(p));
        }
        sim.turn = (g.dealer + 1) % g.players;
        sim.finish();
        // (People hunt a Nil harder than the play-outs do.)
        return _worth(g, me, sim) - (b == 0 ? nilFear : 0);
      },
    );
  }

  static double nilFear = 40;

  /// How the scores would stand for [me]'s side after the hand.
  static double _worth(Spades g, int me, SpadesSim sim) {
    final mine = g.team(me);
    final s = [0.0, 0.0];
    for (var t = 0; t < 2; t++) {
      var bid = 0, tricks = 0, bags = 0, points = 0;
      for (var p = 0; p < g.players; p++) {
        if (g.team(p) != t) continue;
        if (sim.bids[p] == 0) {
          points += sim.won[p] == 0 ? 100 : -100;
          bags += sim.won[p];
        } else {
          bid += sim.bids[p];
          tricks += sim.won[p];
        }
      }
      if (bid > 0 && tricks < bid) {
        points -= 10 * bid;
      } else {
        points += 10 * bid;
        bags += tricks - bid;
      }
      final count = g.bagCount[t];
      s[t] = g.scores[t] + points + bags.toDouble();
      // A bag costs its share of the hundred, and the tenth all of it.
      s[t] -= count + bags >= 10 ? 100 - 9.0 * count : 9.0 * bags;
      if (count + bags >= 10) s[t] -= 9.0 * (count + bags - 10);
    }
    final lead = s[mine] - s[1 - mine];
    final top = max(s[0], s[1]);
    final over = top >= g.target || min(s[0], s[1]) <= Spades.mercy;
    return lead + (over ? (lead > 0 ? 150 : -150) : 0);
  }
}

/// A bare hand of Spades for playing out: everyone goes for their bid,
/// ducks once it's made, and minds the Nils.
class SpadesSim {
  SpadesSim(this.players, this.hands, this.rng) : won = Int32List(players), bids = Int32List(players);

  factory SpadesSim.from(Spades g, Int32List world, Random rng) {
    final sim = SpadesSim(g.players, Int32List.fromList(world), rng)
      ..turn = g.turn
      ..broken = g.spadesBroken
      ..left = 13 - g.tricksPlayed;
    for (var p = 0; p < g.players; p++) {
      sim.won[p] = g.tricksWon[p];
      sim.bids[p] = g.bids[p] ?? 0;
    }
    for (var p = 0; p < g.players; p++) {
      for (var s = 0; s < 4; s++) {
        sim.out[s] |= sim.hands[p * 4 + s];
      }
    }
    for (final (p, c) in g.trick) {
      sim._lay(p, Bits.of(c));
    }
    return sim;
  }

  static const _spades = 3;

  final int players;
  final Int32List hands, won, bids;
  final Int32List out = Int32List(4);
  final Random rng;
  int turn = 0, left = 13;
  bool broken = false;

  int _n = 0, _led = -1, _suit = -1, _high = -1, _holder = -1;

  /// Roughly the tricks [p]'s cards are worth.
  static double estimate(Int32List hands, int p, int players) {
    final at = p * 4;
    final sp = hands[at + _spades];
    final n = Bits.count(sp);
    var t = max(0, n - 3) * 0.85;
    if (sp & (1 << 12) != 0) t += 1;
    if (sp & (1 << 11) != 0) t += n >= 2 ? 0.9 : 0.4;
    if (sp & (1 << 10) != 0) t += n >= 3 ? 0.7 : 0.2;
    var spare = max(0, n - 2);
    var all = n;
    for (var s = 0; s < 3; s++) {
      final m = hands[at + s];
      final k = Bits.count(m);
      all += k;
      if (m & (1 << 12) != 0) t += k <= 5 ? 0.95 : 0.7;
      if (m & (1 << 11) != 0) t += k >= 2 ? 0.65 : 0.2;
      if (m & (1 << 10) != 0 && k >= 3) t += 0.25;
      if (spare > 0 && k <= 1) {
        t += k == 0 ? 0.8 : 0.5;
        spare--;
      }
    }
    // (Bot games say a little more: see [SpadesBot.suggest].)
    return players == 4 ? t + 0.5 * all / 13 : (4.1 * all / 13 + 0.73 * t);
  }

  int usualBid(int p) => estimate(hands, p, players).round().clamp(1, 13);

  void _lay(int p, int c) {
    final s = c ~/ 13, r = c % 13;
    if (_n == 0) {
      _led = _suit = s;
      _high = r;
      _holder = p;
    } else if (s == _suit ? r > _high : s == _spades) {
      _suit = s;
      _high = r;
      _holder = p;
    }
    if (s == _spades) broken = true;
    _n++;
  }

  void play(int c) {
    final bit = ~(1 << (c % 13)), s = c ~/ 13;
    hands[turn * 4 + s] &= bit;
    out[s] &= bit;
    _lay(turn, c);
    if (_n < players) {
      turn = turn + 1 == players ? 0 : turn + 1;
      return;
    }
    won[_holder]++;
    turn = _holder;
    _n = 0;
    left--;
  }

  void finish() {
    while (left > 0) {
      play(_choose(turn));
    }
  }

  bool _with(int a, int b) => players == 4 ? (a - b).isEven : a == b;

  /// How many more tricks [p]'s side needs, and the side against.
  int _need(int p, bool ours) {
    var n = 0;
    for (var q = 0; q < players; q++) {
      if (_with(p, q) == ours && bids[q] > 0) n += bids[q] - won[q];
    }
    return n;
  }

  /// Someone against [p] who bid Nil and still has it.
  int _prey(int p) {
    for (var q = 0; q < players; q++) {
      if (bids[q] == 0 && won[q] == 0 && !_with(p, q)) return q;
    }
    return -1;
  }

  int _choose(int p) {
    final at = p * 4;
    final prey = _prey(p);
    final nil = bids[p] == 0 && won[p] == 0;
    final need = _need(p, true), theirs = _need(p, false);
    final wants = bids[p] > 0 && (need > 0 || (theirs > 0 && theirs > left - 2));
    if (_n == 0) return _lead(p, at, nil || (prey >= 0 && need <= left ~/ 2), wants);
    final last = _n == players - 1;
    final mate = players == 4 ? (p + 2) % 4 : -1;
    final m = hands[at + _led];
    if (m != 0) {
      final base = _led * 13;
      if (m & (m - 1) == 0) return base + Bits.top(m);
      final over = _suit == _led ? Bits.over(m, _high) : 0;
      final under = m & ~over;
      if (nil) return base + (under != 0 ? Bits.top(under) : (last ? Bits.top(m) : Bits.low(m)));
      // They're stuck with it: leave it with them. Still to play: stay low.
      if (prey >= 0 && under != 0) {
        if (_holder == prey) return base + Bits.top(under);
        final to = (prey - p) % players;
        if (to < players - _n && need <= left - 2) return base + Bits.low(under);
      }
      if (_holder == mate) {
        final cover = bids[mate] == 0 && won[mate] == 0;
        if (cover && over != 0) return base + Bits.top(over);
        if (last || _high >= 11 || Bits.over(out[_led] & ~m, _high) == 0) {
          return base + _duck(under, m, wants);
        }
      }
      if (over != 0 && (wants || (mate >= 0 && bids[mate] == 0 && won[mate] == 0))) {
        if (last) return base + Bits.low(over);
        final top = Bits.top(over);
        // The highest left, or it's only thrown away.
        if (Bits.over(out[_led] & ~m, top) == 0) return base + top;
        return base + (_n == players - 2 && players == 4 ? top : Bits.low(m));
      }
      return base + _duck(under, m, wants);
    }
    // Out of the suit led.
    final sp = hands[at + _spades];
    final beats = sp == 0 ? 0 : (_suit == _spades ? Bits.over(sp, _high) : sp);
    if (prey >= 0 && _holder == prey && (hands[at] | hands[at + 1] | hands[at + 2]) != 0) {
      return _shed(at, true);
    }
    if (nil) {
      final safe = sp & ~beats;
      if (safe != 0) return _spades * 13 + Bits.top(safe);
      return _shed(at, true);
    }
    final fine =
        _holder == mate && (last || (_suit == _led && _high >= 11)) && !(bids[mate] == 0 && won[mate] == 0);
    if (wants && beats != 0 && !fine) return _spades * 13 + Bits.low(beats);
    return _shed(at, !wants);
  }

  int _duck(int under, int m, bool wants) {
    if (under == 0) return Bits.low(m);
    return wants ? Bits.low(under) : Bits.top(under);
  }

  /// Throws a side card (the lowest, or the highest when tricks aren't
  /// wanted), a spade only when there's nothing else.
  int _shed(int at, bool high) {
    var best = -1, v = 99;
    for (var s = 0; s < 3; s++) {
      final m = hands[at + s];
      if (m == 0) continue;
      final r = high ? Bits.top(m) : Bits.low(m);
      final x = high ? -r : r * 2 + Bits.count(m);
      if (x < v) {
        v = x;
        best = s * 13 + r;
      }
    }
    if (best >= 0) return best;
    return _spades * 13 + Bits.low(hands[at + _spades]);
  }

  int _lead(int p, int at, bool nil, bool wants) {
    var best = -1;
    var most = -1e9;
    final side = hands[at] | hands[at + 1] | hands[at + 2];
    for (var s = 0; s < 4; s++) {
      final m = hands[at + s];
      if (m == 0) continue;
      if (s == _spades && !broken && side != 0) continue;
      final theirs = out[s] & ~m;
      final top = Bits.top(m), low = Bits.low(m);
      if (nil || !wants) {
        final v = -Bits.count(Bits.under(theirs, low)) - (s == _spades ? 3 : 0) + rng.nextDouble();
        if (v > most) {
          most = v;
          best = s * 13 + low;
        }
        continue;
      }
      final boss = Bits.over(theirs, top) == 0;
      final len = Bits.count(m);
      if (boss) {
        // A sure one, unless they've run out and can trump it.
        var v = s == _spades ? 6.0 + len : 8.0 + Bits.count(theirs) - 2;
        if (s != _spades && theirs == 0) v = out[_spades] & ~hands[at + _spades] == 0 ? 20 : 1;
        if (v > most) {
          most = v;
          best = s * 13 + top;
        }
      }
      final v = (s == _spades ? -4.0 : 0.0) + len * 0.4 + rng.nextDouble() * 2;
      if (v > most) {
        most = v;
        best = s * 13 + low;
      }
    }
    return best;
  }
}
