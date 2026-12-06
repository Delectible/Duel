import 'dart:math';

import '../cards.dart';

/// BS (also called Cheat, or I Doubt It): play your cards face down,
/// claiming they're the rank whose turn it is (Aces, then 2s, 3s… up to
/// Kings and round again). Lie if you like. After every play anyone may
/// call "BS!": the cards turn up, and whoever was wrong takes the whole
/// pile. First to empty their hand (and survive the call) wins.
///
/// With few players everyone could work out everyone else's hand from
/// their own, so some cards go to the Ghost: dealt face down, never
/// played, never seen. Nobody can be sure a card is really out there.

/// The ranks in the order they're called: Aces first, Kings last.
const bsOrder = [14, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];

/// The rank after [rank] (Kings go round to Aces).
int bsNext(int rank) => rank == 13 ? 14 : (rank == 14 ? 2 : rank + 1);

/// The rank [steps] after [rank].
int bsAfter(int rank, int steps) {
  final i = bsOrder.indexOf(rank);
  return bsOrder[(i + steps) % 13];
}

/// Cards each player gets.
int bsHandSize(int players) => switch (players) {
  2 => 17,
  3 => 13,
  4 => 11,
  5 => 10,
  _ => 8,
};

/// Cards the Ghost keeps (never played).
int bsGhostSize(int players) => 52 - players * bsHandSize(players);

const bsMaxPlay = 4;

enum BsPhase {
  /// The player whose turn it is puts cards down.
  play,

  /// Everyone else says "BS!" or lets it go.
  answer,

  over,
}

/// One play: [count] cards from [player], claimed to be [rank]. On a phone
/// the cards are null where nobody knows them yet.
class BsPlay {
  BsPlay(this.player, this.rank, this.cards);

  final int player;
  final int rank;
  final List<PlayingCard?> cards;

  int get count => cards.length;

  /// Every card is what was claimed (unknown cards count as honest).
  bool get honest => cards.every((c) => c == null || c.rank == rank);

  /// How many of the cards weren't the claimed rank.
  int get lies => cards.where((c) => c != null && c.rank != rank).length;

  bool get known => cards.every((c) => c != null);
}

sealed class BsEvent {
  const BsEvent();
}

/// Cards are down.
class BsPlayed extends BsEvent {
  const BsPlayed(this.play, this.pile);
  final BsPlay play;

  /// Cards in the pile now.
  final int pile;
}

/// The answers are in: nobody called, or [caller] did (the first of
/// [callers] round from the player) and the cards came up.
class BsResolved extends BsEvent {
  const BsResolved({
    required this.play,
    required this.callers,
    required this.caller,
    required this.lied,
    required this.taker,
    required this.taken,
  });

  final BsPlay play;
  final List<int> callers;
  final int? caller;

  /// The cards weren't all what was claimed (null: nobody called).
  final bool? lied;

  /// Who picked up the pile (null: nobody called).
  final int? taker;

  /// The plays in the pile, oldest first, as they went to [taker].
  final List<BsPlay> taken;

  int get pile => taken.fold(0, (n, p) => n + p.count);
  bool get called => caller != null;
}

/// [player] held all four [rank]s: they went to the Ghost, out of play.
class BsBooked extends BsEvent {
  const BsBooked(this.player, this.rank);
  final int player;
  final int rank;
}

/// A Ghost turn: [player] gave it [card] (null on other phones).
class BsFed extends BsEvent {
  const BsFed(this.player, this.card);
  final int player;
  final PlayingCard? card;
}

/// [player] has no cards left and got away with it.
class BsWon extends BsEvent {
  const BsWon(this.player);
  final int player;
}

class BsGame {
  /// A table from hands already dealt. Cards may be null (a phone's view of
  /// the others' hands).
  BsGame({required List<List<PlayingCard?>> hands, this.ghost = 0, int first = 0})
    : players = hands.length,
      hands = [
        for (final h in hands) [...h],
      ],
      turn = first % hands.length,
      first = first % hands.length,
      liesTold = List.filled(hands.length, 0),
      liesCaught = List.filled(hands.length, 0),
      goodCalls = List.filled(hands.length, 0),
      badCalls = List.filled(hands.length, 0),
      biggestPickup = List.filled(hands.length, 0);

  /// A fresh deal from [deck] (shuffled): each player's share, the rest
  /// to the Ghost.
  factory BsGame.deal(int players, List<PlayingCard> deck, {int first = 0}) {
    final n = bsHandSize(players);
    final g = BsGame(
      hands: [for (var p = 0; p < players; p++) deck.sublist(p * n, (p + 1) * n)],
      ghost: 52 - players * n,
      first: first,
    )..ghostCards = deck.sublist(players * n);
    for (var p = 0; p < players; p++) {
      g._book(p);
    }
    return g;
  }

  /// A shuffled deck from [rng].
  static List<PlayingCard> shuffled(Random rng) => [...PlayingCard.fullDeck]..shuffle(rng);

  final int players;
  final int first;
  final List<List<PlayingCard?>> hands;

