import 'dart:math';

import '../difficulty.dart';
import '../thought.dart';
import 'row_search.dart';

/// Four in a Row on the classic 7 x 6 board. Players are 0 (you, red) and
/// 1 (the bot, yellow). Row 0 is the bottom.
class FourInARow {
  FourInARow({this.first = 0}) : turn = first;

  static const cols = 7;
  static const rows = 6;

  /// Who went first.
  final int first;

  /// board[col][row]: -1 empty, else the player.
  final List<List<int>> board = [for (var c = 0; c < cols; c++) List.filled(rows, -1)];

  int turn;
  int? winner;
  bool draw = false;

  /// The four cells that won, as (col, row).
  List<(int, int)> winningLine = const [];

  /// Moves so far, as columns.
  final List<int> moves = [];

  bool get isOver => winner != null || draw;

  int height(int col) {
    final i = board[col].indexOf(-1);
    return i < 0 ? rows : i;
  }

  bool canDrop(int col) => !isOver && col >= 0 && col < cols && height(col) < rows;

  List<int> get openColumns => [
    for (var c = 0; c < cols; c++)
      if (height(c) < rows) c,
  ];

  /// Drops [turn]'s disc in [col]. Returns the row it lands on.
  int drop(int col) {
    if (!canDrop(col)) throw ArgumentError('Column $col is full or the game is over');
    final row = height(col);
    board[col][row] = turn;
    moves.add(col);
    final line = _lineThrough(col, row, turn);
    if (line != null) {
      winner = turn;
      winningLine = line;
    } else if (moves.length == cols * rows) {
      draw = true;
    } else {
      turn = 1 - turn;
    }
    return row;
  }

  List<(int, int)>? _lineThrough(int col, int row, int p) {
    for (final (dc, dr) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      final cells = [(col, row)];
      for (final s in const [1, -1]) {
        var c = col + dc * s, r = row + dr * s;
        while (c >= 0 && c < cols && r >= 0 && r < rows && board[c][r] == p) {
          cells.add((c, r));
          c += dc * s;
          r += dr * s;
        }
      }
      if (cells.length >= 4) {
        cells.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
        return cells.take(4).toList();
      }
    }
    return null;
  }

  /// Columns where [player] would win right now.
  List<int> winningMoves(int player) {
    final out = <int>[];
    for (final c in openColumns) {
      final r = height(c);
      board[c][r] = player;
      if (_lineThrough(c, r, player) != null) out.add(c);
      board[c][r] = -1;
    }
    return out;
  }
}

/// How a bot plays: knobs per difficulty (open for the balance tools).
class RowSkill {
  const RowSkill({
    required this.depth,
    this.seeWin = 1,
    this.seeBlock = 1,
    this.slip = 0,
    this.noise = 0,
    this.shallow = 0,
  });

  /// How many moves ahead it looks.
  final int depth;

  /// Chance it spots a four of its own it could make right now.
  final double seeWin;

  /// Chance it spots a four you could make next move, and blocks it.
  final double seeBlock;

  /// Chance of a careless move: it only looks at its own move.
  final double slip;

  /// How loosely it judges positions, in score points (a three with an
  /// open end is about 20): picks among moves that look about as good.
  final double noise;

  /// Chance it thinks less far ahead this move (three moves fewer).
  final double shallow;

  static RowSkill of(Difficulty d) => switch (d) {
    Difficulty.easy => const RowSkill(depth: 2, seeWin: 0.9, seeBlock: 0.7, slip: 0.05, noise: 30),
    Difficulty.normal => const RowSkill(depth: 4, seeBlock: 0.97, slip: 0.05, noise: 40),
    Difficulty.hard ||
    Difficulty.extraHard => const RowSkill(depth: 7, seeBlock: 0.98, slip: 0.04, noise: 35, shallow: 0.4),
  };
}

/// The bot: looks ahead with minimax and alpha-beta pruning.
/// - Easy: 2 moves ahead, judges loosely, misses about a third of your
///   threats and now and then its own win.
/// - Normal: 4 moves ahead, judges positions loosely, now and then misses a
///   threat or plays without looking ahead.
/// - Hard: 7 moves ahead (sometimes 4), judges more tightly, very rarely
///   careless: hard to beat, but not a wall.
/// - Extra Hard: a wall ([RowSearch]).
class RowBot {
  RowBot({required this.difficulty, required this.rng, this.me = 1, RowSkill? skill})
    : skill = skill ?? RowSkill.of(difficulty);

  final Difficulty difficulty;
  final Random rng;
  final int me;
  final RowSkill skill;

