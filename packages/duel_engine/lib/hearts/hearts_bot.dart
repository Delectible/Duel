import 'dart:math';

import '../cards.dart';
import '../difficulty.dart';
import '../thought.dart';
import 'hearts.dart';
import 'hearts_think.dart';

/// A Hearts bot. It looks at its own hand, the cards played and the three
/// it passed, never at anyone else's cards.
/// - Easy: passes its highest cards, whatever they are, and now and then
///   plays any legal card.
/// - Normal: passes the Queen and what catches her, ducks tricks with
///   points in, throws the Queen and high hearts when it can't follow.
/// - Hard: also remembers every card played and who has run out of a suit
///   (so it knows which leads are safe), hunts the Queen, empties a short
///   suit, goes for the moon on a hand that can, and takes a point off
///   anyone else who's close to it.
/// - Extra Hard: plays every card out in its head first ([HeartsThink]).
class HeartsBot {
  HeartsBot({required this.difficulty, required this.rng});

  final Difficulty difficulty;
  final Random rng;

  bool get _easy => difficulty == Difficulty.easy;
  bool get _hard => difficulty.sharp;

  // --- Passing -----------------------------------------------------------------

  /// Extra Hard's think about what to pass, and what to play (the app
  /// takes them in steps, see [Thought]).
  Thought<List<PlayingCard>> thinkPass(Hearts g, int me) {
    final hand = [...g.hands[me]];
    final order = <PlayingCard>[];
    while (order.length < 8) {
      final left = hand.where((c) => !order.contains(c)).toList();
      order.add(left.reduce((a, b) => _danger(b, left) > _danger(a, left) ? b : a));
    }
    return HeartsThink.pass(g, me, rng, _usualPass(g, me), order);
  }

  Thought<PlayingCard> thinkPlay(Hearts g, int me) => HeartsThink.play(g, me, rng);

  /// [play] and [pass], as thinks the app can spread over the wait.
  Thought<PlayingCard> thought(Hearts g, int me) =>
      difficulty == Difficulty.extraHard && g.legal(me).length > 1
      ? thinkPlay(g, me)
      : OnTheSpot(() => play(g, me));
  Thought<List<PlayingCard>> passThought(Hearts g, int me) =>
      difficulty == Difficulty.extraHard ? thinkPass(g, me) : OnTheSpot(() => pass(g, me));

  /// The three cards to pass on.
  List<PlayingCard> pass(Hearts g, int me) =>
      difficulty == Difficulty.extraHard ? thinkPass(g, me).finish() : _usualPass(g, me);

  List<PlayingCard> _usualPass(Hearts g, int me) {
    final hand = [...g.hands[me]]..shuffle(rng);
    if (_easy) {
      hand.sort((a, b) => b.rank.compareTo(a.rank));
      return hand.take(3).toList();
    }
    if (_hard && moonHand(hand)) {
      // Keep the winners: the lowest cards go, hearts least of all.
      double keep(PlayingCard c) => c.rank + (c.suit == Suit.hearts ? 6 : 0);
      hand.sort((a, b) => keep(a).compareTo(keep(b)));
      return hand.take(3).toList();
    }
    final out = <PlayingCard>[];
    while (out.length < 3) {
      // (Weighed again after each: a suit gets shorter.)
      final left = hand.where((c) => !out.contains(c)).toList();
      out.add(left.reduce((a, b) => _danger(b, left) > _danger(a, left) ? b : a));
    }
    return out;
  }

  /// How much this hand would like to be rid of [c].
  double _danger(PlayingCard c, List<PlayingCard> hand) {
    final suit = hand.where((x) => x.suit == c.suit).toList();
    final lower = suit.where((x) => x.rank < c.rank).length;
    if (c.suit == Suit.spades) {
      // Low spades keep the Queen (or the Ace and King) out of trouble.
      final guards = suit.where((x) => x.rank < 12).length;
      if (c.rank == 12) return guards >= 4 ? 4 : 40;
      if (c.rank > 12) return guards >= 4 ? 3 : 24.0 + c.rank;
      return -10;
    }
    if (c.suit == Suit.hearts) return c.rank * 1.15 + 2 - (lower >= 3 ? 5 : 0);
    // Clubs and diamonds: high ones, and what empties a short suit.
    return c.rank - lower * 1.6 + (_hard ? (4 - suit.length) * 2.2 : (suit.length <= 2 ? 2 : 0));
  }

  /// Enough sure tricks to go for all 26 points.
  static bool moonHand(List<PlayingCard> hand) {
    final hearts = hand.where((c) => c.suit == Suit.hearts).map((c) => c.rank).toList()..sort();
    final top = hand.where((c) => c.rank >= 13).length;
    final long = Suit.values.any((s) => hand.where((c) => c.suit == s).length >= 6);
    final solidHearts = hearts.isEmpty || (hearts.contains(14) && hearts.where((r) => r >= 11).length >= 3);
    return solidHearts && hearts.length >= 3 && top >= 5 && long;
  }