  /// How many cards the Ghost was dealt.
  final int ghost;

  /// Fours of a kind handed to the Ghost, by rank.
  final List<int> booked = [];

  /// Cards fed to the Ghost on its turns.
  int fed = 0;

  /// Cards the Ghost holds now.
  int get ghostCount => ghost + booked.length * 4 + fed;

  /// What they are (known only on the referee, or in a game played here).
  List<PlayingCard> ghostCards = const [];

  /// The plays on the pile, oldest first.
  final List<BsPlay> pile = [];

  int get pileSize => pile.fold(0, (n, p) => n + p.count);

  /// The rank to play now.
  int rank = 14;

  int turn;
  BsPhase phase = BsPhase.play;

  /// The play being answered (and, after, the last one made).
  BsPlay? last;

  /// Answers so far to [last]: seat -> called.
  final Map<int, bool> answers = {};

  int? winner;
  bool get isOver => phase == BsPhase.over;

  final List<BsEvent> events = [];

  /// Plays made.
  int plays = 0;

  // Stats for the end of the game (only what the table saw).
  final List<int> liesTold, liesCaught, goodCalls, badCalls, biggestPickup;

  /// Everyone who answers [last] (all but its player).
  List<int> get responders => [
    for (var p = 0; p < players; p++)
      if (p != last?.player) p,
  ];

  bool canPlay(int p) => phase == BsPhase.play && turn == p;

  bool canAnswer(int p) => phase == BsPhase.answer && p != last!.player && !answers.containsKey(p);

  /// Who still has to answer.
  List<int> get waitingOn => [
    if (phase == BsPhase.answer)
      for (final p in responders)
        if (!answers.containsKey(p)) p,
  ];

  /// The seats in turn order after [p].
  List<int> after(int p) => [for (var i = 1; i < players; i++) (p + i) % players];

  /// [p]'s cards of [rank] (known ones).
  int count(int p, int rank) => hands[p].where((c) => c?.rank == rank).length;

  /// The rank after [r] (always all 13, so every seat gets every rank).
  int nextRank(int r) => bsNext(r);

  /// The rank to play has gone to the Ghost: this turn, feed it a card.
  bool get ghostTurn => booked.contains(rank);

  /// The rank [steps] on from [r], in play.
  int rankAfter(int r, int steps) {
    for (var i = 0; i < steps; i++) {
      r = nextRank(r);
    }
    return r;
  }

  /// How many of [p]'s turns until they're asked for [rank] (0: their
  /// next turn is on it; 13: never).
  int turnsUntil(int p, int rank) {
    if (booked.contains(rank)) return 13;
    // While a play's being answered, the next turn is the seat after it.
    final answering = phase == BsPhase.answer;
    final t0 = answering ? (turn + 1) % players : turn;
    var r = rankAfter(answering ? nextRank(this.rank) : this.rank, (p - t0) % players);
    for (var k = 0; k < 13; k++) {
      if (r == rank) return k;
      r = rankAfter(r, players);
    }
    return 13;
  }

  /// Puts [cards] down as the rank whose turn it is (on a Ghost turn, one
  /// card of any rank goes to the Ghost, and nobody can call it).
  void play(int p, List<PlayingCard?> cards) {
    if (!canPlay(p)) throw StateError('Not $p\'s turn to play');
    if (ghostTurn) return _feed(p, cards);
    if (cards.isEmpty || cards.length > bsMaxPlay) throw StateError('Play 1 to $bsMaxPlay cards');
    final hand = hands[p];
    final left = [...hand];
    for (final c in cards) {
      // An unknown card (a phone's view of someone else): one we can't
      // see, else any (we can't tell which they chose).
      var i = c == null ? left.indexWhere((x) => x == null) : left.indexOf(c);
      if (i < 0 && c == null && left.isNotEmpty) i = 0;
      if (i < 0) throw StateError('$c isn\'t in $p\'s hand');
      left.removeAt(i);
    }
    hand
      ..clear()
      ..addAll(left);
    final play = BsPlay(p, rank, [...cards]);
    pile.add(play);
    last = play;
    plays++;
    if (!play.honest) liesTold[p]++;
    answers.clear();
    phase = BsPhase.answer;
    events.add(BsPlayed(play, pileSize));
  }

  void _feed(int p, List<PlayingCard?> cards) {
    if (cards.length != 1) throw StateError('Give the Ghost one card');
    final c = cards.single;
    var i = c == null ? hands[p].indexWhere((x) => x == null) : hands[p].indexOf(c);
    if (i < 0 && c == null && hands[p].isNotEmpty) i = 0;
    if (i < 0) throw StateError('$c isn\'t in $p\'s hand');
    hands[p].removeAt(i);
    fed++;
    plays++;
    final play = BsPlay(p, rank, [c]);
    last = play;
    events.add(BsFed(p, c));
    if (hands[p].isEmpty) return _win(p);
    _advance();
  }

