import 'dart:math';

import '../difficulty.dart';
import '../study.dart';
import '../thought.dart';
import 'liars.dart';
import 'liars_think.dart';

/// How a bot plays its cup.
enum LiarsStyle {
  /// Bids what it can see; calls early.
  cautious,

  /// Pushes the bid up and dares you to call.
  bold,

  /// Bids faces it hasn't got, to send you the wrong way.
  bluffer,
}

/// A bot's turn: a raise, or a call.
class LiarsMove {
  LiarsMove.raise(LiarsBid this.bid) : call = null;
  LiarsMove.call(LiarsCall this.call) : bid = null;

  final LiarsBid? bid;
  final LiarsCall? call;

  /// How long it seems to think (0..1 of its range): bots give themselves
  /// away a little (Easy ones a lot) by taking longer when they bluff.
  double tempo = 0.5;

  Map<String, Object?> toJson() => bid != null
      ? {'kind': 'bid', ...bid!.toJson(), 'tempo': (tempo * 100).round()}
      : {'kind': call!.name, 'tempo': (tempo * 100).round()};
}

/// What a bot remembers of each player: how often their bids held up when
/// called. A liar's bids count for less.
class LiarsReads {
  LiarsReads(int players) : held = List.filled(players, 0), caught = List.filled(players, 0);

  final List<int> held, caught;

  /// How far to trust [p]'s bids (0.3 .. 1).
  double trust(int p) {
    final n = held[p] + caught[p];
    if (n == 0) return 0.75;
    return (0.3 + 0.7 * (held[p] + 1) / (n + 2)).clamp(0.3, 1.0);
  }

  void saw(LiarsReveal r) {
    if (r.call != LiarsCall.liar) return;
    if (r.bidStood) {
      held[r.bidder]++;
    } else {
      caught[r.bidder]++;
    }
  }

  Map<String, Object?> toJson() => {'held': held, 'caught': caught};
  static LiarsReads fromJson(Map<Object?, Object?>? j, int players) {
    final r = LiarsReads(players);
    if (j == null) return r;
    for (final (i, v) in ((j['held'] as List?) ?? const []).indexed) {
      if (i < players) r.held[i] = v as int;
    }
    for (final (i, v) in ((j['caught'] as List?) ?? const []).indexed) {
      if (i < players) r.caught[i] = v as int;
    }
    return r;
  }
}

/// Decides a bot's turn from what it can know: its own cup, how many dice
/// are out, and the bids so far. Bots read the others' bids as hints about
/// their cups (trusting liars less; Hard bots fully, Normal less, Easy
/// least); Normal and Hard bots call "spot on" when the count looks likely
/// to be just right. Easy bots go more by feel, and give away their bluffs
/// by thinking longer. Extra Hard plays the round out in its head
/// ([LiarsThink]).
class LiarsBot {
  LiarsBot({
    required this.me,
    required this.difficulty,
    required this.style,
    Random? rng,
    LiarsReads? reads,
    this.study,
    this.studied = 0,
  }) : _rng = rng ?? Random(),
       reads = reads ?? LiarsReads(8);

  final int me;
  final Difficulty difficulty;
  final LiarsStyle style;
  final LiarsReads reads;
  final Random _rng;

  /// Extra Hard: what's known of how seat [studied] plays, from games
  /// before this one.
  final StudyNotes? study;
  final int studied;

  /// The chance [b] is true as this bot sees it, using the others' bids as
  /// hints. With [exact], the chance the count is just right (spot on).
  double believe(LiarsGame g, LiarsBid b, {bool exact = false}) {
    final dist = _unseen(g, b.face);
    final need = b.count - g.mine(me, b.face);
    if (exact) return need < 0 || need >= dist.length ? 0 : dist[need];
    if (need <= 0) return 1;
    var sum = 0.0;
    for (var k = need; k < dist.length; k++) {
      sum += dist[k];
    }
    return sum.clamp(0.0, 1.0);
  }

  /// How far this bot reads the others' bids as hints about their cups:
  /// 1 = as much as bots' bids really say (measured over bot games: about
  /// 0.35 + 0.09 per die in the cup extra matching dice for a first bid on
  /// a face, 0.45 + 0.17 per die when they come back to it). Normal bots
  /// read about two thirds of it, Easy bots less (a third heads-up).
  double _hintWeight(LiarsGame g) => switch (difficulty) {
    Difficulty.easy => _bySize(g, 0.35, 0.85),
    Difficulty.normal => 0.65,
    Difficulty.hard || Difficulty.extraHard => _bySize(g, 1.0, 0.9),
  };

  /// [two] heads-up, [six] at a full table, in between for the rest: skill
  /// tells more the more players there are (you have to outlast them all),
  /// so the levels sit closer together at a big table.
  static double _bySize(LiarsGame g, double two, double six) =>
      two + (six - two) * ((g.players - 2) / 4).clamp(0.0, 1.0);

