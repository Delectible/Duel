import 'dart:math';
import 'dart:typed_data';

import '../thought.dart';
import 'fish_bot.dart';
import 'go_fish.dart';

/// Extra Hard's Go Fish: forgets nothing anyone showed, deals out the rest
/// in every way it could be, and plays each ask it could make on to the
/// last book.
abstract final class FishThink {
  static int budget = 1500;

  static Thought<(int, int)> think(GoFish g, int me, Random rng) {
    final ranks = g.askable(me).toList(), targets = g.targets(me);
    final reads = FishReads(g, me, window: 1 << 30);
    final moves = [
      for (final t in targets)
        for (final r in ranks) (t, r),
    ];
    if (moves.length == 1) return Settled(moves.single);
    // The ones worth the thought: the likeliest catches.
    if (moves.length > 14) {
      final odds = {for (final m in moves) m: reads.chance(m.$1, m.$2) * (1 + 0.25 * g.count(me, m.$2))};
      moves.sort((a, b) => odds[b]!.compareTo(odds[a]!));
      moves.removeRange(14, moves.length);
    }
    return Playouts<FishSim, (int, int)>(
      moves: moves,
      budget: budget,
      deal: () => FishSim.guess(g, me, reads, rng),
      play: (world, m) => (world.copy()..ask(me, m.$1, m.$2 - 2)).finish(me),
    );
  }
}

/// A bare game of Go Fish: how many of each rank everyone holds, and what
/// the table knows about it.
class FishSim {
  FishSim._(
    this.players,
    this.rng,
    this.held,
    this.known,
    this.lacks,
    this.size,
    this.books,
    this.pond,
    this.turn,
  );

  factory FishSim.guess(GoFish g, int me, FishReads reads, Random rng) {
    final n = g.players;
    final sim = FishSim._(
      n,
      rng,
      Int8List(n * 13),
      Int8List(n * 13),
      Uint8List(n * 13),
      Int32List(n),
      Int32List(n),
      [],
      me,
    );
    final left = List.filled(13, 4);
    for (var p = 0; p < n; p++) {
      sim.size[p] = g.hands[p].length;
      sim.books[p] = g.books[p].length;
      for (final b in g.books[p]) {
        left[b - 2] = 0;
      }
    }
    for (var r = 0; r < 13; r++) {
      final c = g.count(me, r + 2);
      sim.held[me * 13 + r] = c;
      sim.known[me * 13 + r] = reads.shown(r + 2) ? min(1, c) : 0;
      left[r] -= c;
      for (var p = 0; p < n; p++) {
        if (p == me) continue;
        final k = min(reads.known(p, r + 2), max(0, left[r]));
        sim.held[p * 13 + r] = sim.known[p * 13 + r] = k;
        left[r] -= k;
        if (reads.lacks(p, r + 2)) sim.lacks[p * 13 + r] = 1;
      }
    }
    final pool = [
      for (var r = 0; r < 13; r++)
        for (var k = 0; k < left[r]; k++) r,
    ]..shuffle(rng);
    for (var k = 1; k < n; k++) {
      final p = (me + k) % n;
      var have = 0;
      for (var r = 0; r < 13; r++) {
        have += sim.held[p * 13 + r];
      }
      // Their oldest card first: it can't be anything they've since said
      // they hadn't got.
      for (var slot = sim.size[p] - have; slot > 0 && pool.isNotEmpty; slot--) {
        var at = pool.length - 1;
        while (at >= 0) {
          final r = pool[at], since = reads.since(p, r + 2);
          if ((since < 0 || slot <= since) && sim.held[p * 13 + r] < 3) break;
          at--;
        }
        if (at < 0) at = pool.length - 1;
        sim.held[p * 13 + pool.removeAt(at)]++;
      }
    }
    sim.pond.addAll(pool);
    return sim;
  }

  FishSim copy() => FishSim._(
    players,
    rng,
    Int8List.fromList(held),
    Int8List.fromList(known),
    Uint8List.fromList(lacks),
    Int32List.fromList(size),
    Int32List.fromList(books),
    [...pond],
    turn,
  );

  final int players;
  final Random rng;
  final Int8List held, known;
  final Uint8List lacks;
  final Int32List size, books;
  final List<int> pond;
  int turn;

  void _book(int p, int r) {
    if (held[p * 13 + r] < 4) return;
    held[p * 13 + r] = 0;
    for (var q = 0; q < players; q++) {
      known[q * 13 + r] = 0;
    }
    size[p] -= 4;
    books[p]++;
  }

  /// [p] asks [t] for [r], and fishes if there's none.
  void ask(int p, int t, int r) {
    final a = p * 13 + r, b = t * 13 + r;
    final got = held[b];
    known[a] = max(known[a], 1) + got;
    lacks[a] = 0;
    known[b] = 0;
    lacks[b] = 1;
    if (got > 0) {
      held[b] = 0;
      size[t] -= got;
      held[a] += got;
      size[p] += got;
      _book(p, r);
      turn = p;
      return;
    }
    turn = p + 1 == players ? 0 : p + 1;
    if (pond.isEmpty) return;
    final c = pond.removeLast();
    held[p * 13 + c]++;
    size[p]++;
    if (c == r) {
      known[a]++;
      turn = p;
    } else {
      for (var x = p * 13; x < p * 13 + 13; x++) {
        lacks[x] = 0;
      }
    }
    _book(p, c);
  }

  /// Plays on, everyone minding what's been shown; what it's worth to [me].
  double finish(int me) {
    var idle = 0;
    for (var guard = 0; guard < 400; guard++) {
      final p = turn;
      if (size[p] == 0 && pond.isNotEmpty) {
        held[p * 13 + pond.removeLast()]++;
        size[p]++;
      }
      var others = false;
      for (var q = 0; q < players; q++) {
        if (q != p && size[q] > 0) others = true;
      }
      if (size[p] == 0 || !others) {
        turn = p + 1 == players ? 0 : p + 1;
        if (++idle > players) break;
        continue;
      }
      idle = 0;
      var best = -1.0, bt = -1, br = 0;
      for (var r = 0; r < 13; r++) {
        final mine = held[p * 13 + r];
        if (mine == 0) continue;
        for (var t = 0; t < players; t++) {
          if (t == p || size[t] == 0) continue;
          final k = known[t * 13 + r];
          final v = k > 0
              ? 20.0 + mine + k
              : (lacks[t * 13 + r] != 0 ? 0.0 : 3 + mine * 0.6 + (known[p * 13 + r] > 0 ? 0.6 : 0)) +
                    rng.nextDouble() * 2;
          if (v > best) {
            best = v;
            bt = t;
            br = r;
          }
        }
      }
      ask(p, bt, br);
    }
    var top = 0, n = 0, second = 0;
    for (var p = 0; p < players; p++) {
      if (books[p] > top) {
        top = books[p];
        n = 1;
      } else if (books[p] == top) {
        n++;
      }
      if (p != me) second = max(second, books[p]);
    }
    return (books[me] == top ? 1 / n : 0) + 0.03 * (books[me] - second);
  }
}
