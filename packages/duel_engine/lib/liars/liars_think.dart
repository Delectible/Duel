import 'dart:math';
import 'dart:typed_data';

import '../study.dart';
import '../thought.dart';
import 'liars.dart';
import 'liars_bot.dart';
import 'liars_study.dart';

/// Extra Hard's Liar's Dice: rolls the cups it can't see again and again,
/// the way the bids make them likely, and plays the round out from every
/// bid or call it could make, everyone answering sensibly.
abstract final class LiarsThink {
  static int budget = 3000;

  /// ([study]: what's known of how seat [studied] plays, from before.)
  static Thought<LiarsMove> think(
    LiarsGame g,
    int me,
    Random rng,
    LiarsReads reads, {
    StudyNotes? study,
    int studied = 0,
  }) {
    final moves = <LiarsMove>[
      if (g.canCall) LiarsMove.call(LiarsCall.liar),
      if (g.canCall && g.rules.spotOn) LiarsMove.call(LiarsCall.spotOn),
    ];
    for (var face = g.rules.lowFace; face <= 6; face++) {
      final low = g.lowest(face);
      if (low == null) continue;
      // Opening low tells little; from the usual count up says something.
      final usual = g.bid == null ? max(1, (g.totalDice * g.faceChance(face)).floor() - 1) : low.count;
      for (var k = 0; k < 3; k++) {
        final b = LiarsBid(max(low.count, usual) + k, face);
        if (g.beats(b)) moves.add(LiarsMove.raise(b));
      }
    }
    if (moves.length == 1) return Settled(moves.single);
    final known = study == null || studied == me || !g.isIn(studied) ? null : LiarsKnown(g, study, studied);
    return Playouts<LiarsSim, LiarsMove>(
      moves: moves,
      budget: budget,
      deal: () => LiarsSim.guess(g, me, reads, rng, known),
      play: (world, m) => world.play(me, m),
    );
  }
}

/// A studied player in this round: how much each face they've bid says
/// about their cup, and how readily they call.
class LiarsKnown {
  LiarsKnown(LiarsGame g, StudyNotes n, this.player)
    : eager = pow(LiarsStudy.eager(n), 0.7).toDouble(),
      holds = [
        for (var f = 0; f <= 6; f++)
          () {
            final last = g.bids.lastWhere((b) => b.$1 == player && b.$2.face == f, orElse: () => _none);
            return identical(last, _none)
                ? 1.0
                : LiarsStudy.holds(n, LiarsStudy.height(last.$2, g.totalDice, g.faceChance(f)));
          }(),
      ];

  static const _none = (-1, LiarsBid(0, 0));

  final int player;
  final double eager;
  final List<double> holds;
}

/// A round of Liar's Dice for playing out.
class LiarsSim {
  LiarsSim._(LiarsGame g, this.me, this.rng, this.known)
    : n = g.players,
      wild = g.rules.onesWild,
      most = g.rules.dice,
      total = g.totalDice,
      counts = Int32List.fromList(g.counts),
      cups = Int32List(g.players * 7),
      hints = Float64List(7),
      _startHints = Float64List(7) {
    count0 = g.bid?.count ?? 0;
    face0 = g.bid?.face ?? 0;
    bidder0 = g.bidder ?? -1;
    turn0 = g.turn;
    for (final (p, b) in g.bids) {
      _startHints[b.face] += _says(counts[p]) * (p == known?.player ? known!.holds[b.face] : 1);
    }
  }

  factory LiarsSim.guess(LiarsGame g, int me, LiarsReads reads, Random rng, [LiarsKnown? known]) {
    final sim = LiarsSim._(g, me, rng, known);
    for (final d in g.dice[me]) {
      sim.cups[me * 7 + d]++;
    }
    for (var q = 0; q < g.players; q++) {
      if (q == me || !g.isIn(q)) continue;
      final k = g.counts[q];
      final holds = q == known?.player ? known!.holds : null;
      final times = List.filled(7, 0);
      for (final (p, b) in g.bids) {
        if (p == q) times[b.face]++;
      }
      for (var i = 0; i < k; i++) {
        var d = 0;
        for (var f = 1; f <= 6; f++) {
          if (times[f] == 0) continue;
          final base = g.faceChance(f);
          final extra = times[f] == 1 ? 0.35 + 0.09 * k : 0.45 + 0.17 * k;
          final say = extra * (holds == null ? 1 : holds[f]);
          final hint = (say * reads.trust(q) / 0.75 / (k * (1 - base))).clamp(0.0, 0.85);
          if (say < 0) {
            // They tend not to have it.
            if (rng.nextDouble() < min(0.95, -say / (k * base))) {
              do {
                d = 1 + rng.nextInt(6);
              } while (d == f || (sim.wild && d == 1));
              break;
            }
          } else if (rng.nextDouble() < hint) {
            d = sim.wild && f != 1 && rng.nextBool() ? 1 : f;
            break;
          }
        }
        if (d == 0) d = 1 + rng.nextInt(6);
        sim.cups[q * 7 + d]++;
      }
    }
    return sim;
  }

