import 'dart:math';

import '../difficulty.dart';
import '../thought.dart';
import 'fish_think.dart';
import 'go_fish.dart';

/// What a bot remembers of the table, rebuilt from the public events each
/// time (so a bot made fresh for every move, as online, plays the same).
/// Only what everyone sees counts: who asked whom for what, the cards
/// handed over, lucky catches shown, books. Facts older than [window] asks
/// are forgotten (a fact is refreshed whenever it shows again).
class FishReads {
  FishReads(GoFish g, this.me, {required int window}) {
    final n = g.players;
    final count = [for (var p = 0; p < n; p++) List.filled(15, 0)];
    final hasAt = [for (var p = 0; p < n; p++) List.filled(15, -1)];
    final lackAt = [for (var p = 0; p < n; p++) List.filled(15, -1)];
    final since = [for (var p = 0; p < n; p++) List.filled(15, 0)];
    final shownAt = List.filled(15, -1); // when I last showed I hold a rank
    var now = 0;
    for (final e in g.events) {
      switch (e) {
        case Asked(:final player, :final target, :final rank, :final given):
          now++;
          count[player][rank] = max(count[player][rank], 1) + given;
          hasAt[player][rank] = now;
          lackAt[player][rank] = -1;
          count[target][rank] = 0;
          hasAt[target][rank] = -1;
          lackAt[target][rank] = now;
          since[target][rank] = 0;
          if (player == me) shownAt[rank] = now;
        case Fished(:final player, :final card, :final lucky):
          if (lucky) {
            count[player][card.rank]++;
            hasAt[player][card.rank] = now;
            lackAt[player][card.rank] = -1;
          } else {
            // A card nobody else saw: it could be anything.
            for (var r = 2; r <= 14; r++) {
              since[player][r]++;
            }
          }
        case Booked(:final rank):
          for (var p = 0; p < n; p++) {
            count[p][rank] = 0;
            hasAt[p][rank] = -1;
          }
        case SatOut() || GameEnded():
          break;
      }
    }
    bool fresh(int at) => at >= 0 && now - at < window;
    _has = [
      for (var p = 0; p < n; p++) [for (var r = 0; r < 15; r++) fresh(hasAt[p][r]) ? max(1, count[p][r]) : 0],
    ];
    _lacks = [
      for (var p = 0; p < n; p++) [for (var r = 0; r < 15; r++) fresh(lackAt[p][r]) ? since[p][r] : -1],
    ];
    _shown = [for (var r = 0; r < 15; r++) shownAt[r] >= 0];
    // Cards nobody has shown: the pond plus the unknown part of each hand.
    for (var r = 2; r <= 14; r++) {
      var out = g.count(me, r);
      for (var p = 0; p < n; p++) {
        if (p != me) out += _has[p][r];
      }
      if (g.books.any((b) => b.contains(r))) out = 4;
      _unknown[r] = max(0, 4 - out);
    }
    _unknownTotal = g.pond.length;
    for (var p = 0; p < n; p++) {
      if (p == me) continue;
      final known = _has[p].fold(0, (a, b) => a + b);
      _unknownTotal += max(0, g.hands[p].length - known);
    }
    _g = g;
  }

  final int me;
  late final GoFish _g;
  late final List<List<int>> _has;
  late final List<List<int>> _lacks;
  late final List<bool> _shown;
  final List<int> _unknown = List.filled(15, 0);
  var _unknownTotal = 0;

  /// [p] is known to hold [rank].
  bool has(int p, int rank) => _has[p][rank] > 0;

  /// How many of [rank] [p] is known to hold, at least.
  int known(int p, int rank) => _has[p][rank];

  /// How many cards nobody saw [p] has picked up since saying "go fish" to
  /// [rank] (-1: never said it).
  int since(int p, int rank) => _lacks[p][rank];

  /// [p] said "go fish" to [rank] and hasn't picked up a card since.
  bool lacks(int p, int rank) => _lacks[p][rank] == 0;

  /// The table already knows I hold [rank] (I've asked for it before).
  bool shown(int rank) => _shown[rank];

