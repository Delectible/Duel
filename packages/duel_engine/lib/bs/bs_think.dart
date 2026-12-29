import 'dart:math';
import 'dart:typed_data';

import '../cards.dart';
import '../study.dart';
import '../thought.dart';
import 'bs.dart';
import 'bs_bot.dart';
import 'bs_study.dart';

/// Extra Hard's BS: deals out the cards it can't place in every way they
/// could be, and plays each call or each play it could make on for a few
/// rounds, everyone lying and calling the way good players do.
abstract final class BsThink {
  static int budget = 1500;

  /// Call the last play, when it's a lie with chance [odds]?
  /// ([study]: what's known of how seat [studied] calls, from before.)
  static Thought<bool> call(
    BsGame g,
    int me,
    Random rng,
    BsMemory memory,
    double odds, {
    StudyNotes? study,
    int studied = 0,
  }) {
    if (odds >= 1 || g.hands[g.last!.player].isEmpty) return Settled(true);
    return Playouts<BsSim, bool>(
      moves: const [false, true],
      budget: budget,
      deal: () => BsSim.guess(g, me, memory, rng, lie: rng.nextDouble() < odds)..know(study, studied),
      play: (world, yes) => (world.copy()..answered(me, yes)).finish(me),
    );
  }

  /// Which cards to put down, of a few [plays] worth trying.
  static Thought<List<PlayingCard>> play(
    BsGame g,
    int me,
    Random rng,
    BsMemory memory,
    List<List<PlayingCard>> plays, {
    StudyNotes? study,
    int studied = 0,
  }) {
    if (plays.length == 1) return Settled(plays.single);
    return Playouts<BsSim, List<PlayingCard>>(
      moves: plays,
      budget: budget,
      deal: () => BsSim.guess(g, me, memory, rng)..know(study, studied),
      play: (world, m) => (world.copy()..put(me, [for (final c in m) BsSim.at(c.rank)])).finish(me),
    );
  }
}

/// A bare game of BS: how many of each rank everyone holds (0 the Ace, 12
/// the King).
class BsSim {
  BsSim._(this.n, this.rng, this.held, this.size, this.pile, this.gone);

  static int at(int rank) => rank == 14 ? 0 : rank - 1;

  factory BsSim.guess(BsGame g, int me, BsMemory memory, Random rng, {bool? lie}) {
    final n = g.players;
    final sim = BsSim._(n, rng, Int32List(n * 13), Int32List(n), Int32List(13), Uint8List(13))
      ..rank = at(g.rank)
      ..turn = g.turn;
    final left = List.filled(13, 4);
    for (final r in g.booked) {
      sim.gone[at(r)] = 1;
      left[at(r)] = 0;
    }
    for (final c in g.hands[me]) {
      if (c == null) continue;
      sim.held[me * 13 + at(c.rank)]++;
      left[at(c.rank)]--;
    }
    for (var p = 0; p < n; p++) {
      sim.size[p] = g.hands[p].length;
      if (p == me) continue;
      for (final c in memory.known[p]) {
        final r = at(c.rank);
        if (left[r] <= 0) continue;
        sim.held[p * 13 + r]++;
        left[r]--;
      }
    }
    // The pile: what we know is in it, then what they said, if they meant
    // it, or anything.
    var loose = 0;
    final last = g.phase == BsPhase.answer ? g.pile.length - 1 : -1;
    for (final (i, play) in g.pile.indexed) {
      final sure = i < memory.pile.length ? memory.pile[i] : const <PlayingCard>[];
      for (final c in sure) {
        final r = at(c.rank);
        sim.pile[r]++;
        if (left[r] > 0) left[r]--;
      }
      sim.piled += play.count;
      final more = play.count - sure.length, r = at(play.rank);
      if (i == last) {
        sim
          ..by = play.player
          ..claim = play.count;
      }
      if (more <= 0) {
        if (i == last) sim.lied = sure.any((c) => c.rank != play.rank);
        continue;
      }
      final honest = i == last && lie != null ? !lie : left[r] >= more && rng.nextDouble() > 0.45;
      if (honest && left[r] >= more) {
        left[r] -= more;
        sim.pile[r] += more;
      } else {
        loose += more;
        if (i == last) {
          sim.lied = true;
          sim._notThis = r;
        }
      }
    }
    final pool = [
      for (var r = 0; r < 13; r++)
        for (var k = 0; k < left[r]; k++) r,
    ]..shuffle(rng);
    for (; loose > 0 && pool.isNotEmpty; loose--) {
      var i = pool.length - 1;
      while (i > 0 && pool[i] == sim._notThis) {
        i--;
      }
      sim.pile[pool.removeAt(i)]++;
    }
    for (var p = 0; p < n; p++) {
      if (p == me) continue;
      var have = 0;
      for (var r = 0; r < 13; r++) {
        have += sim.held[p * 13 + r];
      }
      for (var k = sim.size[p] - have; k > 0 && pool.isNotEmpty; k--) {
        var i = pool.length - 1;
        while (i > 0 && sim.held[p * 13 + pool[i]] >= 3) {
          i--;
        }
        sim.held[p * 13 + pool.removeAt(i)]++;
      }
    }
    return sim;
  }