  final LiarsKnown? known;
  final int me, n, most, total;
  final bool wild;
  final Random rng;
  final Int32List counts, cups;
  final Float64List hints, _startHints;
  late final int count0, face0, bidder0, turn0;

  static double _says(int dice) => (0.35 + 0.09 * dice) * 0.8;

  int _mine(int p, int f) => cups[p * 7 + f] + (wild && f != 1 ? cups[p * 7 + 1] : 0);

  int _found(int f) {
    var c = 0;
    for (var p = 0; p < n; p++) {
      c += _mine(p, f);
    }
    return c;
  }

  int _next(int p) {
    do {
      p = p + 1 == n ? 0 : p + 1;
    } while (counts[p] == 0);
    return p;
  }

  /// Chance of at least [need] among [unseen] dice (third: 1 in 3 each,
  /// else 1 in 6), in between for a need in between.
  static double _tail(bool third, int unseen, double need) {
    if (need <= 0) return 1;
    final lo = need.floor();
    final t = third ? _thirds : _sixths;
    double at(int k) => k > unseen ? 0 : t[unseen][k];
    return at(lo) + (at(lo + 1) - at(lo)) * (need - lo);
  }

  static List<Float64List> _table(double p) => [
    for (var u = 0; u <= 48; u++)
      Float64List.fromList([for (var k = 0; k <= u; k++) LiarsGame.atLeast(k, u, p)]),
  ];
  static final _thirds = _table(1 / 3), _sixths = _table(1 / 6);

  /// How the game stands for [me] with one die lost or gained.
  double _worth(int loser, int gainer) {
    double w(int p) {
      final c = counts[p] - (p == loser ? 1 : 0) + (p == gainer ? 1 : 0);
      return c <= 0 ? 0 : _strength[c];
    }

    var sum = 0.0;
    for (var p = 0; p < n; p++) {
      sum += w(p);
    }
    return w(me) / sum;
  }

  static final _strength = [for (var c = 0; c <= 8; c++) pow(c, 1.35).toDouble()];

  double play(int p, LiarsMove first) {
    var count = count0, face = face0, bidder = bidder0;
    if (first.call == LiarsCall.liar) return _worth(_found(face) >= count ? p : bidder, -1);
    if (first.call == LiarsCall.spotOn) {
      return _found(face) == count ? _worth(-1, counts[p] < most ? p : -1) : _worth(p, -1);
    }
    hints.setAll(0, _startHints);
    count = first.bid!.count;
    face = first.bid!.face;
    bidder = p;
    hints[face] += _says(counts[p]);
    var q = _next(p);
    for (;;) {
      final unseen = total - counts[q];
      double odds(int c, int f) => _tail(wild && f != 1, unseen, c - _mine(q, f) - hints[f] * 0.75);
      final stands = odds(count, face) + (rng.nextDouble() - 0.5) * 0.1;
      var best = -1.0, bc = 0, bf = 0;
      for (var f = wild ? 2 : 1; f <= 6; f++) {
        final low = f > face ? count : count + 1;
        if (low > total) continue;
        final o = odds(low, f) + 0.02 * _mine(q, f) + (rng.nextDouble() - 0.5) * 0.12;
        if (o > best) {
          best = o;
          bc = low;
          bf = f;
        }
      }
      final bar = (1.05 - best).clamp(0.2, 0.55) * (q == known?.player ? known!.eager : 1);
      if (best < 0 || stands < bar) {
        return _worth(_found(face) >= count ? q : bidder, -1);
      }
      count = bc;
      face = bf;
      bidder = q;
      hints[face] += _says(counts[q]);
      q = _next(q);
    }
  }
}
