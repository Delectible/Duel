import 'dart:math';

import '../cards.dart';
import 'crazy_eights.dart';

/// Hard's look-ahead: for each move it could make, deal the cards it can't
/// see at random (only from what the table knows: its own hand, the
/// discards, everyone's hand size, the suits each player drew on) and play
/// the game out quickly a few times; the move that wins most often is
/// played. It never looks at anyone else's cards or the draw pile's order.
class EightsSearch {
  EightsSearch({required this.rng, this.samples = 100});

  final Random rng;

  /// Guessed deals per move.
  final int samples;

  /// The best of [moves]: a card (with the suit named after an eight), or
  /// no card = keep the card just drawn and pass.
  ({PlayingCard? card, Suit? suit}) best(
    CrazyEights g,
    int me,
    List<({PlayingCard? card, Suit? suit})> moves,
  ) {
    final wins = List.filled(moves.length, 0.0);
    final reads = EightsReads(g);
    for (var s = 0; s < samples; s++) {
      final deal = _guess(g, me, reads);
      for (var i = 0; i < moves.length; i++) {
        final sim = _Sim.from(g, deal, rng);
        final m = moves[i];
        if (m.card == null) {
          sim.pass();
        } else {
          sim.playFor(me, m.card!.id, m.suit?.index);
        }
        wins[i] += sim.finish(me);
      }
    }
    var bestI = 0;
    for (var i = 1; i < moves.length; i++) {
      if (wins[i] > wins[bestI]) bestI = i;
    }
    return moves[bestI];
  }

  /// A guess at everyone's hands and the draw pile, consistent with what
  /// [me] knows (see [EightsReads]).
  List<List<int>> _guess(CrazyEights g, int me, EightsReads reads) {
    final known = <int>{for (final c in g.hands[me]) c.id, for (final c in g.discard) c.id};
    final unseen = [
      for (var id = 0; id < 52; id++)
        if (!known.contains(id)) id,
    ]..shuffle(rng);
    final hands = <List<int>>[for (var p = 0; p < g.players; p++) []];
    hands[me] = [for (final c in g.hands[me]) c.id];
    // Fill the most telling slots first, each with a card it allows.
    final slots = <(int, int)>[
      for (var k = 1; k < g.players; k++)
        for (final m in reads.slotsFor((me + k) % g.players, g.hands[(me + k) % g.players].length))
          ((me + k) % g.players, m),
    ]..sort((a, b) => _bits(b.$2).compareTo(_bits(a.$2)));
    for (final (p, mask) in slots) {
      var pick = -1;
      for (var i = 0; i < unseen.length; i++) {
        if (unseen[i] >= 0 && EightsReads.allows(mask, unseen[i])) {
          pick = i;
          break;
        }
      }
      if (pick < 0) pick = unseen.indexWhere((c) => c >= 0);
      hands[p].add(unseen[pick]);
      unseen[pick] = -1;
    }
    hands.add([
      for (final c in unseen)
        if (c >= 0) c,
    ]); // the draw pile
    return hands;
  }

  static int _bits(int m) {
    var n = 0;
    for (var x = m; x != 0; x &= x - 1) {
      n++;
    }
    return n;
  }
}

/// What the table has shown about each hand, from the public events only.
/// A player who drew a card that didn't fit had nothing of the suit to
/// follow, nothing of the top card's rank and no eight: every card they
/// held then (and the one drawn) is ruled out of those. Cards picked up
/// later aren't. Each card in a hand is a "slot" with what it can't be:
/// bits 0-3 suits, 4-16 ranks 2..14; any bit also rules out eights.
class EightsReads {
  EightsReads(CrazyEights g) {
    final n = g.players;
    // Start: everyone holds unknown cards. Count back from the events.
    final start = List.filled(n, 0);
    final counts = List.filled(n, 0);
    for (final e in g.events) {
      switch (e) {
        case Played(:final player):
          counts[player]--;
        case Drew(:final player):
          counts[player]++;
        default:
      }
    }
    for (var p = 0; p < n; p++) {
      start[p] = g.hands[p].length - counts[p];
      _slots[p] = List.filled(start[p], 0, growable: true);
    }
    // The starter: the first discard, unless the pile has been reshuffled.
    final reshuffled = g.events.any((e) => e is Reshuffled);
    var suit = reshuffled ? -1 : g.discard.first.suit.index;
    var rank = reshuffled ? -1 : g.discard.first.rank;
    final pending = List.filled(n, false);
    for (final e in g.events) {
      switch (e) {
        case Played(:final player, :final card, :final chose):
          if (pending[player]) {
            pending[player] = false;
          } else {
            _remove(player, card.id);
          }
          suit = (chose ?? card.suit).index;
          rank = card.rank;
        case Drew(:final player, :final playable):
          if (playable) {
            pending[player] = true;
          } else {
            var mask = 0;
            if (suit >= 0) mask |= 1 << suit;
            if (rank >= 2 && rank != 8) mask |= 1 << (rank + 2);
            final s = _slots[player]!;
            for (var i = 0; i < s.length; i++) {
              s[i] |= mask;
            }
            s.add(mask);
          }
        case Passed(:final player):
          if (pending[player]) {
            pending[player] = false;
            _slots[player]!.add(0); // kept a card that fitted
          }
        default:
      }
    }
  }