  int get depth => skill.depth;

  static const _order = [3, 2, 4, 1, 5, 0, 6]; // centre first prunes more

  /// Bigger than any score. A literal: on the web `1 << 40` is 0 (shifts
  /// are 32-bit there), which broke the search in the browser.
  static const _inf = 1099511627776; // 2^40

  /// Extra Hard's think (the app takes it in steps, see [Thought]).
  Thought<int> think(FourInARow game) => RowSearch(game, rng: rng);

  int decide(FourInARow game) {
    if (difficulty == Difficulty.extraHard) return think(game).finish();
    final plan = _plan(game);
    if (plan.pick != null) return plan.pick!;
    final board = plan.board;
    var best = -1e18, choice = plan.cols.first;
    for (final c in plan.cols) {
      final r = _height(board, c);
      board[c][r] = me;
      final v = _wins(board, c, r, me)
          ? (1 << 30)
          : plan.depth == 1
          ? _score(board, me)
          : -_search(board, plan.depth - 1, -_inf, _inf, 1 - me);
      board[c][r] = -1;
      final s = _judged(v);
      if (s > best) {
        best = s;
        choice = c;
      }
    }
    return choice;
  }

  /// The same move as [decide] (same choices, same random draws), but the
  /// look-ahead stops every [slice] for [pause] (the browser has no
  /// isolates: a long search there would freeze the page).
  Future<int> decideSliced(
    FourInARow game, {
    required Future<void> Function() pause,
    Duration slice = const Duration(milliseconds: 8),
  }) async {
    if (difficulty == Difficulty.extraHard) {
      final thought = think(game);
      final clock = Stopwatch()..start();
      while (thought.step()) {
        if (clock.elapsed < slice) continue;
        await pause();
        clock.reset();
      }
      return thought.best;
    }
    final plan = _plan(game);
    if (plan.pick != null) return plan.pick!;
    final board = plan.board;
    final clock = Stopwatch()..start();
    var best = -1e18, choice = plan.cols.first;
    for (final c in plan.cols) {
      final r = _height(board, c);
      board[c][r] = me;
      final v = _wins(board, c, r, me)
          ? (1 << 30)
          : plan.depth == 1
          ? _score(board, me)
          : -await _searchSliced(board, plan.depth - 1, -_inf, _inf, 1 - me, clock, slice, pause);
      board[c][r] = -1;
      final s = _judged(v);
      if (s > best) {
        best = s;
        choice = c;
      }
    }
    return choice;
  }

  /// Judged loosely: a little randomness on top (never enough to hide a
  /// forced win or loss, which score in the millions).
  double _judged(int v) => v + (rng.nextDouble() * 2 - 1) * skill.noise;

  /// What [decide] does before looking ahead: a win or block it sees
  /// ([pick]), else the columns to try, how deep, and a copy of the board.
  ({int? pick, List<int> cols, int depth, List<List<int>> board}) _plan(FourInARow game) {
    final open = game.openColumns;
    final win = game.winningMoves(me);
    if (win.isNotEmpty && rng.nextDouble() < skill.seeWin) {
      return (pick: win[rng.nextInt(win.length)], cols: const [], depth: 0, board: const []);
    }
    final threats = game.winningMoves(1 - me);
    final seesThreat = threats.isNotEmpty && rng.nextDouble() < skill.seeBlock;
    if (seesThreat) return (pick: threats.first, cols: const [], depth: 0, board: const []);
    // What it didn't see, it doesn't play (unless nothing else is left).
    var cols = [
      for (final c in _order)
        if (open.contains(c) && !win.contains(c) && !threats.contains(c)) c,
    ];
    if (cols.isEmpty) {
      cols = [
        for (final c in _order)
          if (open.contains(c)) c,
      ];
    }
    final careless = rng.nextDouble() < skill.slip;
    final depth = careless
        ? 1
        : rng.nextDouble() < skill.shallow
        ? max(2, skill.depth - 3)
        : skill.depth;
    final board = [
      for (final col in game.board) [...col],
    ];
    return (pick: null, cols: cols, depth: depth, board: board);
  }

  /// Negamax with alpha-beta: the score for [p] to move.
  int _search(List<List<int>> b, int depth, int alpha, int beta, int p) {
    var any = false;
    if (depth == 0) return _score(b, p);
    var best = -_inf;
    for (final c in _order) {
      final r = _height(b, c);
      if (r >= FourInARow.rows) continue;
      any = true;
      b[c][r] = p;
      final v = _wins(b, c, r, p) ? (1 << 30) + depth : -_search(b, depth - 1, -beta, -alpha, 1 - p);
      b[c][r] = -1;
      if (v > best) best = v;
      if (best > alpha) alpha = best;
      if (alpha >= beta) break;
    }
    return any ? best : 0; // full board: draw
  }

