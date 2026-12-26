import 'dart:math';
import 'dart:typed_data';

import '../thought.dart';
import 'four_in_a_row.dart';

/// Extra Hard's look-ahead: alpha-beta, deeper and deeper until it has
/// looked at [budget] positions (some twelve moves ahead in the opening,
/// to the very end once the board fills). It keeps count of every line of
/// four as discs drop, remembers positions it has met another way round,
/// and knows which rows a waiting three pays off on (the first player gets
/// the odd rows in the end, the second the even ones). No recursion, so it
/// can stop after any [step].
class RowSearch extends Thought<int> {
  RowSearch(FourInARow g, {required Random rng, this.budget = 80000})
    : _me = g.turn,
      _first = g.first,
      _plies = g.moves.length {
    _lines.toString();
    for (var c = 0; c < 7; c++) {
      for (var r = 0; r < 6; r++) {
        final p = g.board[c][r];
        if (p >= 0) _put(c, p);
      }
    }
    // Which side it tries first when both are as good.
    final flip = rng.nextBool();
    _base = [3, flip ? 4 : 2, flip ? 2 : 4, flip ? 5 : 1, flip ? 1 : 5, flip ? 6 : 0, flip ? 0 : 6];
    final open = [
      for (final c in _base)
        if (_h[c] < 6) c,
    ];
    best = open.first;
    if (open.length == 1) {
      _over = true;
    } else {
      _begin(1);
    }
  }

  final int budget;
  final int _me, _first, _plies;
  late final List<int> _base;

  @override
  late int best;

  /// How far ahead it has looked all the way.
  int depth = 0;

  int _nodes = 0;
  bool _over = false;

  // --- The board ------------------------------------------------------------------

  static const _won = 1000000;

  /// The 69 lines of four, as cells (col * 6 + row), and each cell's lines.
  static final List<List<int>> _lines = () {
    final out = <List<int>>[];
    for (var c = 0; c < 7; c++) {
      for (var r = 0; r < 6; r++) {
        for (final (dc, dr) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
          final ec = c + 3 * dc, er = r + 3 * dr;
          if (ec > 6 || er > 5 || er < 0) continue;
          out.add([for (var k = 0; k < 4; k++) (c + k * dc) * 6 + r + k * dr]);
        }
      }
    }
    return out;
  }();
  static final List<Uint8List> _through = [
    for (var cell = 0; cell < 42; cell++)
      Uint8List.fromList([
        for (final (i, l) in _lines.indexed)
          if (l.contains(cell)) i,
      ]),
  ];

  static final List<Int32List> _key = () {
    final rng = Random(41);
    return [
      for (var k = 0; k < 2; k++) Int32List.fromList([for (var i = 0; i < 84; i++) rng.nextInt(1 << 30)]),
    ];
  }();

  /// Whose disc is where (0 nobody, else player + 1).
  final Int8List _cell = Int8List(42);
  final Int8List _h = Int8List(7);
  final List<Int8List> _n = [Int8List(69), Int8List(69)];
  int _k0 = 0, _k1 = 0;

  void _put(int c, int p) {
    final cell = c * 6 + _h[c]++;
    _cell[cell] = p + 1;
    final n = _n[p];
    for (final l in _through[cell]) {
      n[l]++;
    }
    _k0 ^= _key[0][cell * 2 + p];
    _k1 ^= _key[1][cell * 2 + p];
  }

  void _take(int c, int p) {
    final cell = c * 6 + --_h[c];
    _cell[cell] = 0;
    final n = _n[p];
    for (final l in _through[cell]) {
      n[l]--;
    }
    _k0 ^= _key[0][cell * 2 + p];
    _k1 ^= _key[1][cell * 2 + p];
  }

  /// Would [p] win by dropping in [c] now?
  bool _wins(int c, int p) {
    final n = _n[p];
    for (final l in _through[c * 6 + _h[c]]) {
      if (n[l] == 3) return true;
    }
    return false;
  }

  /// How the board looks for [p]: every line only one side has discs in
  /// counts, a three with its gap still waiting most of all, more so on
  /// the rows that come to its side in the end.
  int _score(int p) {
    var s = 0;
    final a = _n[p], b = _n[1 - p];
    for (var l = 0; l < 69; l++) {
      final x = a[l], y = b[l];
      if (x != 0) {
        if (y == 0) s += x == 3 ? _waiting(l, p) : (x == 2 ? 5 : 1);
      } else if (y != 0) {
        s -= y == 3 ? _waiting(l, 1 - p) : (y == 2 ? 5 : 1);
      }
    }
    return s;
  }

  int _waiting(int l, int p) {
    for (final cell in _lines[l]) {
      if (_cell[cell] == 0) {
        final row = cell % 6;
        // (Rows from 0: the first player ends up with rows 2 and 4.)
        final mine = row.isEven == (p == _first);
        return mine ? 60 - 4 * row : 16;
      }
    }
    return 0;
  }

