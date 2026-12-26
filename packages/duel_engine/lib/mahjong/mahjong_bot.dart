import 'dart:math';

import '../difficulty.dart';
import 'mahjong.dart';
import 'mahjong_think.dart';

/// A line a hand could go for: one way of filling it in, how many tiles
/// away it is, and a score (lower is better: the distance, how scarce the
/// missing tiles are, a little for what it pays).
class MjTarget {
  const MjTarget(this.instance, this.distance, this.score);

  final CardInstance instance;
  final int distance;
  final double score;

  CardLine get line => instance.line;
}

/// The hands of [card] closest to a hand, best first ([take] of them, one
/// per way of filling a line in). [counts]: the kinds held (not exposed),
/// [exposed]: the groups laid down, [unseen]: how many of each kind are
/// still out there ([Mahjong.unseenBy]; null: a full set less the hand).
/// Lines that need more of a tile than is left are dropped.
List<MjTarget> rankTargets(
  MjCard card,
  List<int> counts,
  List<Exposure> exposed, {
  List<int>? unseen,
  int take = 5,
}) {
  final left = unseen ?? [for (var k = 0; k < mjKinds; k++) copiesOf(k) - counts[k]];
  final out = <MjTarget>[];
  var worst = double.infinity;
  for (final i in card.instances) {
    final d = i.distance(counts, exposed);
    if (d >= mjNever) continue;
    if (out.length >= take && d > worst + 0.01) continue;
    // What's missing against what's left: a pair's tiles must still be
    // out there; a group can make do with jokers.
    var scarce = 0.0;
    var jokersNeeded = 0;
    var dead = false;
    for (final x in i.needs) {
      if (exposed.isNotEmpty && exposed.any((e) => e.kind == x.kind)) continue;
      final missing = x.count - counts[x.kind];
      if (missing <= 0) continue;
      final there = left[x.kind];
      if (x.group) {
        if (missing > there) jokersNeeded += missing - there;
        scarce += 0.25 * missing / (there + 1);
      } else {
        if (missing > there) {
          dead = true;
          break;
        }
        scarce += 0.5 * missing / (there + 0.5);
      }
    }
    if (dead || jokersNeeded > counts[mjJoker] + left[mjJoker]) continue;
    final score =
        d + scarce + (i.line.concealed ? 0.4 : 0) + (i.line.pairsOnly ? 0.6 : 0) - i.line.value / 250;
    out.add(MjTarget(i, d, score));
    if (out.length > take * 3) {
      out.sort((a, b) => a.score.compareTo(b.score));
      out.removeRange(take, out.length);
      worst = out.last.score;
    }
  }
  out.sort((a, b) => a.score.compareTo(b.score));
  if (out.length > take) out.removeRange(take, out.length);
  return out;
}

/// How much each kind held is worth keeping for [targets] (0: no target
/// wants this copy; higher: the better targets do). [counts] as held now.
List<double> keepValues(List<MjTarget> targets, List<int> counts) {
  final keep = List.filled(mjKinds, 0.0);
  if (targets.isEmpty) return keep;
  final best = targets.first.score;
  for (final t in targets) {
    final w = exp(-1.3 * (t.score - best));
    var groups = false;
    for (final x in t.instance.needs) {
      if (x.group) groups = true;
      final have = counts[x.kind];
      if (have == 0) continue;
      // Every copy held is wanted; one too many and a copy can go.
      if (have <= x.count) keep[x.kind] += w * (x.group ? 1.0 : 1.25);
    }
    if (groups) keep[mjJoker] += w * 1.5;
  }
  return keep;
}

/// A Mahjong bot. It reads the card for the lines closest to its hand,
/// keeps what the best of them want and throws the rest; passes its
/// spares in the Charleston (blind when it likes its hand); calls a
/// discard when that brings an exposed line closer; takes jokers from
/// exposures when it holds the real tile; always takes Mahjong. Hard also
/// holds back tiles that fit what others have exposed. Extra Hard draws
/// the rest of the hand in its head ([MjOutlook]) to see which tile it
/// can best do without.
class MahjongBot {
  MahjongBot({required this.difficulty, required Random rng}) : _rng = rng;

  final Difficulty difficulty;
  final Random _rng;

  int get _breadth => switch (difficulty) {
    Difficulty.easy => 2,
    Difficulty.normal => 3,
    Difficulty.hard || Difficulty.extraHard => 6,
  };

  /// How often it throws (or passes) a tile without thinking.
  double get _slips => switch (difficulty) {
    Difficulty.easy => 0.025,
    Difficulty.normal => 0.012,
    Difficulty.hard || Difficulty.extraHard => 0,
  };

