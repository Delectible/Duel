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
    _bank = [for (var i = 0; i <= _span + _most; i++) _banks((_from + i) * _unit)];
    _lost = _banks(0, farkle: true);
    for (var i = _span; i >= 0; i--) {
      for (var k = 1; k <= 6; k++) {
        _on[i * 7 + k] = _rolling(i, k);
      }
    }
  }

  /// How many fifties more it looks into (past that it banks).
  static const _span = 70;

  /// The most one roll can score.
  static final _most = [
    for (final (_, keeps) in _rolls[6])
      for (final (s, _) in keeps) s,
  ].reduce(max);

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

  double _after(int i, int k) => i > _span ? _bank[i] : max(_bank[i], _on[i * 7 + k]);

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
    if (g.players > 2) return _field.stands(g.target - mine);
    for (var p = 0; p < g.players; p++) {
      if (p != me) w *= 1 - race(g.target - g.scores[p], g.target - mine);
    }
    return w;
  }

  /// Three or more: everyone else, in the order they play after us.
  late final _field = FarkleField([
    for (var i = 1; i < _g.players; i++) _g.target - _g.scores[(me + i) % _g.players],
  ]);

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

/// A race against several at once. Beating each of them isn't so many
/// separate matters (our own slow turns help them all), so this goes turn
/// by turn: who reaches the target when, by how much, and whether anyone
/// still beats that with their last turn.
class FarkleField {
  /// What each of the others still needs, the next to play first.
  FarkleField(List<int> needs) : _needs = [for (final n in needs) (n / 100).round().clamp(1, _side - 1)] {
    // Together, once: nobody (but one of them) in the way at turn t, over o.
    _allFail = Float64List(_turns * _overs.length);
    final n = _needs.length;
    _others = Float64List(_turns * _overs.length);
    for (var t = 0; t < _turns; t++) {
      for (var o = 0; o < _overs.length; o++) {
        var all = 1.0;
        for (final x in _needs) {
          all *= _fails[_at(x, t, o)];
        }
        _allFail[t * _overs.length + o] = all;
        if (t == 0) continue;
        // One of them reaches it first, at turn t; those before them have
        // had t turns, those after (and we) t - 1 and then a last one.
        var v = 0.0;
        for (var p = 0; p < n; p++) {
          var w = _closes[_at(_needs[p], t, o)];
          if (w == 0) continue;
          for (var q = 0; q < n; q++) {
            if (q != p) w *= _fails[_at(_needs[q], q < p ? t : t - 1, o)];
          }
          v += w;
        }
        _others[t * _overs.length + o] = v;
      }
    }
  }

  static const _side = FarkleTable._side, _turns = 40;

  /// How far over the target, in hundreds, by group.
  static const _overs = [0, 1, 2, 3, 4, 5, 7, 10, 14, 20];
  static int _group(int over) {
    var g = 0;
    while (g + 1 < _overs.length && over >= _overs[g + 1]) {
      g++;
    }
    return g;
  }

  static int _at(int x, int t, int o) => (x * _turns + t) * _overs.length + o;

  /// Needing x: reaching it at turn t, by about o. Not there after t turns,
  /// and a last turn doesn't beat a score o over / does.
  static final (Float64List, Float64List, Float64List) _tables = () {
    final size = _side * _turns * _overs.length;
    final closes = Float64List(size), fails = Float64List(size), catches = Float64List(size);
    final sum = FarkleTable._turn.reduce((a, b) => a + b);
    final turn = [for (final n in FarkleTable._turn) n / sum];
    final beat = [
      for (var r = 0; r < _side; r++)
        [for (final o in _overs) r == 0 ? 1.0 : FarkleTable.chase((r + o) * 100 + 50, 6)],
    ];
    for (var x = 1; x < _side; x++) {
      var left = Float64List(_side)..[x] = 1;
      for (var t = 0; t < _turns; t++) {
        if (t > 0) {
          final next = Float64List(_side);
          for (var r = 1; r <= x; r++) {
            if (left[r] < 1e-9) continue;
            for (var s = 0; s < turn.length; s++) {
              if (turn[s] == 0) continue;
              if (s < r) {
                next[r - s] += left[r] * turn[s];
              } else {
                closes[_at(x, t, _group(s - r))] += left[r] * turn[s];
              }
            }
          }
          left = next;
        }
        for (var o = 0; o < _overs.length; o++) {
          var f = 0.0, c = 0.0;
          for (var r = 1; r <= x; r++) {
            c += left[r] * beat[r][o];
            f += left[r] * (1 - beat[r][o]);
          }
          fails[_at(x, t, o)] = f;
          catches[_at(x, t, o)] = c;
        }
      }
    }
    return (closes, fails, catches);
  }();
  static final _closes = _tables.$1, _fails = _tables.$2, _catches = _tables.$3;

  final List<int> _needs;
  late final Float64List _allFail, _others;

  double _stands(int x) {
    var v = 0.0;
    for (var t = 1; t < _turns; t++) {
      for (var o = 0; o < _overs.length; o++) {
        final i = t * _overs.length + o;
        v += _closes[_at(x, t, o)] * _allFail[i] + _others[i] * _catches[_at(x, t - 1, o)];
      }
    }
    return v;
  }

  /// Our chance to win, still needing so many points, the others to play.
  double stands(int needs) {
    final lo = (needs ~/ 100).clamp(1, _side - 1), hi = min(lo + 1, _side - 1);
    final part = ((needs - lo * 100) / 100).clamp(0.0, 1.0);
    return _stands(lo) * (1 - part) + _stands(hi) * part;
  }
}
