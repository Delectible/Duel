import 'dart:math';

import '../cards.dart';
import '../difficulty.dart';
import '../study.dart';
import '../thought.dart';
import 'bs.dart';
import 'bs_study.dart';
import 'bs_think.dart';

/// How a bot likes to play.
enum BsStyle {
  /// Plays it straight, gives others the benefit of the doubt.
  honest,

  /// Bluffs more, and bigger.
  bold,

  /// Calls more.
  sheriff,
}

/// What a seat knows, from what it saw: its own cards, cards turned up on
/// a call, its own cards in the pile (and who picked them up), and, when
/// it took the pile itself, every play in it.
class BsMemory {
  BsMemory(BsGame g, this.me, this.level)
    : known = [for (var p = 0; p < g.players; p++) <PlayingCard>[]],
      seen = List.filled(g.players, 0),
      lies = List.filled(g.players, 0) {
    for (final e in g.events) {
      switch (e) {
        case BsPlayed(:final play):
          _played(play);
        case BsResolved():
          _resolved(e);
        case BsBooked(:final player, :final rank):
          gone.add(rank);
          known[player].removeWhere((c) => c.rank == rank);
        case BsFed():
          fed++;
        case BsWon():
      }
    }
    // Never more known than they hold.
    for (var p = 0; p < g.players; p++) {
      final n = g.hands[p].length;
      if (known[p].length > n) known[p].removeRange(0, known[p].length - n);
    }
  }

  final int me;
  final Difficulty level;

  /// Cards each player is known to hold.
  final List<List<PlayingCard>> known;

  /// Known cards in each play on the pile (parallel to the pile).
  final List<List<PlayingCard>> pile = [];

  /// Ranks gone to the Ghost.
  final Set<int> gone = {};

  /// Cards fed to the Ghost (unknown, out of play).
  int fed = 0;

  /// Plays by each player whose truth came out, and how many were lies.
  final List<int> seen, lies;

  /// The same for claims of two cards or more (most players tell the truth
  /// there: Extra Hard minds who doesn't).
  late final List<int> bigSeen = List.filled(seen.length, 0), bigLies = List.filled(seen.length, 0);

  void _told(BsPlay play, bool lie) {
    seen[play.player]++;
    if (lie) lies[play.player]++;
    if (play.count < 2) return;
    bigSeen[play.player]++;
    if (lie) bigLies[play.player]++;
  }

  bool get _remembers => level != Difficulty.easy;
  bool get _sharp => level.sharp;

  void _played(BsPlay play) {
    if (play.player == me) {
      pile.add([for (final c in play.cards) ?c]);
      return;
    }
    // Cards of the claimed rank we knew they had: most likely these.
    final had = known[play.player];
    final used = <PlayingCard>[];
    if (_remembers) {
      for (final c in [...had]) {
        if (used.length < play.count && c.rank == play.rank) {
          used.add(c);
          had.remove(c);
        }
      }
    }
    pile.add(used);
  }

  void _resolved(BsResolved e) {
    final taker = e.taker;
    if (taker == null) return;
    final shown = [for (final c in e.play.cards) ?c];
    _told(e.play, e.lied!);
    if (pile.isNotEmpty) pile.last = shown;
    if (taker == me) {
      // Every play in it comes to light.
      if (_sharp) {
        for (final pl in e.taken.take(e.taken.length - 1)) {
          if (pl.player == me || !pl.known) continue;
          _told(pl, !pl.honest);
        }
      }
    } else if (_remembers) {
      known[taker].addAll(
        _sharp
            ? [for (final p in pile) ...p]
            : [
                ...shown,
                for (final (i, pl) in e.taken.indexed)
                  if (pl.player == me && i < pile.length - 1) ...pile[i],
              ],
      );
    }
    pile.clear();
  }

  /// How often [p]'s plays turned out to be lies (with a prior).
  double lieRate(int p) => (lies[p] + 1) / (seen[p] + 3);
}

/// A BS bot. Lies when it has to (with the cards it needs least), now and
/// then pads an honest play with an extra card; calls when its read of the
/// odds says the claim's more likely a lie than the pile's worth risking.
/// Easy forgets what it saw, misreads and bluffs with any old card; Hard
/// remembers everything, weighs each call by what the pile would cost
/// either side, always calls a last play (free: true, they've won anyway)
/// and doesn't pad its honest plays where they're easy to check.
/// Extra Hard plays its calls and its lies out in its head ([BsThink]).
class BsBot {
  BsBot({
    required this.me,
    required this.difficulty,
    this.style = BsStyle.honest,
    Random? rng,
    this.study,
    this.studied = 0,
  }) : rng = rng ?? Random();