  bool get _extra => difficulty == Difficulty.extraHard;

  /// How many ways of filling the card in Extra Hard keeps an eye on.
  static int eyes = 70;

  /// How many times it draws the rest of the hand out.
  static int deals = 60;

  /// What the danger of a tile weighs against how much it slows the hand.
  static double care = 0.06;

  MjOutlook _outlook(Mahjong g, int p, [List<int>? counts, List<Exposure>? exposed]) => MjOutlook(
    [
      for (final t in rankTargets(
        g.card,
        counts ?? countsOf(g.concealed[p]),
        exposed ?? g.exposed[p],
        unseen: g.unseenBy(p),
        take: eyes,
      ))
        t.instance,
    ],
    g.unseenBy(p),
    _rng,
    samples: deals,
  );

  String? _key;
  List<MjTarget> _targets = const [];

  /// Easy picks a line and stays with it (a beginner's tunnel vision)
  /// until another is two tiles closer: the hand and the line.
  (int, CardInstance)? _stuck;

  /// The lines [p] is going for now, best first.
  List<MjTarget> targets(Mahjong g, int p) {
    final key = '${g.hand}|$p|${g.concealed[p].join(',')}|${g.exposed[p].length}|${g.discards.length ~/ 6}';
    if (key == _key) return _targets;
    _key = key;
    final counts = countsOf(g.concealed[p]);
    var ts = rankTargets(g.card, counts, g.exposed[p], unseen: g.unseenBy(p), take: _breadth);
    if (difficulty == Difficulty.easy && ts.isNotEmpty) {
      final stuck = _stuck;
      if (stuck != null && stuck.$1 == g.hand && !g.passingPhase) {
        final d = stuck.$2.distance(counts, g.exposed[p]);
        if (d < mjNever && d <= ts.first.distance + 1) ts = [MjTarget(stuck.$2, d, d.toDouble())];
      }
      ts = [ts.first];
      _stuck = (g.hand, ts.first.instance);
    }
    return _targets = ts;
  }

  /// [p]'s tiles (not jokers), the least wanted first, with how much each
  /// is wanted.
  List<(int, double)> _spares(Mahjong g, int p) {
    final counts = countsOf(g.concealed[p]);
    final ts = targets(g, p);
    final hand = [...g.concealed[p]]..removeWhere(isJoker);
    final out = <(int, double)>[];
    // One at a time: passing a tile changes what its twin is worth.
    while (hand.isNotEmpty) {
      final keep = keepValues(ts, counts);
      var best = 0;
      var least = double.infinity;
      for (final (i, t) in hand.indexed) {
        final v = _rng.nextDouble() < _slips ? -1.0 : keep[kindOf(t)] + _rng.nextDouble() * 0.01;
        if (v < least) (best, least) = (i, v);
      }
      final t = hand.removeAt(best);
      counts[kindOf(t)]--;
      out.add((t, least));
    }
    return out;
  }

  /// The tiles [p] passes from its rack in the Charleston: three, or fewer
  /// when a blind pass is allowed and it wants to keep more.
  List<int> passTiles(Mahjong g, int p) {
    final spares = _spares(g, p);
    var n = min(3, spares.length);
    if (g.blindAllowed && difficulty != Difficulty.easy) {
      n = min(n, spares.where((s) => s.$2 < 0.7).length);
    }
    if (_extra) {
      // What the hand does best without, one after the other.
      final outlook = _outlook(g, p);
      final counts = countsOf(g.concealed[p]);
      final hand = [...g.concealed[p]]..removeWhere(isJoker);
      final out = <int>[];
      while (out.length < n) {
        final v = outlook.without(counts, g.exposed[p]);
        final t = hand.reduce((a, b) => v[kindOf(b)]! > v[kindOf(a)]! ? b : a);
        hand.remove(t);
        counts[kindOf(t)]--;
        out.add(t);
      }
      return out;
    }
    return [for (final s in spares.take(n)) s.$1];
  }

  /// Whether [p] is for going on with the second Charleston.
  bool goOn(Mahjong g, int p) {
    if (difficulty == Difficulty.easy) return true;
    final best = targets(g, p).firstOrNull;
    if (best != null && best.distance <= 3) return false;
    return _spares(g, p).where((s) => s.$2 < 0.7).length >= 3;
  }

  /// How many tiles [p] would swap in the courtesy pass.
  int courtesyWant(Mahjong g, int p) {
    final spare = _spares(g, p).where((s) => s.$2 < 0.35).length;
    return min(3, difficulty == Difficulty.easy ? _rng.nextInt(spare + 1) : spare);
  }

