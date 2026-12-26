import 'dart:math';
import 'dart:typed_data';

import 'farkle.dart';

/// Extra Hard's Farkle: works the turn out exactly. For every total and
/// number of dice it knows whether banking or rolling on wins the game
/// more often, given how far everyone has to go, and it keeps the dice
/// that leave it best off.
class FarkleTable {
  /// Points count in fifties.
  static const _unit = 50;

  /// Every way [k] dice can fall that scores: how often, and for each
  /// number of dice worth keeping, the most they score.
  static final List<List<(double, List<(int, int)>)>> _rolls = [
    for (var k = 0; k <= 6; k++) k == 0 ? const [] : _fall(k),
  ];

  static List<(double, List<(int, int)>)> _fall(int k) {
    final same = <String, (int, List<(int, int)>)>{};
    void go(List<int> dice, int from) {
      if (dice.length == k) {
        var ways = 1;
        for (var i = 2; i <= k; i++) {
          ways *= i;
        }
        for (var f = 1; f <= 6; f++) {
          final c = dice.where((d) => d == f).length;
          for (var i = 2; i <= c; i++) {
            ways ~/= i;
          }
        }
        final keeps = [
          for (final (i, s) in best(dice).indexed)
            if (s > 0) (s ~/ _unit, i),
        ];
        final key = '$keeps';
        same[key] = ((same[key]?.$1 ?? 0) + ways, keeps);
        return;
      }
      for (var d = from; d <= 6; d++) {
        go([...dice, d], d);
      }
    }

    go([], 1);
    final all = pow(6, k);
    return [
      for (final (ways, keeps) in same.values)
        if (keeps.isNotEmpty) (ways / all, keeps),
    ];
  }

  /// The most each number of [dice] kept can score (0: not possible).
  static List<int> best(List<int> dice, [List<List<int>>? which]) {
    final n = dice.length;
    final out = List.filled(n + 1, 0);
    for (var mask = 1; mask < 1 << n; mask++) {
      final idx = [
        for (var i = 0; i < n; i++)
          if (mask & (1 << i) != 0) i,
      ];
      final s = farkleScore([for (final i in idx) dice[i]]);
      if (s != null && s > out[idx.length]) {
        out[idx.length] = s;
        which?[idx.length] = idx;
      }
    }
    return out;
  }

  /// The chance to bring in at least so many more (fifties) with so many
  /// dice, never stopping short: [_chase][need * 7 + dice].
  static Float64List _chase = Float64List(0);

  static double chase(int points, int dice) {
    final need = (points / _unit).ceil();
    if (need <= 0) return 1;
    if (need * 7 + 7 > _chase.length) {
      final size = need < 321 ? 321 : need + 400;
      final t = Float64List(size * 7);
      t.fillRange(0, 7, 1);
      for (var m = 1; m < size; m++) {
        for (var k = 1; k <= 6; k++) {
          var v = 0.0;
          for (final (p, keeps) in _rolls[k]) {
            var b = 0.0;
            for (final (s, used) in keeps) {
              final x = s >= m ? 1.0 : t[(m - s) * 7 + (used == k ? 6 : k - used)];
              if (x > b) b = x;
            }
            v += p * b;
          }
          t[m * 7 + k] = v;
        }
      }
      _chase = t;
    }
    return _chase[need * 7 + dice];
  }

  /// What a good turn brings in, by the hundred, in thousandths (measured
  /// over 60,000 turns).
  static const _turn = [
    175,
    0,
    0,
    146,
    211,
    97,
    66,
    54,
    28,
    5,
    46,
    69,
    10,
    3,
    4,
    3,
    6,
    21,
    12,
    5,
    7,
    4,
    4,
    2,
    1,
    3,
    5,
    2,
    1,
    0, //
    1, 1, 1, 1, 0, 1, 1, 0, 0, 0, 2,
  ];