  /// [p] calls BS (or lets it go). Once everyone's answered, it resolves.
  void answer(int p, {required bool call}) {
    if (!canAnswer(p)) throw StateError('$p can\'t answer now');
    answers[p] = call;
    if (waitingOn.isEmpty) {
      _resolve([
        for (final q in after(last!.player))
          if (answers[q] == true) q,
      ]);
    }
  }

  /// A phone's view: the answers came in as [callers] (round from the
  /// player), with the cards turned up ([shown]) if anyone called; [taken]
  /// is the whole pile as it went to whoever took it, when that's you.
  void settle(
    List<int> callers, {
    List<PlayingCard>? shown,
    List<PlayingCard>? taken,
    int? me,
    List<int>? books,
  }) {
    if (phase != BsPhase.answer) throw StateError('Nothing to settle');
    final play = last!;
    if (shown != null && shown.length == play.cards.length) {
      play.cards
        ..clear()
        ..addAll(shown);
    }
    for (final p in responders) {
      answers[p] = callers.contains(p);
    }
    final order = [
      for (final q in after(play.player))
        if (callers.contains(q)) q,
    ];
    _resolve(order, taken: taken, me: me, books: books);
  }

  /// Any four of a kind [p] holds go to the Ghost.
  void _book(int p) {
    final counts = <int, int>{};
    for (final c in hands[p]) {
      if (c != null) counts[c.rank] = (counts[c.rank] ?? 0) + 1;
    }
    for (final r in bsOrder) {
      if ((counts[r] ?? 0) == 4) _discard(p, r);
    }
  }

  /// [p]'s four [rank]s go to the Ghost (on a phone, unknown cards stand
  /// in for the ones it can't see).
  void _discard(int p, int rank) {
    final hand = hands[p];
    var n = 0;
    hand.removeWhere((c) => c?.rank == rank && n++ < 4);
    while (n < 4 && hand.remove(null)) {
      n++;
    }
    // A phone that thought it knew some of their cards: any will do.
    while (n < 4 && hand.isNotEmpty) {
      hand.removeAt(0);
      n++;
    }
    booked.add(rank);
    events.add(BsBooked(p, rank));
  }

  /// A phone's view of fours handed over at the deal.
  void openingBooks(List<(int, int)> books) {
    for (final (p, r) in books) {
      _discard(p, r);
    }
  }

  void _resolve(List<int> callers, {List<PlayingCard>? taken, int? me, List<int>? books}) {
    final play = last!;
    final caller = callers.firstOrNull;
    if (caller == null) {
      events.add(
        BsResolved(play: play, callers: const [], caller: null, lied: null, taker: null, taken: const []),
      );
      if (hands[play.player].isEmpty) return _win(play.player);
      return _advance();
    }
    final lied = !play.honest;
    final taker = lied ? play.player : caller;
    final plays = [...pile];
    pile.clear();
    final cards = [for (final pl in plays) ...pl.cards];
    if (taker == me && taken != null) {
      hands[taker].addAll(taken);
    } else {
      hands[taker].addAll(cards);
    }
    if (lied) {
      liesCaught[play.player]++;
      goodCalls[caller]++;
    } else {
      badCalls[caller]++;
    }
    biggestPickup[taker] = max(biggestPickup[taker], cards.length);
    events.add(
      BsResolved(play: play, callers: callers, caller: caller, lied: lied, taker: taker, taken: plays),
    );
    if (books != null) {
      for (final r in books) {
        _discard(taker, r);
      }
    } else {
      _book(taker);
    }
    // The Ghost took their last cards.
    if (hands[taker].isEmpty) return _win(taker);
    if (!lied && hands[play.player].isEmpty) return _win(play.player);
    _advance();
  }

  void _advance() {
    answers.clear();
    turn = (last!.player + 1) % players;
    rank = nextRank(rank);
    phase = BsPhase.play;
  }

  void _win(int p) {
    winner = p;
    phase = BsPhase.over;
    answers.clear();
    events.add(BsWon(p));
  }

  /// Places by cards left (fewest first), the winner first.
  List<int> get standings {
    final order = [for (var p = 0; p < players; p++) p]
      ..sort((a, b) {
        if (a == winner) return -1;
        if (b == winner) return 1;
        return hands[a].length.compareTo(hands[b].length);
      });
    return order;
  }
}

/// "Two 7s", "One Ace", "Three Queens".
String bsClaim(int count, int rank) {
  const words = ['', 'One', 'Two', 'Three', 'Four'];
  final n = count < words.length ? words[count] : '$count';
  return '$n ${count == 1 ? bsRankName(rank) : bsRankPlural(rank)}';
}

/// "Ace", "7", "Queen".
String bsRankName(int rank) => switch (rank) {
  14 => 'Ace',
  13 => 'King',
  12 => 'Queen',
  11 => 'Jack',
  _ => '$rank',
};

/// "Aces", "7s", "Queens".
String bsRankPlural(int rank) => rank == 6 ? '6s' : '${bsRankName(rank)}s';

/// What's on a card for the rank strip: "A", "7", "Q".
String bsRankShort(int rank) => switch (rank) {
  14 => 'A',
  13 => 'K',
  12 => 'Q',
  11 => 'J',
  _ => '$rank',
};
