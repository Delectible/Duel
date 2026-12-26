part of 'bot.dart';

/// Five-card draw for the same bots: their styles, moods, sizes and tells
/// are Hold'em's; what's different is how good a hand is, what to swap,
/// and that the only thing everyone sees is how many each player swapped.

/// Which cards to swap for the best chance at a good hand (a
/// [Move.swap] mask): keep what's made, or a draw to a flush or an
/// open-ended straight, or high cards.
int bestSwap(List<PlayingCard> hole) {
  final keep = _keep(hole);
  var mask = 0;
  for (var k = 0; k < hole.length; k++) {
    if (!keep.contains(hole[k])) mask |= 1 << k;
  }
  return mask;
}

/// The cards [bestSwap] holds on to.
List<PlayingCard> _keep(List<PlayingCard> hole) {
  final v = evaluateHand(hole);
  List<PlayingCard> rank(Iterable<int> r) => [
    for (final c in hole)
      if (r.contains(c.rank)) c,
  ];
  switch (v.category) {
    case HandCategory.straight ||
        HandCategory.flush ||
        HandCategory.fullHouse ||
        HandCategory.quads ||
        HandCategory.straightFlush:
      return hole;
    case HandCategory.trips:
      return rank([v.ranks.first]);
    case HandCategory.twoPair:
      return rank(v.ranks.take(2));
    case HandCategory.pair:
      // Four to a flush or a straight beats a small pair.
      if (v.ranks.first < 11) {
        if (_fourFlush(hole) ?? _fourStraight(hole) case final four?) return four;
      }
      return rank([v.ranks.first]);
    case HandCategory.highCard:
      if (_fourFlush(hole) ?? _fourStraight(hole) case final four?) return four;
      final high = [...hole]..sort((a, b) => b.rank.compareTo(a.rank));
      // An ace alone, or two big ones together.
      if (high[0].rank == 14) return high[1].rank == 13 ? high.sublist(0, 2) : high.sublist(0, 1);
      return high[1].rank >= 11 ? high.sublist(0, 2) : (high[0].rank >= 12 ? high.sublist(0, 1) : const []);
  }
}

/// Four cards of one suit, if there are.
List<PlayingCard>? _fourFlush(List<PlayingCard> hole) {
  for (final s in Suit.values) {
    final of = [
      for (final c in hole)
        if (c.suit == s) c,
    ];
    if (of.length == 4) return of;
  }
  return null;
}

/// Four in a row that a card at either end would finish.
List<PlayingCard>? _fourStraight(List<PlayingCard> hole) {
  final by = {for (final c in hole) c.rank: c};
  for (var lo = 10; lo >= 2; lo--) {
    final run = [for (var r = lo; r < lo + 4; r++) by[r]];
    if (run.every((c) => c != null)) return run.cast<PlayingCard>();
  }
  return null;
}

/// Where five cards rank among all the hands you can be dealt before the
/// swap: 0 the best .. 1 the worst. From how often each kind of hand comes
/// up; four to a flush or an open straight count as a middling pair.
double drawRank(List<PlayingCard> hole) {
  final v = evaluateHand(hole);
  double pair(int rank, int kicker) => 0.0763 + (14 - rank) * 0.0325 + (14 - kicker) / 12 * 0.0325;
  final own = switch (v.category) {
    HandCategory.straightFlush || HandCategory.quads => 0.0002,
    HandCategory.fullHouse => 0.001,
    HandCategory.flush => 0.002,
    HandCategory.straight => 0.005,
    HandCategory.trips => 0.0076 + (14 - v.ranks.first) / 12 * 0.021,
    HandCategory.twoPair => 0.0287 + (14 - v.ranks.first) / 11 * 0.0476,
    HandCategory.pair => pair(v.ranks.first, v.ranks[1]),
    HandCategory.highCard => 0.5 + (14 - v.ranks.first) * 0.055 + (14 - v.ranks[1]) / 12 * 0.05,
  };
  if (v.category.index <= HandCategory.pair.index && (_fourFlush(hole) ?? _fourStraight(hole)) != null) {
    return min(own, pair(9, 8));
  }
  return min(1, own);
}

/// How good five cards are at the end, in six steps for reading bets
/// ([Made]'s order): nothing much, ace high, a small pair, a big pair, two
/// pair or trips, a straight or better.
int _drawClass(HandValue v) => switch (v.category) {
  HandCategory.highCard => v.ranks.first == 14 ? 1 : 0,
  HandCategory.pair => v.ranks.first >= 11 ? 3 : 2,
  HandCategory.twoPair || HandCategory.trips => 4,
  _ => 5,
};