  /// The tiles [p] passes across in the courtesy pass.
  List<int> courtesyTiles(Mahjong g, int p) => [for (final s in _spares(g, p).take(g.courtesyCount(p))) s.$1];

  /// The move for [p] on their turn: Mahjong, a joker exchange, or a
  /// discard.
  Map<String, Object?> turn(Mahjong g, int p) {
    if (g.canDeclare(p)) return {'k': 'w', 'p': p};
    final ts = targets(g, p);
    final counts = countsOf(g.concealed[p]);
    for (final (seat, index) in g.exchangeOptions(p)) {
      // Unless the best line wants the real tile as a pair or single.
      final kind = g.exposed[seat][index].kind;
      final best = ts.firstOrNull?.instance;
      if (best != null && !best.groupOf(kind) && best.needOf(kind) >= counts[kind]) continue;
      if (difficulty == Difficulty.easy && _rng.nextDouble() < 0.6) continue;
      return {'k': 'j', 'p': p, 's': seat, 'e': index};
    }
    return {'k': 'd', 'p': p, 't': _discard(g, p, ts, counts)};
  }

  /// The tile [p] would throw now.
  int spare(Mahjong g, int p) => _discard(g, p, targets(g, p), countsOf(g.concealed[p]));

  int _discard(Mahjong g, int p, List<MjTarget> ts, List<int> counts) {
    final keep = keepValues(ts, counts);
    final hot = difficulty.sharp ? _hot(g, p) : null;
    final unseen = g.unseenBy(p);
    if (_extra) {
      final v = _outlook(g, p).without(counts, g.exposed[p]);
      double worth(int t) {
        final k = kindOf(t);
        return v[k]! -
            care * (hot?[k] ?? 0) -
            keep[k] * 0.002 -
            (k == mjJoker ? 0.01 : 0) -
            unseen[k] * 0.0002;
      }

      return g.concealed[p].reduce((a, b) => worth(b) > worth(a) ? b : a);
    }
    int? pick;
    var least = double.infinity;
    for (final t in g.concealed[p]) {
      final k = kindOf(t);
      var v = keep[k];
      // A joker nobody wants is still the last thing to throw.
      if (k == mjJoker) v += 0.3;
      if (hot != null) v += hot[k];
      // Among equals: the one with the fewest left out there (the least
      // use to anyone), and Easy wobbles.
      v += unseen[k] * 0.004;
      v += _rng.nextDouble() * 0.002;
      if (v < least) (pick, least) = (t, v);
    }
    // A slip: any tile but a joker.
    if (_rng.nextDouble() < _slips) {
      final any = [
        for (final t in g.concealed[p])
          if (!isJoker(t)) t,
      ];
      if (any.isNotEmpty) return any[_rng.nextInt(any.length)];
    }
    return pick!;
  }

  /// Hard: how much each kind would help the others, from what they've
  /// exposed (two groups or more: their hand can be read).
  List<double>? _hot(Mahjong g, int p) {
    List<double>? hot;
    for (var q = 0; q < 4; q++) {
      if (q == p || g.exposed[q].length < 2) continue;
      final fits = [
        for (final i in g.card.instances)
          if (i.fits(g.exposed[q])) i,
      ];
      if (fits.isEmpty || fits.length > 40) continue;
      hot ??= List.filled(mjKinds, 0.0);
      final each = 0.45 * (g.exposed[q].length - 1) / fits.length;
      for (final i in fits) {
        for (final x in i.needs) {
          if (!g.exposed[q].any((e) => e.kind == x.kind)) hot[x.kind] += each;
        }
      }
    }
    return hot;
  }

  /// Extra Hard: an exposure when the hand is better off for it than
  /// waiting its turn.
  MjCall? _calls(Mahjong g, int p, int t) {
    final kind = kindOf(t);
    MjCall? pick;
    var most = -1.0;
    for (final size in g.exposeSizes(p, kind)) {
      final counts = countsOf(g.concealed[p]);
      if (pick == null) most = _outlook(g, p).worth(counts, g.exposed[p]) * 1.02;
      var need = size - 1;
      final real = min(need, counts[kind]);
      counts[kind] -= real;
      need -= real;
      counts[mjJoker] -= need;
      final after = [...g.exposed[p], Exposure(kind, List.filled(size, t))];
      final v = _outlook(g, p, counts, after).without(counts, after).values.fold(0.0, max);
      if (v > most) (most, pick) = (v, MjCall.expose(size));
    }
    return pick;
  }