  /// The chance [p] holds at least one [rank], from the cards unaccounted
  /// for.
  double chance(int p, int rank) {
    if (has(p, rank)) return 1;
    final known = _has[p].fold(0, (a, b) => a + b);
    var slots = max(0, _g.hands[p].length - known);
    final since = _lacks[p][rank];
    if (since >= 0) slots = min(slots, since);
    final u = _unknown[rank];
    if (u == 0 || slots == 0 || _unknownTotal == 0) return 0;
    // Hypergeometric: none of the [u] unknown ranks among [slots] cards.
    var none = 1.0;
    for (var i = 0; i < slots; i++) {
      none *= max(0, _unknownTotal - u - i) / (_unknownTotal - i);
    }
    return 1 - none;
  }
}

/// A Go Fish bot. It only uses what everyone at the table can see: who
/// asked for what, who handed cards over, lucky catches shown, books.
/// - Easy: a sloppy player: chases the rank it holds most, asking again
///   even after a "go fish"; at a bigger table it sometimes remembers the
///   last few asks.
/// - Normal: remembers the last round or so of asks ("Finn asked for 7s,
///   so Finn has 7s") and goes after them.
/// - Hard: remembers as long (longer with two or three players), and works
///   out who most likely holds what from the cards unaccounted for, going
///   for the ranks it nearly has a book of and not giving its hand away.
/// - Extra Hard: plays every ask out in its head ([FishThink]).
class FishBot {
  FishBot({required this.me, required this.difficulty, required this.rng});

  final int me;
  final Difficulty difficulty;
  final Random rng;

  /// How many asks back a bot remembers. Tuned with tool/balance/fish.dart:
  /// at a big table memory is worth far more, so the levels sit closer.
  static int memory(Difficulty d, int players) => switch (d) {
    Difficulty.easy => players == 2 ? 2 : players,
    Difficulty.normal => players == 2 ? 3 : players + 2,
    Difficulty.hard || Difficulty.extraHard => players == 2 ? 1 << 30 : players + (players == 3 ? 3 : 2),
  };

  /// How often Easy acts on what it remembers (else it chases its biggest
  /// set).
  static double easyRecall(int players) => switch (players) {
    2 => 0,
    3 => 0.75,
    _ => 0.8,
  };

  /// Extra Hard's think (the app takes it in steps, see [Thought]).
  Thought<(int, int)> think(GoFish g) => FishThink.think(g, me, rng);

  /// [decide], as a think the app can spread over the wait.
  Thought<(int, int)> thought(GoFish g) =>
      difficulty == Difficulty.extraHard ? think(g) : OnTheSpot(() => decide(g));

  /// (target, rank) to ask for.
  (int, int) decide(GoFish g) {
    if (difficulty == Difficulty.extraHard) return think(g).finish();
    final ranks = g.askable(me).toList()..shuffle(rng);
    final targets = g.targets(me)..shuffle(rng);
    final reads = FishReads(g, me, window: memory(difficulty, g.players));
    if (difficulty.sharp) return _best(g, reads, ranks, targets);
    // Most copies first.
    ranks.sort((a, b) => g.count(me, b).compareTo(g.count(me, a)));
    if (difficulty == Difficulty.easy && rng.nextDouble() >= easyRecall(g.players)) {
      return (targets.first, ranks.first);
    }

    // Someone is known to hold a rank I have: ask them.
    for (final r in ranks) {
      for (final t in targets) {
        if (reads.has(t, r)) return (t, r);
      }
    }
    // Otherwise a rank I hold, from whoever isn't known to lack it.
    final rank = ranks[rng.nextInt(ranks.length)];
    final options = targets.where((t) => !reads.lacks(t, rank)).toList();
    return ((options.isEmpty ? targets : options).first, rank);
  }

  /// Hard: the likeliest catch, weighted towards ranks it holds more of,
  /// and away from showing a rank the table doesn't know it has.
  (int, int) _best(GoFish g, FishReads reads, List<int> ranks, List<int> targets) {
    var best = (targets.first, ranks.first);
    var bestScore = double.negativeInfinity;
    for (final r in ranks) {
      final mine = g.count(me, r);
      for (final t in targets) {
        final p = reads.chance(t, r);
        final score = p * (1 + 0.25 * mine) - (reads.shown(r) ? 0 : 0.3 * (1 - p));
        if (score > bestScore) {
          bestScore = score;
          best = (t, r);
        }
      }
    }
    return best;
  }
}