  // --- Play --------------------------------------------------------------------

  PlayingCard play(Hearts g, int me) {
    final legal = g.legal(me);
    if (legal.length == 1) return legal.single;
    if (difficulty == Difficulty.extraHard) return thinkPlay(g, me).finish();
    if (_easy && rng.nextDouble() < 0.25) return legal[rng.nextInt(legal.length)];
    final t = _Table(g, me, counts: _hard);
    if (_hard && t.canShoot) return _shoot(g, t, legal);
    if (g.trick.isEmpty) return _lead(g, t, legal);
    final led = g.ledSuit!;
    if (legal.first.suit != led) return _throwAway(g, t, legal);
    return _follow(g, t, legal);
  }

  PlayingCard _follow(Hearts g, _Table t, List<PlayingCard> legal) {
    final (holder, best) = g.winning!;
    final led = best.suit;
    final last = g.trick.length == g.players - 1;
    final points = g.trick.fold(0, (sum, x) => sum + Hearts.worth(x.$2));
    // The Queen goes under the Ace or the King.
    if (legal.contains(Hearts.queen) && best.rank > 12) return Hearts.queen;
    final safe = legal.where((c) => c != Hearts.queen).toList();
    if (safe.isEmpty) return Hearts.queen;
    final under = safe.where((c) => c.rank < best.rank).toList();
    final over = safe.where((c) => c.rank > best.rank).toList();
    // Someone's shooting the moon: take a point off them.
    if (_hard && t.shooter == holder && points > 0 && points < 13 && over.isNotEmpty) {
      return last ? _low(over) : _high(over);
    }
    if (over.isEmpty) return _high(under);
    // Nothing in it and nobody left to put something in: win it with the
    // highest, a card that would have hurt later.
    if (last && points == 0) return _high(over);
    // The first trick has no points in it.
    if (g.tricksPlayed == 0) return _high(safe);
    if (_hard && !last && points == 0 && led != Suit.spades && t.quiet(led)) return _high(safe);
    if (under.isNotEmpty) return _high(under);
    // Has to go over: last in, it's taken anyway, so the highest; else as
    // low as it can, someone may go higher.
    return last ? _high(over) : _low(over);
  }

  PlayingCard _throwAway(Hearts g, _Table t, List<PlayingCard> legal) {
    final holder = g.winning!.$1;
    if (legal.contains(Hearts.queen)) {
      return Hearts.queen;
    }
    // Someone's shooting the moon: no more points for them, and a high
    // heart kept to stop them.
    if (_hard && t.shooter == holder) {
      final clean = legal.where((c) => Hearts.worth(c) == 0).toList();
      if (clean.isNotEmpty) return _high(clean);
      return _low(legal);
    }
    double hurt(PlayingCard c) {
      if (c.suit == Suit.spades && c.rank > 12) return t.queenOut ? 30.0 + c.rank : c.rank / 2;
      if (!t.counts) return c.rank + (c.suit == Suit.hearts ? 3.0 : 0);
      // How likely it is to take a trick later, and what with.
      final n = t.mine[c.suit]!.length;
      final risk = t.risk(c);
      return risk * (c.suit == Suit.hearts ? 16 : 11) + (c.suit == Suit.hearts ? 2 : 0) + (n == 1 ? 2.5 : 0);
    }

    return legal.reduce((a, b) => hurt(b) > hurt(a) ? b : a);
  }

  PlayingCard _lead(Hearts g, _Table t, List<PlayingCard> legal) {
    if (!t.counts) {
      // Low, and not the Queen or what catches her.
      final fine = legal.where((c) => c.suit != Suit.spades || c.rank < 12).toList();
      return _low(fine.isEmpty ? legal : fine);
    }
    double cost(PlayingCard c) {
      if (c == Hearts.queen) return t.others[Suit.spades]!.any((r) => r > 12) ? 12 : 20;
      final out = t.others[c.suit]!;
      // Nobody else has any: it takes the trick and whatever's thrown on it.
      if (out.isEmpty) return 9 + (t.queenOut ? 6 : 0);
      final risk = t.risk(c);
      var bad = c.suit == Suit.hearts ? risk * 4.0 : risk * (t.quiet(c.suit) ? 0.6 : 3.5);
      if (c.suit == Suit.spades && t.queenOut) {
        // Fishing for her, from below; never with what she'd be thrown on.
        if (c.rank > 12) return 14;
        bad = t.mine[Suit.spades]!.any((r) => r >= 12) ? 3 : -2.0;
      }
      if (t.queenOut && c.suit != Suit.spades && !t.quiet(c.suit)) bad += risk * 4;
      // Getting to the end of a short suit is worth something.
      if (t.mine[c.suit]!.length <= 2 && t.quiet(c.suit)) bad -= 0.4;
      return bad + c.rank * 0.01;
    }

    return legal.reduce((a, b) => cost(b) < cost(a) ? b : a);
  }