  /// The chances of 0, 1, 2, ... matches for [face] among the dice this bot
  /// can't see. Each unseen die matches with the face's odds, raised for
  /// players who bid that face (more when they came back to it, less for
  /// players whose bids have been caught: trust 0.75 is someone not yet
  /// seen).
  List<double> _unseen(LiarsGame g, int face) {
    final base = g.faceChance(face);
    var dist = [1.0];
    for (var q = 0; q < g.players; q++) {
      if (q == me || !g.isIn(q)) continue;
      var times = 0;
      for (final (p, bid) in g.bids) {
        if (p == q && bid.face == face) times++;
      }
      final k = g.counts[q];
      // Extra matching dice a bid on the face points to (more from a big
      // cup, and more when they came back to it), shared over their cup.
      final extra = times == 0 ? 0.0 : (times == 1 ? 0.35 + 0.09 * k : 0.45 + 0.17 * k);
      final hint = extra * _hintWeight(g) * reads.trust(q) / 0.75 / (k * (1 - base));
      final chance = base + (1 - base) * hint.clamp(0.0, 0.85);
      for (var d = 0; d < k; d++) {
        final next = List.filled(dist.length + 1, 0.0);
        for (var i = 0; i < dist.length; i++) {
          next[i] += dist[i] * (1 - chance);
          next[i + 1] += dist[i] * chance;
        }
        dist = next;
      }
    }
    return dist;
  }

  double get _callBelow => switch (style) {
    LiarsStyle.cautious => 0.45,
    LiarsStyle.bold => 0.3,
    LiarsStyle.bluffer => 0.38,
  };

  double get _bluffRate => switch (style) {
    LiarsStyle.cautious => 0.05,
    LiarsStyle.bold => 0.15,
    LiarsStyle.bluffer => 0.32,
  };

  double _noise(LiarsGame g) => switch (difficulty) {
    Difficulty.easy => _bySize(g, 0.18, 0.12),
    Difficulty.normal => 0.08,
    Difficulty.hard || Difficulty.extraHard => 0.03,
  };

  /// Extra Hard's think (the app takes it in steps, see [Thought]).
  Thought<LiarsMove> think(LiarsGame g) => Said(
    LiarsThink.think(g, me, _rng, reads, study: study, studied: studied),
    (m) => m..tempo = 0.25 + _rng.nextDouble() * 0.5,
  );

  LiarsMove decide(LiarsGame g) {
    if (difficulty == Difficulty.extraHard) return think(g).finish();
    final standing = g.bid;
    double jitter() => (_rng.nextDouble() * 2 - 1) * _noise(g);
    // Raise: the most believable bid one or two steps up, leaning towards
    // faces in our own cup.
    final options = <(LiarsBid, double)>[];
    for (var face = g.rules.lowFace; face <= 6; face++) {
      final low = g.lowest(face);
      if (low == null) continue;
      for (final b in [low, LiarsBid(low.count + 1, face)]) {
        if (!g.beats(b)) continue;
        options.add((b, believe(g, b) + g.mine(me, face) * 0.02 + jitter()));
      }
    }
    options.sort((a, b) => b.$2.compareTo(a.$2));
    final best = options.isEmpty ? 0.0 : options.first.$2;
    if (standing != null) {
      final odds = believe(g, standing) + jitter();
      // Spot on: only when the count looks just right (it's a gamble).
      if (g.rules.spotOn && g.counts[me] < g.rules.dice && difficulty != Difficulty.easy) {
        final exact = believe(g, standing, exact: true);
        if (exact > (difficulty.sharp ? 0.4 : 0.5) && exact > 1 - odds) {
          return LiarsMove.call(LiarsCall.spotOn)..tempo = 0.7;
        }
      }
      // Call when the bid is less likely than what we'd say instead
      // (Easy bots just go by a feeling).
      // Calling loses if the bid's true; raising loses if ours is false and
      // gets called. Call when the first is the smaller risk.
      final lean = switch (style) {
        LiarsStyle.cautious => 0.05,
        LiarsStyle.bold => -0.05,
        LiarsStyle.bluffer => 0.0,
      };
      // (At a big table, Easy bots smell a lie in the long bids sooner.)
      final bar = difficulty == Difficulty.easy
          ? _callBelow * _bySize(g, 1, 1.15)
          : ((1 - best) + lean + 0.05).clamp(0.2, 0.55);
      if (odds < bar || options.isEmpty) {
        return LiarsMove.call(LiarsCall.liar)..tempo = 0.3 + _rng.nextDouble() * 0.3;
      }
    }
    if (options.isEmpty) return LiarsMove.call(LiarsCall.liar)..tempo = 0.8;
    var (pick, odds) = options.first;
    var bluff = false;
    // A bluff: a face we don't hold that's still plausible, to point the
    // table the wrong way (the bold push the count instead).
    if (_rng.nextDouble() < _bluffRate) {
      final lies = options.where((o) => g.mine(me, o.$1.face) == 0 && o.$2 > 0.3).toList();
      if (lies.isNotEmpty) {
        (pick, odds) = lies[_rng.nextInt(lies.length)];
        bluff = true;
      } else if (style == LiarsStyle.bold) {
        pick = LiarsBid(pick.count + 1, pick.face);
        bluff = g.beats(pick);
        if (!bluff) pick = options.first.$1;
      }
    }
    final tell = switch (difficulty) {
      Difficulty.easy => 0.45,
      Difficulty.normal => 0.2,
      Difficulty.hard || Difficulty.extraHard => 0.0,
    };
    final tempo = (0.25 + _rng.nextDouble() * 0.4 + (bluff ? tell : 0) + (1 - odds) * 0.15).clamp(0.0, 1.0);
    return LiarsMove.raise(pick)..tempo = tempo;
  }
}