  /// The chance to win for whoever's about to roll, needing x hundred with
  /// the other needing y: [_race][x * _side + y].
  static const _side = 101;
  static final Float64List _race = () {
    final t = Float64List(_side * _side);
    final sum = _turn.reduce((a, b) => a + b);
    // What the turn comes to but for a Farkle (which leaves it to them).
    double rest(int x, int y) {
      var v = 0.0;
      for (var s = 1; s < _turn.length; s++) {
        if (_turn[s] == 0) continue;
        v += _turn[s] / sum * (s < x ? 1 - t[y * _side + x - s] : 1 - chase((y + s - x) * 100 + 50, 6));
      }
      return v;
    }

    const f = 0.175;
    for (var both = 2; both < 2 * _side; both++) {
      for (var x = max(1, both - _side + 1); x <= both ~/ 2; x++) {
        final y = both - x;
        // a = f (1 - b) + A, b = f (1 - a) + B.
        final a0 = rest(x, y), b0 = rest(y, x);
        final a = (f + a0 - f * (f + b0)) / (1 - f * f);
        t[x * _side + y] = a;
        t[y * _side + x] = f * (1 - a) + b0;
      }
    }
    return t;
  }();

  static double race(int needs, int other) {
    double at(int x, int y) => _race[x.clamp(1, _side - 1) * _side + y.clamp(1, _side - 1)];
    final y = (other / 100).ceil();
    final lo = needs ~/ 100;
    final part = (needs - lo * 100) / 100;
    return at(lo, y) * (1 - part) + at(lo + 1, y) * part;
  }

  FarkleTable(FarkleGame g, this.me) : _g = g, _from = g.turnPoints ~/ _unit {
    _bank = [for (var i = 0; i <= _span; i++) _banks((_from + i) * _unit)];
    _lost = _banks(0, farkle: true);
    for (var i = _span; i >= 0; i--) {
      for (var k = 1; k <= 6; k++) {
        _on[i * 7 + k] = _rolling(i, k);
      }
    }
  }

  /// How many fifties more it looks into (past that it banks).
  static const _span = 70;

  final FarkleGame _g;
  final int me, _from;
  late final List<double> _bank;
  late final double _lost;

  /// Rolling on with so many more points and dice.
  final Float64List _on = Float64List((_span + 1) * 7);

  double _rolling(int i, int k) {
    var v = 0.0, sure = 0.0;
    for (final (p, keeps) in _rolls[k]) {
      var b = 0.0;
      for (final (s, used) in keeps) {
        final x = _after(i + s, used == k ? 6 : k - used);
        if (x > b) b = x;
      }
      v += p * b;
      sure += p;
    }
    return v + (1 - sure) * _lost;
  }

  double _after(int i, int k) => i > _span ? _banks((_from + i) * _unit) : max(_bank[i], _on[i * 7 + k]);

  /// The chance to win stopping with [points] this turn.
  double _banks(int points, {bool farkle = false}) {
    final g = _g, mine = g.scores[me] + points;
    if (!farkle && g.scores[me] == 0 && points < g.entry) return -1;
    var w = 1.0;
    if (g.closer != null || mine >= g.target) {
      for (var p = 0; p < g.players; p++) {
        if (p == me) continue;
        final again = g.closer == null || g.lastTurns.contains(p);
        final lead = mine - g.scores[p];
        w *= lead < 0 ? 0 : (lead == 0 ? 0.5 : 1) * (again ? 1 - chase(lead + _unit, 6) : 1);
      }
      return w;
    }
    for (var p = 0; p < g.players; p++) {
      if (p != me) w *= 1 - race(g.target - g.scores[p], g.target - mine);
    }
    return w;
  }

  /// Which dice to keep, and whether to roll on.
  (List<int>, bool) choose(List<int> rolled) {
    final which = List.generate(rolled.length + 1, (_) => <int>[]);
    final scores = best(rolled, which);
    var top = -2.0;
    var pick = (<int>[], false);
    for (var used = rolled.length; used >= 1; used--) {
      if (scores[used] == 0) continue;
      final i = scores[used] ~/ _unit, k = used == rolled.length ? 6 : rolled.length - used;
      final stop = i > _span ? 1.0 : _bank[i], on = i > _span ? 0.0 : _on[i * 7 + k];
      if (max(stop, on) > top + 1e-9) {
        top = max(stop, on);
        pick = (which[used], on > stop);
      }
    }
    return pick;
  }
}