  /// Every trick, please.
  PlayingCard _shoot(Hearts g, _Table t, List<PlayingCard> legal) {
    if (g.trick.isEmpty) {
      final sure = legal.where((c) => t.others[c.suit]!.every((r) => r < c.rank)).toList();
      return sure.isEmpty ? _high(legal) : _high(sure);
    }
    final (_, best) = g.winning!;
    final over = legal.where((c) => c.suit == best.suit && c.rank > best.rank).toList();
    if (over.isNotEmpty) return _high(over);
    return _low(legal);
  }

  static PlayingCard _low(List<PlayingCard> cards) => cards.reduce((a, b) => b.rank < a.rank ? b : a);
  static PlayingCard _high(List<PlayingCard> cards) => cards.reduce((a, b) => b.rank > a.rank ? b : a);
}

/// What [me] can tell about the table: from its own hand, what's been
/// played and who couldn't follow.
class _Table {
  _Table(this.g, this.me, {required this.counts}) {
    for (final s in Suit.values) {
      mine[s] = [];
      others[s] = [];
    }
    final hand = g.hands[me];
    for (final c in hand) {
      mine[c.suit]!.add(c.rank);
    }
    for (final c in PlayingCard.fullDeck) {
      if (g.players == 3 && c.rank == 2 && c.suit == Suit.diamonds) continue;
      if (!g.seen.contains(c) && !hand.contains(c)) others[c.suit]!.add(c.rank);
    }
    if (!counts) return;
    void scan(List<(int, PlayingCard)> trick) {
      if (trick.isEmpty) return;
      final led = trick.first.$2.suit;
      for (final (p, c) in trick.skip(1)) {
        if (c.suit != led) voids.add((p, led));
      }
    }

    for (final e in g.handEvents.whereType<TrickTaken>()) {
      scan(e.cards);
    }
    scan(g.trick);
  }

  final Hearts g;
  final int me;

  /// Remembers what's gone (Hard).
  final bool counts;

  /// Ranks by suit: in my hand, and still in someone else's.
  final mine = <Suit, List<int>>{};
  final others = <Suit, List<int>>{};

  /// (player, suit): shown to be out of it.
  final voids = <(int, Suit)>{};

  /// The Queen is still in someone else's hand.
  bool get queenOut => others[Suit.spades]!.contains(12);

  /// A lead of [s] should go round without anything thrown on it.
  bool quiet(Suit s) =>
      others[s]!.length >= (g.players - 1) * 2.4 &&
      ![
        for (var p = 0; p < g.players; p++)
          if (p != me) p,
      ].any((p) => voids.contains((p, s)));

  /// Roughly how likely [c] is to take a trick in its suit (0..1): how
  /// many of the others' cards there are below it.
  double risk(PlayingCard c) {
    final out = others[c.suit]!;
    if (out.isEmpty) return 1;
    final higher = out.where((r) => r > c.rank).length;
    // Any one of the others over it will do.
    return pow(1 - higher / out.length, min(g.players - 1, out.length)).toDouble();
  }

  /// Someone else has every point so far, and enough of them to mean it.
  late final int? shooter = () {
    final has = [
      for (var p = 0; p < g.players; p++)
        if (g.taken[p] > 0) p,
    ];
    return has.length == 1 && has.single != me && g.taken[has.single] >= 6 ? has.single : null;
  }();

  /// Nobody else has a point, and what's in hand should take the rest.
  bool get canShoot {
    if ([
      for (var p = 0; p < g.players; p++)
        if (p != me) g.taken[p],
    ].any((t) => t > 0)) {
      return false;
    }
    var losers = 0;
    for (final s in Suit.values) {
      final m = [...mine[s]!]..sort((a, b) => b.compareTo(a));
      final o = [...others[s]!]..sort();
      for (final r in m) {
        if (o.isEmpty) break;
        if (r > o.last) {
          // Two of theirs fall under each winner.
          o.removeRange(0, min(2, o.length));
        } else {
          losers++;
          o.removeLast();
        }
      }
    }
    final left = g.hands[me].length;
    // The more there is in the bag already, the more it's worth a try.
    return losers == 0 || (losers == 1 && g.taken[me] >= 14 && left <= 8);
  }
}
