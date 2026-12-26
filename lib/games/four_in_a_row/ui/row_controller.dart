import 'dart:async';
import '../../../core/session/away.dart';
import 'dart:isolate';
import 'dart:math';

import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/bot_game_save.dart';
import '../row_notes.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';
import '../../../core/web/desktop.dart';

/// What the Four in a Row screen draws: against a bot ([RowController]) or
/// a friend online (`OnlineRowController`). You're always red, player 0.
abstract interface class RowTable implements Listenable {
  FourInARow get game;
  Persona get you;
  Persona get bot;

  /// The other side is to move.
  bool get thinking;
  bool get yourTurn;

  /// The game has ended (online also by a timeout or someone giving up).
  bool get over;
  bool get draw;
  bool get youWon;

  void drop(int col);
  String commentary();

  /// The finished game for the end card (null while it's on).
  GameRecap? get recap;
}

/// The end card's recap of [t]'s finished game: [youWon] / [draw] as the
/// table says (online, a game can end by time or by giving up).
GameRecap rowRecap(RowTable t, {Difficulty? difficulty, bool online = false, bool otherBot = true}) {
  final g = t.game;
  final winner = t.draw ? null : (t.youWon ? 0 : 1);
  final traits = rowTraits(g, winner: winner);
  final count = [for (var p = 0; p < 2; p++) traits[p]['moves'] ?? 0];
  RecapPlayer line(int p) => RecapPlayer(
    who: p == 0 ? t.you : t.bot,
    place: winner == null || winner == p ? 1 : 2,
    line: '${count[p]} move${count[p] == 1 ? '' : 's'}',
    traits: traits[p],
    you: p == 0,
    bot: p == 0 ? false : otherBot,
  );
  return GameRecap(
    gameId: 'connect4',
    title: 'Four in a Row',
    difficulty: online ? null : difficulty,
    online: online,
    drawn: t.draw,
    notes: const RowNotes(),
    players: [
      if (winner == 1) ...[line(1), line(0)] else ...[line(0), line(1)],
    ],
  );
}

/// Runs Four in a Row against one bot. You're red (player 0).
class RowController extends ChangeNotifier implements RowTable, Resumable {
  RowController({
    required this.difficulty,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    Map<String, Object?>? saved,
  }) : _rng = rng ?? Random() {
    if (saved == null) {
      bot = Persona.bots(1, _rng).single;
      _start(0);
      return;
    }
    // Picked up again: the same bot, the same discs.
    bot = personasFromJson(saved['personas'], you)[1];
    _start(saved['first'] as int? ?? 0, think: false);
    for (final col in (saved['moves'] as List?) ?? const []) {
      game.drop(col as int);
    }
    if (!game.isOver && game.turn == 1) _botMove();
  }

  @override
  int get saveMark => Object.hash(round, game.moves.length);

  @override
  Map<String, Object?>? snapshot() => game.isOver
      ? null
      : {
          'personas': personasToJson([you, bot]),
          'first': game.first,
          'moves': [...game.moves],
        };

  final Difficulty difficulty;
  final double pace;
  @override
  final Persona you;
  final Random _rng;

  @override
  late final Persona bot;
  @override
  late FourInARow game;
  late RowBot _bot;
  int round = 0;
  @override
  bool thinking = false;

  Timer? _timer;
  var _disposed = false;

  @override
  bool get yourTurn => !game.isOver && game.turn == 0 && !thinking;

  @override
  bool get over => game.isOver;
  @override
  bool get draw => game.draw;
  @override
  bool get youWon => game.winner == 0;

  GameRecap? _recap;
  FourInARow? _recapOf;

  @override
  GameRecap? get recap {
    if (!game.isOver) return null;
    if (_recap != null && identical(_recapOf, game)) return _recap;
    _recapOf = game;
    return _recap = rowRecap(this, difficulty: difficulty);
  }

  void _start(int first, {bool think = true}) {
    game = FourInARow(first: first);
    _bot = RowBot(difficulty: difficulty, rng: _rng);
    round++;
    thinking = false;
    if (first == 1 && think) _botMove();
  }

  /// Next game: whoever didn't start this one goes first.
  void playAgain() {
    _timer?.cancel();
    _start(1 - game.first);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Tap a column.
  @override
  void drop(int col) {
    if (!yourTurn || !game.canDrop(col)) return;
    game.drop(col);
    _notify();
    if (!game.isOver) _botMove();
  }

  void _botMove() {
    thinking = true;
    _notify();
    final wait = Duration(milliseconds: (AutoSkip.ms(500 + _rng.nextInt(400)) * pace).round());
    _timer = GameTimer(wait, () async {
      if (_disposed) return;
      int col;
      if (pace >= 1 && difficulty != Difficulty.easy) {
        // Look-ahead off the UI thread so the board never stutters. Only
        // plain data crosses (a closure from here would drag this
        // controller, timers and all, along and fail to send).
        final job = (
          moves: [...game.moves],
          first: game.first,
          level: difficulty.index,
          seed: _rng.nextInt(1 << 30),
        );
        try {
          // The browser has no isolates: there it thinks in short slices
          // between frames (the same move).
          col = kIsWeb ? await _decideSliced(job) : await Isolate.run(() => _decide(job));
        } on Object {
          col = _bot.decide(game); // thinking here beats never moving
        }
      } else {
        col = _bot.decide(game);
      }
      if (_disposed) return;
      thinking = false;
      game.drop(col);
      _notify();
    });
  }

  @override
  String commentary() {
    final g = game;
    if (g.isOver) {
      if (g.draw) return 'The board is full and nobody made four: a draw.';
      return g.winner == 0 ? 'Four in a row! You win.' : '${bot.name} made four in a row.';
    }
    if (thinking) {
      final last = g.moves.isEmpty ? null : 'You dropped in column ${g.moves.last + 1}';
      return last == null ? '${bot.name} goes first and is thinking…' : '$last  ·  ${bot.name} is thinking…';
    }
    // On your turn the last move was the bot's.
    final botLast = g.moves.isEmpty ? null : g.moves.last;
    final start = botLast == null ? '' : '${bot.name} dropped in column ${botLast + 1}. ';
    return '${start}Your turn: ${Desktop.hints ? 'click a column (or press 1–7)' : 'tap a column'} to drop a red disc.';
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

typedef _Job = ({List<int> moves, int first, int level, int seed});

/// The bot's move for a position given as plain data (runs in an isolate).
int _decide(_Job job) => _botFor(job).decide(_gameOf(job));

/// [_decide] on this thread, a few milliseconds at a time (the web).
Future<int> _decideSliced(_Job job) =>
    _botFor(job).decideSliced(_gameOf(job), pause: () => Future<void>.delayed(Duration.zero));

FourInARow _gameOf(_Job job) {
  final g = FourInARow(first: job.first);
  for (final m in job.moves) {
    g.drop(m);
  }
  return g;
}

RowBot _botFor(_Job job) => RowBot(difficulty: Difficulty.values[job.level], rng: Random(job.seed));
