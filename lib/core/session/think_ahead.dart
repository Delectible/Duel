import 'dart:async';

import 'package:duel_engine/thought.dart';

import 'away.dart';

/// A bot's turn that takes some thinking: waits [wait] like any other
/// ([GameTimer]) and meanwhile works [thought] out a few milliseconds at a
/// time, so the table never misses a frame (the browser has no isolates).
/// Then it plays what it came to; a slow phone gets a little longer, then
/// it plays the best so far.
class ThinkAhead<M> implements Timer {
  ThinkAhead(this.thought, Duration wait, this.play) {
    _wait = GameTimer(wait, _due);
    if (wait > Duration.zero) _slice();
  }

  final Thought<M> thought;
  final void Function(M move) play;

  /// One go at it, and the rest in between.
  static const slice = Duration(milliseconds: 4), rest = Duration(milliseconds: 6);

  /// How long past its time a bot may go on thinking.
  static const overtime = Duration(milliseconds: 1200);

  late final Timer _wait;
  Timer? _next, _late;
  var _thought = false, _isDue = false, _active = true;

  void _slice() {
    final clock = Stopwatch()..start();
    while (clock.elapsed < slice) {
      if (!thought.step()) {
        _thought = true;
        if (_isDue) _done();
        return;
      }
    }
    _next = Timer(rest, _slice);
  }

  void _due() {
    _isDue = true;
    if (_thought || _next == null) return _done();
    _late = Timer(overtime, _done);
  }

  void _done() {
    if (!_active) return;
    cancel();
    play(thought.best);
  }

  @override
  void cancel() {
    _active = false;
    _wait.cancel();
    _next?.cancel();
    _late?.cancel();
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _isDue && !_active ? 1 : 0;
}
