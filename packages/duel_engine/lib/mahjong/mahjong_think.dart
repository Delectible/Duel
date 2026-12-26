import 'dart:math';
import 'dart:typed_data';

import 'mahjong.dart';

/// Extra Hard's Mahjong: draws the tiles still out there in its head, over
/// and over, and sees how soon each way of filling in the card would be
/// done, jokers, calls and all. A hand's worth is how soon the first of
/// them comes in; a tile's, how much later that is without it.
class MjOutlook {
  /// [lines]: the ways worth looking at. [theirs]: how many tiles the others
  /// throw for each one drawn (three when all goes well).
  MjOutlook(this.lines, List<int> unseen, Random rng, {this.samples = 60, int turns = 24}) {
    final bag = <int>[
      for (var k = 0; k < mjKinds; k++)
        for (var n = 0; n < unseen[k]; n++) k,
    ];
    for (var s = 0; s < samples; s++) {
      // Only as many as there are turns, dealt off the top.
      final mine = [for (var k = 0; k < mjKinds; k++) <int>[]];
      final thrown = [for (var k = 0; k < mjKinds; k++) <int>[]];
      var left = bag.length;
      int next() {
        final j = rng.nextInt(left);
        final t = bag[j];
        bag[j] = bag[--left];
        return bag[left] = t;
      }

      for (var t = 1; t <= turns && left > 4; t++) {
        // The others throw what they can't use: half the time not what
        // we'd like.
        for (var o = 0; o < 3; o++) {
          final k = next();
          if (k != mjJoker && rng.nextDouble() < throws) thrown[k].add(t);
        }
        mine[next()].add(t);
      }
      _mine.add(mine);
      _thrown.add(thrown);
    }
  }

  final List<CardInstance> lines;
  final int samples;
  final List<List<List<int>>> _mine = [], _thrown = [];

  static double throws = 0.55, pace = 0.87;

  static const _never = 40;
  static final _soon = Float64List.fromList([
    for (var t = 0; t <= _never; t++) t == _never ? 0 : pow(pace, t).toDouble(),
  ]);

  final _slots = Int32List(16);

  /// When [i] would be done in sample [s], holding [counts].
  int _done(CardInstance i, int s, List<int> counts, List<Exposure> exposed) {
    final mine = _mine[s], thrown = _thrown[s];
    var single = 0, n = 0;
    for (final x in i.needs) {
      if (exposed.isNotEmpty && exposed.any((e) => e.kind == x.kind)) continue;
      final missing = x.count - counts[x.kind];
      if (missing <= 0) continue;
      final own = mine[x.kind];
      if (!x.group) {
        if (own.length < missing) return _never;
        if (own[missing - 1] > single) single = own[missing - 1];
        continue;
      }
      for (var m = 0; m < missing; m++) {
        var at = m < own.length ? own[m] : _never;
        if (m == missing - 1 && !i.line.concealed) {
          // The last of a group can be called.
          final from = m == 0 ? 0 : (m - 1 < own.length ? own[m - 1] : _never);
          for (final t in thrown[x.kind]) {
            if (t >= from) {
              if (t < at) at = t;
              break;
            }
          }
        }
        // Kept latest first.
        var j = n++;
        while (j > 0 && _slots[j - 1] < at) {
          _slots[j] = _slots[j - 1];
          j--;
        }
        _slots[j] = at;
      }
    }
    // Jokers for the ones that would come last.
    final held = counts[mjJoker], jokers = mine[mjJoker];
    var best = _never;
    for (var k = 0; k <= n; k++) {
      final joker = k <= held ? 0 : (k - held - 1 < jokers.length ? jokers[k - held - 1] : _never);
      final t = max(joker, k < n ? _slots[k] : 0);
      if (t < best) best = t;
      if (joker >= best) break;
    }
    return max(best, single);
  }

  /// How much it counts on being able to change its mind (1: it always
  /// ends up on whichever line came in first, 0: it picks one and stays).
  static double nimble = 0.3;

  double _sum(Float64List best, Float64List line, int at) {
    var top = 0.0;
    for (var l = 0; l < lines.length; l++) {
      if (line[l * mjKinds + at] > top) top = line[l * mjKinds + at];
    }
    return (nimble * best[at] + (1 - nimble) * top) / samples;
  }

  /// How good [counts] is to have (0 .. 1).
  double worth(List<int> counts, List<Exposure> exposed) {
    final best = Float64List(mjKinds), line = Float64List(lines.length * mjKinds);
    for (var s = 0; s < samples; s++) {
      var soonest = _never;
      for (final (l, i) in lines.indexed) {
        final t = _done(i, s, counts, exposed);
        line[l * mjKinds] += _soon[t];
        if (t < soonest) soonest = t;
      }
      best[0] += _soon[soonest];
    }
    return _sum(best, line, 0);
  }

  /// The same without one tile of each kind held (by kind).
  Map<int, double> without(List<int> counts, List<Exposure> exposed) {
    final kinds = [
      for (var k = 0; k < mjKinds; k++)
        if (counts[k] > 0) k,
    ];
    final total = Float64List(mjKinds), line = Float64List(lines.length * mjKinds);
    final best = Int32List(mjKinds);
    // (A line only minds losing a tile it needs.)
    final minds = Uint8List(lines.length * mjKinds);
    for (final (l, i) in lines.indexed) {
      for (final k in kinds) {
        if (k == mjJoker || (counts[k] <= i.needOf(k) && !exposed.any((e) => e.kind == k))) {
          minds[l * mjKinds + k] = 1;
        }
      }
    }
    for (var s = 0; s < samples; s++) {
      best.fillRange(0, mjKinds, _never);
      for (final (l, i) in lines.indexed) {
        final t = _done(i, s, counts, exposed);
        if (t >= _never) continue;
        for (final k in kinds) {
          var u = t;
          if (minds[l * mjKinds + k] != 0) {
            counts[k]--;
            u = _done(i, s, counts, exposed);
            counts[k]++;
          }
          line[l * mjKinds + k] += _soon[u];
          if (u < best[k]) best[k] = u;
        }
      }
      for (final k in kinds) {
        total[k] += _soon[best[k]];
      }
    }
    return {for (final k in kinds) k: _sum(total, line, k)};
  }
}