/// How likely each class of hand takes each line in the last round,
/// relative to the likeliest (measured over bot games, as [_lines]).
const _drawLines = {
  _Line.check: [1.0, 0.95, 0.95, 0.7, 0.3, 0.15],
  _Line.bet: [0.2, 0.12, 0.15, 0.45, 1.0, 1.0],
  _Line.call: [0.08, 0.3, 0.55, 1.0, 0.95, 0.6],
  _Line.raise: [0.05, 0.03, 0.03, 0.08, 0.75, 1.0],
};

/// How often each class calls a middling bet in the last round.
const _drawCalls = [0.1, 0.3, 0.55, 0.85, 1.0, 1.0];

/// What someone still in could be holding on to, for dealing them a likely
/// hand.
class DrawRead {
  const DrawRead({this.swapped, this.width = 1, this.lines = const [], this.bluffs = 0.25});

  /// How many they swapped (null: not yet, or not noticed).
  final int? swapped;

  /// How wide a range they came in with (the best this share of hands).
  final double width;

  /// What they've done since the swap, as weights by hand class.
  final List<List<double>> lines;

  /// How often they bluff, for a stand-pat with nothing.
  final double bluffs;
}

/// [hole]'s chance to win against the players in [reads] if it's shown down
/// ([done]: the swap's over for you; else the best swap is made first).
/// [calls]: also how it does against the hands that would call a bet, by
/// class, and how often nobody would.
({double eq, double calledEq, double folds}) drawEquity(
  List<PlayingCard> hole,
  List<DrawRead> reads, {
  required bool done,
  required Random rng,
  int simulations = 200,
  List<List<double>>? calls,
}) {
  if (reads.isEmpty) return (eq: 1, calledEq: 1, folds: 1);
  final kept = done ? hole : _keep(hole);
  final rest = [
    for (final c in PlayingCard.fullDeck)
      if (!hole.contains(c)) c,
  ];
  final made = done ? evaluateHand(hole).score : 0;
  var won = 0.0, weight = 0.0, calledWon = 0.0, called = 0.0, folded = 0.0;
  for (var s = 0; s < simulations; s++) {
    // A partial shuffle is enough: at most 5 a player and yours.
    var dealt = 0;
    PlayingCard next() {
      final j = dealt + rng.nextInt(rest.length - dealt);
      final t = rest[dealt];
      rest[dealt] = rest[j];
      rest[j] = t;
      return rest[dealt++];
    }

    PlayingCard? take(bool Function(PlayingCard c) want) {
      // The first that fits from a random place on.
      final n = rest.length - dealt;
      final from = rng.nextInt(n);
      for (var k = 0; k < n; k++) {
        final j = dealt + (from + k) % n;
        if (!want(rest[j])) continue;
        final t = rest[dealt];
        rest[dealt] = rest[j];
        rest[j] = t;
        return rest[dealt++];
      }
      return null;
    }

    final theirs = [for (final r in reads) _likely(r, rng, take, next)];
    final mine = done ? made : evaluateHand([...kept, for (var k = kept.length; k < 5; k++) next()]).score;
    var w = 1.0, tied = 1, lost = false;
    var stay = 1.0, stayTied = 1.0, nobody = 1.0;
    var stayLost = 0.0;
    for (final (k, hand) in theirs.indexed) {
      final v = evaluateHand(hand);
      final cls = _drawClass(v);
      for (final line in reads[k].lines) {
        w *= line[cls];
      }
      if (v.score > mine) lost = true;
      if (v.score == mine) tied++;
      if (calls != null) {
        final c = calls[k][cls];
        nobody *= 1 - c;
        if (v.score > mine) stayLost = 1 - (1 - stayLost) * (1 - c);
        if (v.score == mine) stayTied += c;
        stay *= 1 - c;
      }
    }
    weight += w;
    if (!lost) won += w / tied;
    if (calls != null) {
      folded += w * nobody;
      final some = w * (1 - stay);
      called += some;
      calledWon += some * (1 - stayLost) / stayTied;
    }
  }
  if (weight <= 0) return (eq: 0.5, calledEq: 0.5, folds: 0);
  final eq = won / weight;
  return (eq: eq, calledEq: called <= 0 ? eq : calledWon / called, folds: folded / weight);
}

