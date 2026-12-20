import 'dart:math';

import '../difficulty.dart';
import 'mahjong.dart';

/// A Mahjong bot. It throws the tile that leaves its hand closest to
/// ready (shanten), then the one that leaves the most tiles that would
/// help (Normal and Hard); it keeps pairs of dragons and its own winds,
/// which score. It calls a pung, kong or chow when that brings the hand
/// closer, always takes a win, and (Hard) late in a hand throws tiles
/// already out when someone looks close.
class MahjongBot {
  MahjongBot({required this.difficulty, required Random rng}) : _rng = rng;

  final Difficulty difficulty;
  final Random _rng;

  /// The move for [p] on their turn: a win, a kong or a discard.
  Map<String, Object?> turn(Mahjong g, int p) {
    if (g.canSelfDraw(p)) return {'k': 'w', 'p': p};
    final hand = g.concealed[p];
    final m = g.melds[p].length;
    final now = _bestAfterDiscard(g, p, hand, m).$2;
    for (final t in g.kongOptions(p)) {
      final added = g.melds[p].any((x) => x.kind == MeldKind.pung && x.tile == t);
      final rest = [...hand];
      if (added) {
        rest.remove(t);
        if (shanten(rest, m) <= now) return {'k': 'g', 'p': p, 't': t};
      } else {
        rest.removeWhere((x) => x == t);
        if (shanten(rest, m + 1) <= now) return {'k': 'g', 'p': p, 't': t};
      }
    }
    return {'k': 'd', 'p': p, 't': _bestAfterDiscard(g, p, hand, m).$1};
  }

  /// What [p] calls on the discard on offer (null: pass).
  Claim? claim(Mahjong g, int p) {
    final options = g.claimOptions(p);
    if (options.isEmpty) return null;
    if (options.contains(const Claim.win())) return const Claim.win();
    final t = g.discard!;
    final hand = g.concealed[p];
    final m = g.melds[p].length;
    final before = shanten(hand, m);
    final value = _valueHonour(g, p, t);
    Claim? best;
    var bestAfter = 99;
    for (final c in options) {
      final rest = [...hand];
      final int after;
      switch (c.kind) {
        case ClaimKind.kong:
          // Three already a set: a fourth is a free extra tile.
          rest.removeWhere((x) => x == t);
          after = shanten(rest, m + 1);
          if (after > before) continue;
        case ClaimKind.pung:
          rest
            ..remove(t)
            ..remove(t);
          after = _bestAfterDiscard(g, p, rest, m + 1).$2;
          if (after >= before && !(value && after == before)) continue;
        case ClaimKind.chow:
          final low = c.chow!;
          for (final x in [low, low + 1, low + 2]) {
            if (x != t) rest.remove(x);
          }
          after = _bestAfterDiscard(g, p, rest, m + 1).$2;
          if (after >= before) continue;
          // Hard keeps a closed hand that's nearly there (it scores more).
          if (difficulty == Difficulty.hard && m == 0 && before <= 1) continue;
        case ClaimKind.win:
          continue;
      }
      // Lower is better; on a tie a kong, then a pung, beats a chow.
      if (best == null || after < bestAfter || (after == bestAfter && c.kind.index > best.kind.index)) {
        (best, bestAfter) = (c, after);
      }
    }
    // Easy sometimes misses a call.
    if (best != null && difficulty == Difficulty.easy && _rng.nextDouble() < 0.25) return null;
    return best;
  }

  /// A dragon, or the round or the bot's own wind: a pung of it scores.
  bool _valueHonour(Mahjong g, int p, int t) =>
      isDragon(t) || t == windTile(g.seatWind(p)) || t == windTile(g.roundWind);

  /// The suit [p]'s hand is mostly in (with honours), if a flush looks
  /// on: 9 or more of its tiles and melds, and no meld in another suit.
  MjSuit? _flushSuit(Mahjong g, int p, List<int> hand) {
    final all = [...hand, for (final m in g.melds[p]) ...m.tiles];
    final bySuit = [0, 0, 0];
    for (final t in all) {
      if (isSuited(t)) bySuit[t ~/ 9]++;
    }
    final honours = all.where(isHonor).length;
    final top = bySuit.indexOf(bySuit.reduce(max));
    if (bySuit[top] + honours < 9 || bySuit[top] + honours < all.length - 4) return null;
    final suit = MjSuit.values[top];
    if (g.melds[p].any((m) => isSuited(m.tile) && suitOf(m.tile) != suit)) return null;
    return suit;
  }

  /// The tile to throw from [hand] (one too many) and the shanten it leaves.
  (int, int) _bestAfterDiscard(Mahjong g, int p, List<int> hand, int m) {
    final counts = countsOf(hand);
    final seen = countsOf([...g.visibleTo(p), ...hand]);
    final late = g.live < 24;
    final danger = late && [for (var q = 0; q < 4; q++) q != p && g.melds[q].length >= 2].any((x) => x);
    final flush = difficulty == Difficulty.hard ? _flushSuit(g, p, hand) : null;
    int? bestTile;
    var bestShanten = 99;
    var bestScore = double.negativeInfinity;
    final options = <(int, int)>[];
    for (var t = 0; t < mjKinds; t++) {
      if (counts[t] == 0) continue;
      counts[t]--;
      final s = shantenOf(counts, m);
      var score = -s * 1000.0;
      if (difficulty != Difficulty.easy) {
        // Tiles that would bring it closer, by how many are left.
        var ways = 0;
        for (var x = 0; x < mjKinds; x++) {
          final left = 4 - seen[x];
          if (left <= 0) continue;
          counts[x]++;
          if (shantenOf(counts, m) < s) ways += left;
          counts[x]--;
        }
        score += ways * 4;
      }
      // Keep pairs and better of tiles that score.
      if (_valueHonour(g, p, t) && counts[t] >= 1) score -= 30;
      // Lone honours and ends go first.
      if (counts[t] == 0) {
        if (isHonor(t)) score += _valueHonour(g, p, t) ? 4 : 12;
        if (isTerminal(t)) score += 6;
      }
      // Hard leans into a flush (3 fan or more) when the hand's mostly one
      // suit: other suits go first.
      if (flush != null && isSuited(t) && suitOf(t) != flush) score += 70;
      if (difficulty == Difficulty.hard && danger) {
        // Safer: tiles already out (fewer left to wait on).
        score += seen[t] * 25.0;
      }
      if (difficulty == Difficulty.easy) score += _rng.nextDouble() * 30;
      counts[t]++;
      options.add((t, s));
      if (score > bestScore) {
        bestScore = score;
        bestTile = t;
        bestShanten = s;
      }
    }
    // Easy now and then throws something odd.
    if (difficulty == Difficulty.easy && _rng.nextDouble() < 0.12 && options.length > 1) {
      final pick = options[_rng.nextInt(options.length)];
      return pick;
    }
    return (bestTile!, bestShanten);
  }
}