  BsSim copy() =>
      BsSim._(
          n,
          rng,
          Int32List.fromList(held),
          Int32List.fromList(size),
          Int32List.fromList(pile),
          Uint8List.fromList(gone),
        )
        ..rank = rank
        ..turn = turn
        ..piled = piled
        ..by = by
        ..claim = claim
        ..lied = lied
        .._studied = _studied
        .._eager = _eager;

  final int n;
  final Random rng;
  final Int32List held, size, pile;
  final Uint8List gone;
  int rank = 0, turn = 0, piled = 0, by = 0, claim = 0, winner = -1;
  bool lied = false;
  int _notThis = -1;

  /// A player whose calling is known: how much more often than anyone they
  /// call 1, 2, 3, 4 cards, or a play that would win (0).
  int _studied = -1;
  List<double>? _eager;

  void know(StudyNotes? study, int player) {
    if (study == null) return;
    _studied = player;
    _eager = _lean[study] ??= [
      for (var c = 0; c <= 4; c++) BsStudy.eager(study, count: max(1, c), won: c == 0),
    ];
  }

  static final _lean = Expando<List<double>>();

  void _next() {
    rank = rank == 12 ? 0 : rank + 1;
    turn = turn + 1 == n ? 0 : turn + 1;
  }

  /// [p] puts down [cards] (ranks), without an answer yet.
  void put(int p, List<int> cards) {
    lied = false;
    for (final r in cards) {
      held[p * 13 + r]--;
      pile[r]++;
      if (r != rank) lied = true;
    }
    size[p] -= cards.length;
    piled += cards.length;
    by = p;
    claim = cards.length;
    answered(-1, false);
  }

  /// Everyone answers the last play ([me]'s answer is [yes]).
  void answered(int me, bool yes) {
    for (var i = 1; i < n; i++) {
      final q = (by + i) % n;
      if (q == me ? yes : _calls(q)) {
        final taker = lied ? by : q;
        for (var r = 0; r < 13; r++) {
          held[taker * 13 + r] += pile[r];
          pile[r] = 0;
          if (held[taker * 13 + r] >= 4) {
            size[taker] -= held[taker * 13 + r];
            held[taker * 13 + r] = 0;
            gone[r] = 1;
          }
        }
        size[taker] += piled;
        piled = 0;
        if (size[taker] <= 0) winner = taker;
        break;
      }
    }
    if (winner < 0 && size[by] <= 0) winner = by;
    _next();
  }

  static const _lies = [1.0, 0.7, 0.1, 0.01, 0.003];
  static final _logs = Float64List.fromList([for (var i = 0; i < 120; i++) log(1 + i)]);

  bool _calls(int q) {
    if (q != _studied) return _would(q);
    final won = size[by] <= 0, k = _eager![won ? 0 : claim];
    if (k <= 1) return rng.nextDouble() < k && _would(q);
    return _would(q) || rng.nextDouble() < (k - 1) * BsStudy.calls(claim, n);
  }

  bool _would(int q) {
    final out = 4 - held[q * 13 + rank];
    if (claim > out) return true;
    if (size[by] <= 0) return true;
    var pool = 52 - size[q];
    for (var r = 0; r < 13; r++) {
      if (gone[r] != 0) pool -= 4;
    }
    final x = (size[by] + claim) * out / max(1, pool);
    // Honest, an honest play with one card too many, or all made up.
    var honest = 1.0, padded = 0.0;
    for (var k = 1; k <= claim; k++) {
      if (k == claim && k > 1) padded = honest * 0.06;
      honest *= x / k;
    }
    final lie = _lies[claim] + padded;
    final odds = lie / (lie + honest) + (rng.nextDouble() - 0.5) * 0.12;
    final gain = _logs[size[by] + piled] - _logs[size[by]], loss = _logs[size[q] + piled] - _logs[size[q]];
    return odds * gain > (1 - odds) * loss * 1.5;
  }

  /// Which card to lose: the one it's longest until [p] can play.
  int _junk(int p) {
    var best = -1, most = -1 << 20;
    for (var r = 0; r < 13; r++) {
      final k = held[p * 13 + r];
      if (k == 0 || r == rank) continue;
      var at = rank, turns = 0;
      while (at != r && turns < 13) {
        at = (at + n) % 13;
        turns++;
      }
      final v = turns * 10 - 4 * k;
      if (v > most) {
        most = v;
        best = r;
      }
    }
    return best;
  }

  double finish(int me) {
    for (var t = 0; t < 14 * n && winner < 0; t++) {
      final p = turn;
      if (gone[rank] != 0) {
        final j = _junk(p);
        if (j < 0) break;
        held[p * 13 + j]--;
        if (--size[p] == 0) winner = p;
        _next();
        continue;
      }
      final real = held[p * 13 + rank];
      if (real > 0) {
        put(p, List.filled(real, rank));
      } else {
        final j = _junk(p);
        if (j < 0) break;
        put(p, [j]);
      }
    }
    if (winner >= 0) return winner == me ? 1 : 0;
    var sum = 0.0;
    double w(int p) => 1 / ((size[p] + 2) * sqrt(size[p] + 2));
    for (var p = 0; p < n; p++) {
      sum += w(p);
    }
    return w(me) / sum;
  }
}