/// Five cards [r] could well end up with, taken off the deck.
List<PlayingCard> _likely(
  DrawRead r,
  Random rng,
  PlayingCard? Function(bool Function(PlayingCard) want) take,
  PlayingCard Function() next,
) {
  final kept = <PlayingCard>[];
  bool some(int rank, int n) {
    for (var k = 0; k < n; k++) {
      final c = take((c) => c.rank == rank);
      if (c == null) return false;
      kept.add(c);
    }
    return true;
  }

  // A rank for a pair they'd come in with: high ones for a tight range.
  int pairRank() {
    final lowest = (14 - ((r.width - 0.0763) / 0.0325)).round().clamp(2, 14);
    final low = rng.nextDouble() < 0.15 ? 2 : lowest;
    return low + rng.nextInt(15 - low);
  }

  void flush(int n) {
    final suit = Suit.values[rng.nextInt(4)];
    for (var k = 0; k < n; k++) {
      final c = take((c) => c.suit == suit);
      if (c != null) kept.add(c);
    }
  }

  void straight(int n) {
    final lo = 2 + rng.nextInt(12 - n + 2);
    for (var k = 0; k < n; k++) {
      final c = take((c) => c.rank == lo + k);
      if (c != null) kept.add(c);
    }
  }

  // What the swap says; before it (or unnoticed), what they'd come in with.
  var n = r.swapped;
  final u = rng.nextDouble();
  if (n == null) {
    final x = rng.nextDouble() * r.width;
    n = x < 0.0076
        ? 0
        : x < 0.0287
        ? 2
        : x < 0.0763
        ? 1
        : x < 0.5
        ? (u < 0.12 ? 1 : 3)
        : 4;
  }
  switch (n) {
    case 0:
      // Pat: the real thing, or a bluff.
      if (u < r.bluffs * 0.35) {
        // Nothing: whatever comes.
      } else if (u < 0.62) {
        straight(5);
      } else if (u < 0.82) {
        flush(5);
      } else {
        final a = 2 + rng.nextInt(13);
        some(a, 3);
        some(a == 14 ? 2 + rng.nextInt(12) : a + 1, 2);
      }
    case 1:
      if (u < 0.5) {
        final a = pairRank();
        some(a, 2);
        some(a == 2 ? 3 : 2 + rng.nextInt(a - 2), 2);
      } else if (u < 0.78) {
        flush(4);
      } else {
        straight(4);
      }
    case 2:
      if (u < 0.72) {
        some(2 + rng.nextInt(13), 3);
      } else {
        // A pair with a big card kept beside it.
        final a = pairRank();
        some(a, 2);
        some(a == 14 ? 13 : 14, 1);
      }
    case 3:
      some(pairRank(), 2);
    case 4:
      final c = take((c) => c.rank >= 12);
      if (c != null) kept.add(c);
  }
  while (kept.length < 5) {
    kept.add(next());
  }
  return kept.length == 5 ? kept : kept.sublist(0, 5);
}

/// A decision in five-card draw: [_Spot]'s play, with this game's hands.
class _DrawSpot extends _Spot {
  _DrawSpot(super.bot, super.h, super.reads, super.seats);

  @override
  double handRank() => drawRank(me.hole);

  /// As Hold'em's kinds of hand: nothing's a draw any more after the swap.
  @override
  Made read() => switch (evaluateHand(me.hole).category) {
    HandCategory.highCard => Made.air,
    HandCategory.pair => evaluateHand(me.hole).ranks.first >= 11 ? Made.goodPair : Made.weakPair,
    HandCategory.twoPair => Made.strong,
    HandCategory.trips => Made.strong,
    _ => Made.monster,
  };

  @override
  bool _previous(Street? s) => s == Street.preflop && h.street == Street.river;

  @override
  bool _dry() => false;

  List<DrawRead> _readAll() => [for (final k in opponents) _readOf(k)];

  DrawRead _readOf(int k) {
    if (reading == 0) return const DrawRead();
    final seat = seats[k];
    final r = reads?.players[seat];
    final conf = r == null ? 0.0 : min(1.0, r.aggressiveShowdowns / 5) * adapt * reading;
    final bluffs = 0.25 * (1 - conf) + (r?.bluffRate ?? 0.25) * conf + suspicion * 0.5;
    // Everyone sees how many they took; the better the player, the surer
    // they make something of it.
    final noticed = reading >= 1 || rng.nextDouble() < 0.4 + reading * 0.6;
    final lines = <List<double>>[];
    var top = 0;
    for (final a in reads?.actions ?? const <ActionRecord>[]) {
      if (a.street != Street.river) continue;
      final line = switch (a.label) {
        ActionLabel.check => _Line.check,
        ActionLabel.call => _Line.call,
        ActionLabel.bet => _Line.bet,
        ActionLabel.raise => _Line.raise,
        ActionLabel.allIn => a.to <= top ? _Line.call : (top == 0 ? _Line.bet : _Line.raise),
        _ => null,
      };
      top = max(top, a.to);
      if (a.seat != seat || line == null) continue;
      final aggressive = line == _Line.bet || line == _Line.raise;
      lines.add([
        for (final (c, x) in _drawLines[line]!.indexed)
          // Bluffs go by how much they've been seen to.
          reading * (aggressive && c <= 1 ? x * bluffs / 0.25 : x) + (1 - reading) * 0.5,
      ]);
    }
    return DrawRead(
      swapped: noticed ? h.players[k].swapped : null,
      width: _preflopWidth(k),
      lines: lines,
      bluffs: bluffs,
    );
  }