  /// [_search] without recursion (its own stack), so it can stop for
  /// [pause] whenever [clock] passes [slice]: the same nodes in the same
  /// order, so the same score.
  static Future<int> _searchSliced(
    List<List<int>> b,
    int depth,
    int alpha,
    int beta,
    int p,
    Stopwatch clock,
    Duration slice,
    Future<void> Function() pause,
  ) async {
    if (depth == 0) return _score(b, p);
    final stack = [_Node(depth, alpha, beta, p)];
    int? back; // the score the last child came back with
    var steps = 0;
    while (true) {
      if (++steps % 64 == 0 && clock.elapsed >= slice) {
        await pause();
        clock.reset();
      }
      final n = stack.last;
      if (back != null) {
        final v = -back;
        back = null;
        b[n.c][n.r] = -1;
        if (v > n.best) n.best = v;
        if (n.best > n.alpha) n.alpha = n.best;
        if (n.alpha >= n.beta) {
          n.i = _order.length; // cut off: done
        }
      }
      // The next open column, if any.
      var moved = false;
      while (n.i < _order.length) {
        final c = _order[n.i++];
        final r = _height(b, c);
        if (r >= FourInARow.rows) continue;
        n.any = true;
        b[c][r] = n.p;
        n.c = c;
        n.r = r;
        if (_wins(b, c, r, n.p)) {
          back = -((1 << 30) + n.depth); // as if a child said so
        } else if (n.depth - 1 == 0) {
          back = _score(b, 1 - n.p);
        } else {
          stack.add(_Node(n.depth - 1, -n.beta, -n.alpha, 1 - n.p));
        }
        moved = true;
        break;
      }
      if (moved) continue;
      // Every column tried (or cut off): this node's score goes up.
      stack.removeLast();
      final v = n.any ? n.best : 0;
      if (stack.isEmpty) return v;
      back = v;
    }
  }

  static int _height(List<List<int>> b, int c) {
    final i = b[c].indexOf(-1);
    return i < 0 ? FourInARow.rows : i;
  }

  static bool _wins(List<List<int>> b, int col, int row, int p) {
    for (final (dc, dr) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
      var n = 1;
      for (final s in const [1, -1]) {
        var c = col + dc * s, r = row + dr * s;
        while (c >= 0 && c < FourInARow.cols && r >= 0 && r < FourInARow.rows && b[c][r] == p) {
          n++;
          c += dc * s;
          r += dr * s;
        }
      }
      if (n >= 4) return true;
    }
    return false;
  }

  /// Position score for [p]: every window of four with only one player's
  /// discs counts (3 in a window is strong), plus the centre column.
  static int _score(List<List<int>> b, int p) {
    var s = 0;
    for (var r = 0; r < FourInARow.rows; r++) {
      if (b[3][r] == p) s += 3;
      if (b[3][r] == 1 - p) s -= 3;
    }
    void window(List<int> cells) {
      var mine = 0, theirs = 0;
      for (final v in cells) {
        if (v == p) mine++;
        if (v == 1 - p) theirs++;
      }
      if (theirs == 0) s += const [0, 1, 4, 20, 1000][mine];
      if (mine == 0) s -= const [0, 1, 4, 24, 1000][theirs];
    }

    for (var c = 0; c < FourInARow.cols; c++) {
      for (var r = 0; r < FourInARow.rows; r++) {
        if (c + 3 < FourInARow.cols) window([for (var k = 0; k < 4; k++) b[c + k][r]]);
        if (r + 3 < FourInARow.rows) window([for (var k = 0; k < 4; k++) b[c][r + k]]);
        if (c + 3 < FourInARow.cols && r + 3 < FourInARow.rows) {
          window([for (var k = 0; k < 4; k++) b[c + k][r + k]]);
        }
        if (c + 3 < FourInARow.cols && r - 3 >= 0) window([for (var k = 0; k < 4; k++) b[c + k][r - k]]);
      }
    }
    return s;
  }
}

/// One position in [RowBot._searchSliced]'s stack.
class _Node {
  _Node(this.depth, this.alpha, this.beta, this.p);

  final int depth;
  int alpha;
  final int beta;
  final int p;
  int best = -RowBot._inf;
  bool any = false;

  /// The next entry of [RowBot._order] to try.
  int i = 0;

  /// The cell of the move being looked at.
  int c = -1, r = -1;
}
