import 'dart:math';

/// Keeps a table's bots from chattering: a word about something that just
/// happened, at most one every [gap] turns, and no line twice in a game.
///
/// What to react to comes from each game (`<game>_banter.dart`), worked out
/// from what the whole table has seen and nothing else: never a hand, bot's
/// or yours. The words go up in the game's own speech bubbles; nothing ever
/// waits for them. One per game; bot games only (a party has people to do
/// the talking).
class Banter {
  Banter(this._rng, {required this.gap});

  /// Turns between one word and the next (counted the way the game counts).
  final int gap;

  final Random _rng;
  final _said = <String>{};
  int? _last;

  /// One of [lines] at turn [turn], or null: too soon, or all said.
  String? word(int turn, List<String> lines) {
    if (_last case final last? when turn - last < gap) return null;
    final fresh = [
      for (final l in lines)
        if (!_said.contains(l)) l,
    ];
    if (fresh.isEmpty) return null;
    final pick = fresh[_rng.nextInt(fresh.length)];
    _said.add(pick);
    _last = turn;
    return pick;
  }
}

/// Something worth a word: the [lines], and who it falls to ([seat]; null:
/// any bot with nothing to say).
typedef Moment = ({int? seat, List<String> lines});