  /// What [p] calls on the discard on offer (null: pass).
  MjCall? claim(Mahjong g, int p) {
    final t = g.discard;
    if (t == null || isJoker(t)) return null;
    final ts = targets(g, p);
    if (ts.isEmpty) return null;
    final kind = kindOf(t);
    if (ts.any((x) => x.distance <= 1) && g.made(p, withTile: t) != null) return const MjCall.mahjong();
    if (_extra) return _calls(g, p, t);
    final best = ts.first;
    if (best.line.concealed) return null;
    // For the line it's going for (or one as good), and only if the hand
    // is closer for it.
    for (final target in ts.take(2)) {
      if (target.score > best.score + 0.5) break;
      final i = target.instance;
      if (i.line.concealed || !i.groupOf(kind)) continue;
      final size = i.needOf(kind);
      if (!g.exposeSizes(p, kind).contains(size)) continue;
      // As the call would leave things: real tiles first, then jokers.
      final counts = countsOf(g.concealed[p]);
      var need = size - 1;
      final real = min(need, counts[kind]);
      counts[kind] -= real;
      need -= real;
      counts[mjJoker] -= need;
      final after = i.distance(counts, [...g.exposed[p], Exposure(kind, List.filled(size, t))]);
      if (after >= target.distance) continue;
      if (difficulty == Difficulty.easy && _rng.nextDouble() < 0.4) return null;
      return MjCall.expose(size);
    }
    return null;
  }
}

/// Why [p] might expose a group of [size] with the discard on offer in [g]:
/// the line it's for, how far off the hand would be, and whether that's one
/// of [pins] (line ids). Null: it wouldn't help (no line gets closer).
({CardLine line, int away, bool pinned})? callHelps(
  Mahjong g,
  int p,
  int size, {
  Iterable<String> pins = const [],
}) {
  final t = g.discard!;
  final kind = kindOf(t);
  final counts = countsOf(g.concealed[p]);
  var now = mjNever;
  for (final i in g.card.instances) {
    now = min(now, i.distance(counts, g.exposed[p]));
  }
  // As the call would leave things: real tiles first, then jokers.
  var need = size - 1;
  final real = min(need, counts[kind]);
  counts[kind] -= real;
  need -= real;
  counts[mjJoker] -= need;
  final after = [...g.exposed[p], Exposure(kind, List.filled(size, t))];
  for (final id in pins) {
    final line = g.card.byId[id];
    if (line == null) continue;
    final (i, d) = g.card.closest(line, counts, after);
    if (d < mjNever && i.needOf(kind) == size) return (line: line, away: d, pinned: true);
  }
  var best = mjNever;
  CardLine? line;
  for (final i in g.card.instances) {
    if (i.line.concealed || !i.groupOf(kind) || i.needOf(kind) != size) continue;
    final d = i.distance(counts, after);
    if (d < best) (best, line) = (d, i.line);
  }
  return line == null || best > now ? null : (line: line, away: best, pinned: false);
}

/// The calls on the discard worth asking [p] about: Mahjong always, an
/// exposure when it helps ([callHelps]).
List<MjCall> worthAsking(Mahjong g, int p, {Iterable<String> pins = const []}) => [
  for (final c in g.claimOptions(p))
    if (c.mahjong || callHelps(g, p, c.size, pins: pins) != null) c,
];

/// Plays whatever comes next in [g] with [bots] in every seat ([bots]
/// may hold nulls for seats someone else plays: then the step stops there
/// and false comes back). For bot-only games and for finishing the
/// Charleston for a player who skips it.
bool botStep(Mahjong g, List<MahjongBot?> bots) {
  switch (g.phase) {
    case MjPhase.passing:
      if (bots.contains(null)) return false;
      g.pass([for (var p = 0; p < 4; p++) bots[p]!.passTiles(g, p)]);
    case MjPhase.voting:
      if (bots.contains(null)) return false;
      g.vote([for (var p = 0; p < 4; p++) bots[p]!.goOn(g, p)]);
    case MjPhase.courtesy:
      if (bots.contains(null)) return false;
      g.courtesyWants([for (var p = 0; p < 4; p++) bots[p]!.courtesyWant(g, p)]);
    case MjPhase.courtesyPass:
      if (bots.contains(null)) return false;
      g.courtesyTiles([for (var p = 0; p < 4; p++) bots[p]!.courtesyTiles(g, p)]);
    case MjPhase.turn:
      final bot = bots[g.turn];
      if (bot == null) return false;
      g.apply(bot.turn(g, g.turn));
    case MjPhase.claims:
      if (bots.contains(null)) return false;
      g.resolve({
        for (var p = 0; p < 4; p++)
          if (p != g.discarder) p: ?bots[p]!.claim(g, p),
      });
    case MjPhase.handOver:
      g.nextHand();
    case MjPhase.over:
      return false;
  }
  return true;
}