  final int me;
  final Difficulty difficulty;
  final BsStyle style;
  final Random rng;

  /// Extra Hard: what's known of how seat [studied] plays, from games
  /// before this one.
  final StudyNotes? study;
  final int studied;

  /// How long the last decision seemed to take, 0..1 (Easy bots take
  /// longer over a lie: a tell).
  double tempo = 0.4;

  /// Whether the last play was a bluff.
  bool bluffed = false;

  double _noise(double spread) => (rng.nextDouble() + rng.nextDouble() - 1) * spread;

  // --- Playing ----------------------------------------------------------------

  /// Extra Hard's thinks (the app takes them in steps, see [Thought]).
  Thought<List<PlayingCard>> thinkPlay(BsGame g) {
    final hand = [for (final c in g.hands[me]) ?c];
    final real = hand.where((c) => c.rank == g.rank).toList();
    final junk = _junk(g, hand.where((c) => c.rank != g.rank).toList());
    if (g.ghostTurn) return Settled(_done([junk.first], lie: false));
    return Said(
      BsThink.play(
        g,
        me,
        rng,
        BsMemory(g, me, difficulty),
        [
          // The truth whenever there is one; else one card of the few it's
          // longest until we could play.
          if (real.isNotEmpty)
            real
          else ...[
            for (final c in junk.take(3)) [c],
          ],
          // Someone who lets things go: a bigger lie is worth a thought.
          if (_shy && junk.isNotEmpty && real.length < bsMaxPlay && (real.isNotEmpty || junk.length > 1))
            [...real, ...junk.take(real.isEmpty ? 2 : 1)],
        ],
        study: study,
        studied: studied,
      ),
      (cards) => _done(cards, lie: cards.any((c) => c.rank != g.rank)),
    );
  }

  Thought<bool> thinkCall(BsGame g) {
    final memory = BsMemory(g, me, difficulty);
    final odds = lieOdds(g, memory: memory);
    return Said(BsThink.call(g, me, rng, memory, odds, study: study, studied: studied), (yes) {
      tempo = 0.15 + rng.nextDouble() * 0.6;
      return yes;
    });
  }

  /// The one we've studied hardly calls.
  bool get _shy {
    final s = study;
    return s != null && me != studied && BsStudy.eager(s, count: 2) < 0.6;
  }

  /// The cards to put down now.
  List<PlayingCard> play(BsGame g) {
    if (difficulty == Difficulty.extraHard) return thinkPlay(g).finish();
    final hand = [for (final c in g.hands[me]) ?c];
    final r = g.rank;
    if (g.ghostTurn) return _done([_junk(g, hand).first], lie: false);
    final real = hand.where((c) => c.rank == r).toList();
    final rest = hand.where((c) => c.rank != r).toList();
    final junk = _junk(g, rest);
    final out = <PlayingCard>[];
    if (real.isNotEmpty) {
      out.addAll(real);
      // Going out honestly: just do it.
      if (rest.isEmpty) return _done(out, lie: false);
      if (real.length < bsMaxPlay && _pads(g, real.length, rest.length)) {
        out.add(junk.first);
        return _done(out, lie: true);
      }
      return _done(out, lie: false);
    }
    // Nothing of the rank: a bluff it is.
    var n = 1;
    final bigHand = hand.length >= 8;
    final smallPile = g.pileSize <= 3;
    final twoChance = switch (style) {
      BsStyle.bold => 0.4,
      BsStyle.honest => 0.1,
      BsStyle.sheriff => 0.2,
    };
    final twoScale = switch (difficulty) {
      Difficulty.easy => 1.6,
      Difficulty.normal => 1.0,
      Difficulty.hard || Difficulty.extraHard => smallPile ? 0.8 : 0.25,
    };
    if ((bigHand || difficulty == Difficulty.easy) && rng.nextDouble() < twoChance * twoScale) n = 2;
    // A lie to go out gets called: keep a card back if there's a choice.
    if (n >= hand.length && hand.length > 1 && difficulty != Difficulty.easy) n = hand.length - 1;
    if (difficulty != Difficulty.easy && n >= hand.length && hand.length > 1) n = 1;
    out.addAll(junk.take(min(n, hand.length)));
    return _done(out, lie: true);
  }

  List<PlayingCard> _done(List<PlayingCard> cards, {required bool lie}) {
    bluffed = lie;
    tempo = switch (difficulty) {
      Difficulty.easy => lie ? 0.55 + rng.nextDouble() * 0.45 : 0.1 + rng.nextDouble() * 0.45,
      Difficulty.normal => (lie ? 0.35 : 0.2) + rng.nextDouble() * 0.5,
      Difficulty.hard || Difficulty.extraHard => 0.15 + rng.nextDouble() * 0.6,
    };
    return cards;
  }

