import '../cards.dart';
import 'bs.dart';

/// A phone's copy of an online game of BS, rebuilt from what the referee
/// publishes (how many cards each play was, each call's outcome) and this
/// phone's own cards (dealt, played, picked up). The others' cards stay
/// unknown (null) unless a call turns them up. Seats are whatever the
/// caller uses (the app turns the table so you're at 0).
class BsPhone {
  BsPhone._(this.game, this.me);

  factory BsPhone.start({
    required int players,
    required int first,
    required int me,
    required List<PlayingCard> dealt,
    required int ghost,
    List<(int, int)> opening = const [],
  }) {
    final n = bsHandSize(players);
    final g = BsGame(
      hands: [for (var p = 0; p < players; p++) p == me ? dealt : List<PlayingCard?>.filled(n, null)],
      ghost: ghost,
      first: first,
    )..openingBooks(opening);
    return BsPhone._(g, me);
  }

  final BsGame game;
  final int me;

  /// Your plays and pickups shown so far (which of [played] / [got] comes
  /// next).
  int _plays = 0, _pickups = 0;

  /// Whether [entry] can be shown yet: one of yours, or a pile coming to
  /// you, needs your own cards from the referee.
  bool ready(
    Map<String, Object?> entry, {
    required List<List<PlayingCard>> played,
    required List<List<PlayingCard>> got,
  }) {
    switch (entry['kind']) {
      case 'play':
      case 'feed':
        return entry['p'] != me || played.length > _plays;
      case 'resolve':
        return takerOf(entry) != me || got.length > _pickups;
    }
    return true;
  }

  /// Who picks the pile up after [entry] (a resolve), or null.
  int? takerOf(Map<String, Object?> entry) {
    final callers = (entry['callers'] as List?)?.cast<int>() ?? const [];
    if (callers.isEmpty) return null;
    final p = entry['p']! as int;
    final caller = game.after(p).firstWhere(callers.contains);
    final rank = game.last?.rank ?? game.rank;
    final shown = [for (final c in (entry['shown'] as List?) ?? const []) PlayingCard.parse('$c')];
    final lied = shown.any((c) => c.rank != rank);
    return lied ? p : caller;
  }

  /// Plays [entry] onto the table.
  void apply(
    Map<String, Object?> entry, {
    required List<List<PlayingCard>> played,
    required List<List<PlayingCard>> got,
  }) {
    final p = entry['p']! as int;
    switch (entry['kind']) {
      case 'play':
        game.play(p, p == me ? played[_plays++] : List<PlayingCard?>.filled(entry['n']! as int, null));
      case 'feed':
        game.play(p, p == me ? played[_plays++] : const [null]);
      case 'resolve':
        final callers = (entry['callers'] as List?)?.cast<int>() ?? const [];
        final mine = takerOf(entry) == me;
        game.settle(
          callers,
          shown: [for (final c in (entry['shown'] as List?) ?? const []) PlayingCard.parse('$c')],
          taken: mine ? got[_pickups++] : null,
          me: me,
          books: [for (final r in (entry['books'] as List?) ?? const []) r as int],
        );
    }
  }

  /// You played [cards] here (sent to the referee; shown now).
  void playMine(List<PlayingCard> cards) {
    _plays++;
    game.play(me, cards);
  }
}