  // --- What it has met -------------------------------------------------------------

  static const _size = 1 << 16;
  final Int32List _seen = Int32List(_size), _worth = Int32List(_size);

  /// depth * 32 + kind (1 exact, 2 at least, 3 at most) * 8 + move.
  final Int32List _note = Int32List(_size);

  // --- The search (one frame per move ahead) ---------------------------------------

  final Int32List _alpha = Int32List(44), _beta = Int32List(44), _best = Int32List(44), _from = Int32List(44);
  final Int8List _pick = Int8List(44), _i = Int8List(44), _count = Int8List(44);
  final List<Int8List> _order = [for (var i = 0; i < 44; i++) Int8List(7)];
  int _ply = 0;

  /// The value the frame above came back with, if any.
  int? _back;

  void _begin(int d) {
    depth = d;
    _ply = 0;
    _back = null;
    _enter(-_won * 2, _won * 2);
  }

  int _turnAt(int ply) => ply.isEven ? _me : 1 - _me;

  /// Opens a frame at [_ply], or settles it at once ([_back]).
  void _enter(int alpha, int beta) {
    _nodes++;
    final ply = _ply, p = _turnAt(ply);
    final left = depth - ply;
    if (_plies + ply == 42) {
      _back = 0;
      return;
    }
    var block = -1;
    for (final c in _base) {
      if (_h[c] > 5) continue;
      if (_wins(c, p)) {
        if (ply == 0) best = c;
        _back = _won - ply;
        return;
      }
      if (block < 0 && _wins(c, 1 - p)) block = c;
    }
    if (left <= 0) {
      _back = _score(p);
      return;
    }
    _from[ply] = alpha;
    var first = -1;
    final slot = _k0 & (_size - 1);
    if (_seen[slot] == _k1 && _note[slot] != 0) {
      final note = _note[slot];
      first = note & 7;
      if (ply > 0 && note >> 5 >= left) {
        final v = _worth[slot], kind = (note >> 3) & 3;
        if (kind == 1 || (kind == 2 && v >= beta) || (kind == 3 && v <= alpha)) {
          _back = v;
          return;
        }
      }
    }
    final order = _order[ply];
    var n = 0;
    if (block >= 0) {
      order[n++] = block;
    } else {
      if (ply == 0 && _h[best] < 6) first = best;
      if (first >= 0 && first < 7 && _h[first] < 6) order[n++] = first;
      for (final c in _base) {
        if (c != first && _h[c] < 6) order[n++] = c;
      }
    }
    _count[ply] = n;
    _alpha[ply] = alpha;
    _beta[ply] = beta;
    _best[ply] = -_won * 2;
    _pick[ply] = order[0];
    _i[ply] = 0;
    _back = null;
  }

  @override
  bool step() {
    if (_over) return false;
    if (_nodes >= budget && depth > 1) {
      // Enough: this depth's best if it got anywhere (it tried the last
      // depth's best first), else the last one's.
      if (_best[0] > -_won && _i[0] > 1) best = _pick[0];
      _over = true;
      return false;
    }
    // A slice: some hundred positions.
    final until = _nodes + 400;
    while (_nodes < until) {
      final ply = _ply;
      if (_back case final v?) {
        if (ply == 0) {
          _finished(v);
          if (_over) return false;
          continue;
        }
        // Back in the frame that made the move.
        final up = ply - 1;
        _ply = up;
        final c = _order[up][_i[up] - 1];
        _take(c, _turnAt(up));
        final s = -v;
        if (s > _best[up]) {
          _best[up] = s;
          _pick[up] = c;
          if (s > _alpha[up]) _alpha[up] = s;
        }
        if (_alpha[up] >= _beta[up]) _i[up] = _count[up];
        _back = null;
        continue;
      }
      if (_i[ply] < _count[ply]) {
        final c = _order[ply][_i[ply]++];
        _put(c, _turnAt(ply));
        _ply = ply + 1;
        _enter(-_beta[ply], -_alpha[ply]);
        continue;
      }
      // Done with this frame.
      final v = _best[ply];
      final slot = _k0 & (_size - 1);
      _seen[slot] = _k1;
      _worth[slot] = v;
      final kind = v >= _beta[ply] ? 2 : (v <= _from[ply] ? 3 : 1);
      _note[slot] = ((depth - ply) << 5) | (kind << 3) | _pick[ply];
      if (ply == 0) best = _pick[0];
      _back = v;
    }
    return true;
  }

  void _finished(int v) {
    _back = null;
    // Settled one way or the other, or looked to the end.
    if (v.abs() > _won - 50 || _plies + depth >= 42) {
      _over = true;
      return;
    }
    _begin(depth + 1);
  }
}