  /// Pad an honest play with one more card?
  bool _pads(BsGame g, int real, int rest) {
    if (rest <= 1) return false;
    var chance = switch (style) {
      BsStyle.bold => 0.3,
      BsStyle.honest => 0.06,
      BsStyle.sheriff => 0.14,
    };
    // A big claim draws calls; a small pile makes getting caught cheap.
    if (real + 1 >= 3) chance *= 0.4;
    if (g.pileSize <= 3) chance *= 1.5;
    if (difficulty == Difficulty.easy) chance *= 1.3;
    // Hard knows a padded claim is easy to check where hands are big: it
    // only pads at a crowded table (five or six), where each hand is small.
    if (difficulty.sharp) chance *= ((g.players - 4) * 0.5).clamp(0.0, 1.0);
    return rng.nextDouble() < chance;
  }

  /// Cards to bluff with, best first: ranks it won't be asked for for the
  /// longest, singles before pairs. Easy often grabs any card (the more
  /// players, the more it loses track), giving away ones it'll need.
  List<PlayingCard> _junk(BsGame g, List<PlayingCard> cards) {
    if (difficulty == Difficulty.easy && rng.nextDouble() < min(0.8, 0.3 + 0.25 * (g.players - 2))) {
      return [...cards]..shuffle(rng);
    }
    final copies = <int, int>{};
    for (final c in cards) {
      copies[c.rank] = (copies[c.rank] ?? 0) + 1;
    }
    double score(PlayingCard c) =>
        g.turnsUntil(me, c.rank) * 10.0 -
        copies[c.rank]! * 4 +
        switch (difficulty) {
          Difficulty.hard || Difficulty.extraHard => 0,
          _ => rng.nextDouble() * 8,
        };
    return [...cards]..sort((a, b) => score(b).compareTo(score(a)));
  }

  // --- Calling ----------------------------------------------------------------

  /// How likely the play being answered is a lie, from what this seat
  /// knows.
  double lieOdds(BsGame g, {BsMemory? memory}) {
    final play = g.last!;
    final q = play.player, r = play.rank, c = play.count;
    final m = memory ?? BsMemory(g, me, difficulty);
    if (m.gone.contains(r)) return 1;
    final mine = g.count(me, r);
    final inClaim = m.pile.isNotEmpty ? m.pile.last.where((x) => x.rank == r).length : 0;
    var elsewhere = 0;
    for (var p = 0; p < g.players; p++) {
      if (p == me) continue;
      elsewhere += m.known[p].where((x) => x.rank == r).length;
    }
    for (final pl in m.pile.take(max(0, m.pile.length - 1))) {
      elsewhere += pl.where((x) => x.rank == r).length;
    }
    // Easy doesn't always look at its own hand.
    final looks = difficulty != Difficulty.easy || rng.nextDouble() < 0.65;
    final unknownR = max(0, 4 - (looks ? mine : 0) - elsewhere - inClaim);
    final needed = c - inClaim;
    // How often they pad an honest play (more if they've been caught).
    var pad = (0.12 * m.lieRate(q) / 0.33).clamp(0.04, 0.35) * (difficulty == Difficulty.easy ? 0.6 : 1);
    var small = 1.0, big = 1.0;
    if (difficulty == Difficulty.extraHard) {
      small = 0.6;
      big = ((m.bigLies[q] + 0.25) / (m.bigSeen[q] + 1.5) * 1.2).clamp(0.05, 1.5);
      pad = (0.2 * big).clamp(0.01, 0.35);
      if (study case final s? when q == studied) {
        final more = BsStudy.lies(s, cards: g.hands[q].length + c, count: c);
        small *= more;
        big *= more;
        pad = (pad * more).clamp(0.01, 0.6);
      }
    }
    if (needed <= 0) return pad * 0.5;
    if (needed > unknownR) return 1;
    // Cards nobody (this seat) can place: in hands, the pile, or the Ghost's.
    var placed = g.hands[me].length;
    for (var p = 0; p < g.players; p++) {
      if (p != me) placed += m.known[p].length;
    }
    for (final pl in m.pile) {
      placed += pl.length;
    }
    final pool = max(1, 52 - placed - m.gone.length * 4);
    final unknownHeld = min(pool, max(0, g.hands[q].length + c - m.known[q].length - inClaim));
    // How many of the rank they held, and how likely this claim is from
    // each: honest players put down what they have (now and then one
    // extra); a liar mostly claims one, sometimes two, rarely more.
    const lieCount = [0.0, 0.8, 0.17, 0.025, 0.005];
    var honest = 0.0, lie = 0.0;
    for (var x = 0; x <= min(unknownR, unknownHeld); x++) {
      final px = _exactly(pool, unknownR, unknownHeld, x);
      if (x == needed) honest += px * (1 - pad);
      if (x == needed - 1 && c >= 2) lie += px * pad;
      if (x == 0 && inClaim == 0) lie += px * lieCount[min(c, 4)] * (c == 1 ? small : big);
    }
    if (honest + lie <= 0) return 1;
    return lie / (honest + lie);
  }