  bool get _done => h.street == Street.river;

  @override
  double _vsBest(List<double> callers, int sims) => drawEquity(
    me.hole,
    [for (final w in callers) DrawRead(width: w)],
    done: false,
    rng: rng,
    simulations: sims,
  ).eq;

  @override
  double _vsBets(List<int> ks, int sims) =>
      drawEquity(me.hole, [for (final k in ks) _readOf(k)], done: false, rng: rng, simulations: sims).eq;

  @override
  double _equity({required int sims}) =>
      drawEquity(me.hole, _readAll(), done: _done, rng: rng, simulations: sims).eq;

  @override
  ({double eq, double folds}) _ifBet({double size = 0.7, List<double> calls = _calls}) {
    final perOpponent = <List<double>>[];
    for (final k in opponents) {
      final r = reads?.players[seats[k]];
      final conf = r == null ? 0.0 : min(1.0, r.facedBets / 10) * adapt;
      final scale = ((1 - conf) + conf * (r?.foldToBetRate ?? 0.45) / 0.45) * (0.6 + 0.6 * size);
      perOpponent.add([for (final c in _drawCalls) (1 - (1 - c) * scale).clamp(0.02, 1.0)]);
    }
    final e = drawEquity(
      me.hole,
      _readAll(),
      done: _done,
      rng: rng,
      simulations: bot.difficulty.simulations ~/ 2,
      calls: perOpponent,
    );
    return (eq: e.calledEq, folds: e.folds * 0.9);
  }

  @override
  Move postflop() {
    // Stood pat with nothing: the bluff goes through with it.
    if (me.swapped == 0 && read() == Made.air && legal.canRaise && opponents.length <= 2) {
      if (legal.canCheck && roll < 0.85) {
        strength = 0.1;
        bluffing = true;
        return _bet(value: false);
      }
    }
    return super.postflop();
  }

  /// What to throw: the best swap, with the player's own twists (a bluff
  /// that stands pat, a kicker kept to hide a pair, a beginner's ace).
  Decision swap() {
    final v = evaluateHand(me.hole);
    var mask = bestSwap(me.hole);
    final easy = bot.difficulty == Difficulty.easy;
    PlayingCard? kicker() {
      final kept = _keep(me.hole);
      final out = [
        for (final c in me.hole)
          if (!kept.contains(c)) c,
      ]..sort((a, b) => b.rank.compareTo(a.rank));
      return out.firstOrNull;
    }

    var pat = 0.45;
    switch (v.category) {
      case HandCategory.highCard:
        // Nothing, and few to fool: keep them all and bet.
        if (opponents.length <= 2 && reads?.preflopAggressor == seats[i] && roll < bluff * 0.7) {
          mask = 0;
          pat = 0.2;
        }
      case HandCategory.pair:
        final k = kicker();
        // Two swapped looks like trips. (A beginner just likes the ace.)
        final hides = easy
            ? (k?.rank == 14 ? 0.5 : 0.1)
            : (k != null && k.rank >= 13 ? style.slowplay * 0.6 : 0);
        if (Move.count(mask) == 3 && k != null && roll < hides) mask &= ~(1 << me.hole.indexOf(k));
      case HandCategory.trips:
        // One swapped looks like a draw.
        final k = kicker();
        if (k != null && roll < style.slowplay * 0.5) mask &= ~(1 << me.hole.indexOf(k));
      default:
        break;
    }
    strength = 1 - drawRank(me.hole);
    final t = switch (style.tell) {
      Tell.fast => 0.1,
      Tell.random => rng.nextDouble() * 0.6,
      _ => mask == 0 ? pat : 0.2 + Move.count(mask) * 0.06,
    };
    return Decision(Move.swap(mask), t);
  }
}