  final Map<int, List<int>> _slots = {};

  /// [player]'s slots, padded or trimmed to [size] (a guess went wrong).
  List<int> slotsFor(int player, int size) {
    final s = [...?_slots[player]];
    while (s.length < size) {
      s.add(0);
    }
    return s.length > size ? s.sublist(0, size) : s;
  }

  /// Can card [id] sit in a slot with [mask]?
  static bool allows(int mask, int id) {
    if (mask == 0) return true;
    final rank = id ~/ 4 + 2;
    if (rank == 8) return false;
    return mask & (1 << (id % 4)) == 0 && mask & (1 << (rank + 2)) == 0;
  }

  void _remove(int player, int id) {
    final s = _slots[player]!;
    if (s.isEmpty) return;
    // The card came from a slot that allows it; take the most telling
    // such slot (what's left then tells less, never wrongly more).
    var best = -1;
    for (var i = 0; i < s.length; i++) {
      if (allows(s[i], id) && (best < 0 || _count(s[i]) > _count(s[best]))) best = i;
    }
    s.removeAt(best < 0 ? 0 : best);
  }

  static int _count(int m) => EightsSearch._bits(m);
}

/// A bare-bones copy of the game for play-outs: cards as ids (rank =
/// id ~/ 4 + 2, suit = id % 4), every player using a simple Normal-style
/// policy.
class _Sim {
  _Sim.from(CrazyEights g, List<List<int>> deal, this.rng)
    : players = g.players,
      hands = [
        for (var p = 0; p < g.players; p++) [...deal[p]],
      ],
      pile = [...deal[g.players]],
      discard = [for (final c in g.discard) c.id],
      suit = g.suit.index,
      turn = g.turn,
      drawn = g.drawn?.id;

  final int players;
  final Random rng;
  final List<List<int>> hands;
  final List<int> pile;
  final List<int> discard;
  int suit;
  int turn;
  int? drawn;
  int? winner;
  var passes = 0;

  static int rankOf(int c) => c ~/ 4 + 2;
  static int suitOf(int c) => c % 4;

  int get topRank => rankOf(discard.last);

  bool fits(int c) => rankOf(c) == 8 || suitOf(c) == suit || (rankOf(c) == topRank && topRank != 8);

  bool get cannotDraw => pile.isEmpty && discard.length <= 1;

  void playFor(int p, int c, int? named) {
    hands[p].remove(c);
    discard.add(c);
    suit = rankOf(c) == 8 ? (named ?? _longSuit(p)) : suitOf(c);
    drawn = null;
    passes = 0;
    if (hands[p].isEmpty) {
      winner = p;
      return;
    }
    turn = (turn + 1) % players;
  }

  void drawFor(int p) {
    if (cannotDraw) {
      pass();
      return;
    }
    if (pile.isEmpty) {
      final keep = discard.removeLast();
      pile.addAll(discard..shuffle(rng));
      discard
        ..clear()
        ..add(keep);
    }
    final c = pile.removeLast();
    hands[p].add(c);
    passes = 0;
    if (fits(c)) {
      drawn = c;
    } else {
      turn = (turn + 1) % players;
    }
  }

  void pass() {
    drawn = null;
    passes++;
    if (cannotDraw && passes >= players) {
      winner = _fewest();
      return;
    }
    turn = (turn + 1) % players;
  }

  int _fewest() {
    var best = 0;
    for (var p = 1; p < players; p++) {
      if (hands[p].length < hands[best].length) best = p;
    }
    return best;
  }

  int _longSuit(int p) {
    final counts = [0, 0, 0, 0];
    for (final c in hands[p]) {
      if (rankOf(c) != 8) counts[suitOf(c)]++;
    }
    var best = 0;
    for (var s = 1; s < 4; s++) {
      if (counts[s] > counts[best]) best = s;
    }
    return best;
  }

  /// One step of the simple policy for whoever's turn it is.
  void step() {
    final p = turn;
    final d = drawn;
    if (d != null) {
      playFor(p, d, null);
      return;
    }
    final hand = hands[p];
    final counts = [0, 0, 0, 0];
    for (final c in hand) {
      if (rankOf(c) != 8) counts[suitOf(c)]++;
    }
    int? bestPlain, eight;
    var bestScore = -1.0;
    for (final c in hand) {
      if (!fits(c)) continue;
      if (rankOf(c) == 8) {
        eight = c;
        continue;
      }
      final v = counts[suitOf(c)] + rankOf(c) / 20;
      if (v > bestScore) {
        bestScore = v;
        bestPlain = c;
      }
    }
    if (bestPlain != null) {
      playFor(p, bestPlain, null);
    } else if (eight != null) {
      playFor(p, eight, null);
    } else {
      drawFor(p);
    }
  }

  /// Plays to the end; 1 if [me] won (ties broken by fewest cards).
  double finish(int me) {
    for (var t = 0; winner == null && t < 200; t++) {
      step();
    }
    return (winner ?? _fewest()) == me ? 1 : 0;
  }
}
