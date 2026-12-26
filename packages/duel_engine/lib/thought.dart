import 'dart:math';

/// A long think, cut into small steps so nothing ever has to wait for it:
/// the referee takes [finish], the app takes a few [step]s between frames
/// (the browser has no isolates) and plays [best] when it's time to move.
abstract class Thought<M> {
  /// A little more thinking (about a millisecond or less). False once
  /// there's nothing left to think about.
  bool step();

  /// The best move so far.
  M get best;

  /// Thinks it all the way through.
  M finish() {
    while (step()) {}
    return best;
  }
}

/// A move there was nothing to think about.
class Settled<M> extends Thought<M> {
  Settled(this.best);

  @override
  final M best;

  @override
  bool step() => false;
}

/// A move worked out on the spot, once it's asked for (the levels that
/// don't think for long).
class OnTheSpot<M> extends Thought<M> {
  OnTheSpot(this.decide);

  final M Function() decide;

  @override
  late final M best = decide();

  @override
  bool step() => false;
}

/// Several thoughts, one after another (everyone's bids, say).
class Together<M> extends Thought<List<M>> {
  Together(this.thoughts);

  final List<Thought<M>> thoughts;
  var _at = 0;

  @override
  bool step() {
    if (_at >= thoughts.length) return false;
    if (!thoughts[_at].step()) _at++;
    return true;
  }

  @override
  List<M> get best => [for (final t in thoughts) t.best];
}

/// [inner]'s answer, put another way.
class Said<A, M> extends Thought<M> {
  Said(this.inner, this.say);

  final Thought<A> inner;
  final M Function(A) say;

  @override
  bool step() => inner.step();

  @override
  M get best => say(inner.best);
}

/// Weighs [moves] by playing each of them out again and again: every round
/// [deal] makes up the cards that can't be seen (only from what a player
/// could know) and [play] says how the game went from there with one of the
/// moves, higher = better. All moves face the same deals, and moves that
/// are clearly behind drop out so the close ones get the thinking.
class Playouts<W, M> extends Thought<M> {
  Playouts({
    required this.moves,
    required this.deal,
    required this.play,
    required this.budget,
    this.prior,
    this.trust = 0,
  }) : _sum = List.filled(moves.length, 0.0),
       _sq = List.filled(moves.length, 0.0),
       _in = [for (var i = 0; i < moves.length; i++) i];

  final List<M> moves;
  final W Function() deal;
  final double Function(W world, M move) play;

  /// How many games it plays out in all.
  final int budget;

  /// What a good player would think of each move before playing anything
  /// out (in [play]'s units), worth [trust] rounds.
  final List<double>? prior;
  final double trust;

  final List<double> _sum, _sq;

  /// The moves still in it.
  final List<int> _in;
  int _done = 0, _rounds = 0, _at = 0;
  W? _world;
  final List<double> _row = [];

  @override
  bool step() {
    if (_done >= budget || _in.length < 2) return false;
    if (_at == 0) {
      _world = deal();
      _row.clear();
    }
    _row.add(play(_world as W, moves[_in[_at]]));
    _done++;
    if (++_at < _in.length) return true;
    _at = 0;
    _rounds++;
    // (Against the round's average: the deal's own luck drops out.)
    final mean = _row.reduce((a, b) => a + b) / _row.length;
    for (var k = 0; k < _in.length; k++) {
      final v = _row[k] - mean;
      _sum[_in[k]] += v;
      _sq[_in[k]] += v * v;
    }
    if (_rounds >= 10 && _rounds % 5 == 0) _drop();
    return true;
  }

  double _value(int i) => (_sum[i] + (prior == null ? 0 : prior![i] * trust)) / max(1, _rounds + trust);

  void _drop() {
    final top = _lead;
    final n = _rounds;
    double spread(int i) => max(0, _sq[i] / n - pow(_sum[i] / n, 2)) / n;
    _in.removeWhere((i) => i != top && _value(top) - _value(i) > 2.4 * sqrt(spread(i) + spread(top)) + 1e-12);
  }

  int get _lead {
    var top = _in.first;
    for (final i in _in) {
      if (_value(i) > _value(top)) top = i;
    }
    return top;
  }

  @override
  M get best => moves[_lead];
}