  /// Chance of exactly [k] successes drawing [n] from [pop] holding [succ].
  static double _exactly(int pop, int succ, int n, int k) {
    if (k < 0 || k > succ || k > n || n - k > pop - succ) return 0;
    double choose(int a, int b) {
      if (b < 0 || b > a) return 0;
      var r = 1.0;
      for (var i = 0; i < b; i++) {
        r = r * (a - i) / (i + 1);
      }
      return r;
    }

    final total = choose(pop, n);
    return total == 0 ? 0 : choose(succ, k) * choose(pop - succ, n - k) / total;
  }

  /// Hard weighs a call: what the pile would cost them if it's a lie
  /// against what it'd cost us if it's true (a pile hurts more the fewer
  /// cards you hold), and leans to letting it go: a wrong call is all
  /// yours, a lie let go still has to get past the others.
  bool _weighCall(BsGame g, double odds) {
    final play = g.last!;
    final q = play.player;
    final theirs = g.hands[q].length;
    bool done(bool yes) {
      tempo = (yes ? 0.35 : 0.15) + rng.nextDouble() * 0.45;
      return yes;
    }

    // Going out: if it's true they've won anyway, so a call costs nothing.
    if (theirs == 0) return done(true);
    final pile = g.pileSize, mine = g.hands[me].length;
    double cost(int h) => log(1 + h + pile) - log(1 + h);
    var gain = cost(theirs), loss = cost(mine);
    if (g.players > 2) {
      // Punishing them matters most when they're the one to beat.
      var fewest = 99;
      for (var p = 0; p < g.players; p++) {
        if (p != q && p != me) fewest = min(fewest, g.hands[p].length);
      }
      if (theirs > fewest) gain *= 0.7;
      // Someone after us in line may call it anyway.
      loss *= 1 + 0.1 * (g.players - 2 - g.after(q).indexOf(me));
    }
    return done(odds * gain > (1 - odds) * loss * 1.5);
  }

  /// Call BS on the play being answered?
  bool call(BsGame g) {
    if (difficulty == Difficulty.extraHard) return thinkCall(g).finish();
    final play = g.last!;
    final memory = BsMemory(g, me, difficulty);
    var odds = lieOdds(g, memory: memory);
    odds += _noise(switch (difficulty) {
      Difficulty.easy => 0.3,
      Difficulty.normal => 0.16,
      Difficulty.hard || Difficulty.extraHard => 0.06,
    });
    if (difficulty.sharp) return _weighCall(g, odds);
    final n = g.players;
    var bar = switch (n) {
      2 => 0.56,
      3 => 0.64,
      4 => 0.68,
      _ => 0.72,
    };
    final theirs = g.hands[play.player].length;
    final pile = g.pileSize;
    final goingOut = theirs == 0;
    if (goingOut) {
      bar = switch (difficulty) {
        Difficulty.easy => 0.4,
        _ => 0.18,
      };
    } else {
      if (theirs <= 2) bar -= 0.08;
      if (theirs <= 4) bar -= 0.03;
      if (g.hands[me].length <= 3 && pile >= 6) bar += 0.14;
      if (pile <= 2) bar -= 0.04;
      bar += switch (style) {
        BsStyle.sheriff => -0.07,
        BsStyle.honest => 0.06,
        BsStyle.bold => 0.0,
      };
      // Easy gives the benefit of the doubt.
      if (difficulty == Difficulty.easy) bar += 0.08;
      // Someone ahead in line may call it anyway.
      final line = g.after(play.player);
      if (n > 2) bar += min(0.18, 0.06 * line.indexOf(me));
    }
    final yes = odds > bar;
    tempo = switch (difficulty) {
      Difficulty.easy => 0.2 + rng.nextDouble() * 0.6,
      _ => (yes ? 0.35 : 0.15) + rng.nextDouble() * 0.45,
    };
    return yes;
  }
}
