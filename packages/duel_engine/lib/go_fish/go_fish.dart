import 'dart:math';

import '../cards.dart';
import '../veil.dart';

/// Something that happened, for the commentary and animations.
sealed class FishEvent {
  const FishEvent(this.player);

  final int player;
}

/// [player] asked [target] for [rank]; [given] cards came back (0 = go
/// fish).
class Asked extends FishEvent {
  const Asked(super.player, this.target, this.rank, this.cards);

  final int target;
  final int rank;

  /// The cards handed over (they're shown to the table).
  final List<PlayingCard> cards;

  int get given => cards.length;
}

/// [player] drew from the pond. [lucky]: it was the rank they asked for,
/// so they go again.
class Fished extends FishEvent {
  const Fished(super.player, this.card, {required this.lucky});

  final PlayingCard card;
  final bool lucky;
}

/// [player] put down all four [rank]s.
class Booked extends FishEvent {
  const Booked(super.player, this.rank);

  final int rank;
}

/// [player] had no cards and the pond was empty: they're done.
class SatOut extends FishEvent {
  const SatOut(super.player);
}

class GameEnded extends FishEvent {
  const GameEnded(this.winners) : super(-1);

  final List<int> winners;
}

/// Go Fish. Ask a player for a rank you hold; if they have any they hand
/// them all over and you go again. If not, "Go fish!": draw from the pond;
/// if it's the rank you asked for, go again, else the turn passes. Four of
/// a rank is a book, put down at once. A player with no cards draws one on
/// their turn (none left: they sit out). All 13 books made: most wins.
class GoFish {
  GoFish({required this.players, required this.rng, int? dealer, this.veil}) {
    assert(players >= 2 && players <= 6);
    var deck = [...PlayingCard.fullDeck]..shuffle(rng);
    deck = veil?.cover(deck) ?? deck;
    final perHand = players <= 3 ? 7 : 5;
    hands = [for (var p = 0; p < players; p++) <PlayingCard>[]];
    books = [for (var p = 0; p < players; p++) <int>[]];
    final d = dealer ?? rng.nextInt(players);
    for (var k = 0; k < perHand; k++) {
      for (var p = 1; p <= players; p++) {
        final q = (d + p) % players;
        hands[q].add(_give(q, deck.removeLast()));
      }
    }
    pond.addAll(deck);
    // Books dealt straight into a hand go down at once.
    for (var p = 0; p < players; p++) {
      _checkBooks(p);
    }
    turn = (d + 1) % players;
    _startTurn();
  }

  final int players;
  final Random rng;

  /// Online: what this side may see (null: everything).
  final Veil? veil;

  PlayingCard _give(int player, PlayingCard card) => veil?.give(player, card) ?? card;
  late final List<List<PlayingCard>> hands;
  late final List<List<int>> books;
  final List<PlayingCard> pond = [];
  late int turn;

  /// After a miss: the asker must draw from the pond ([fish]).
  bool mustFish = false;

  /// The rank asked for, so a lucky draw is known.
  int? _asked;

  List<int>? winners;
  final List<FishEvent> events = [];

  bool get isOver => winners != null;

  int get booksMade => books.fold(0, (s, b) => s + b.length);

  /// Ranks [player] can ask for (ranks they hold).
  Set<int> askable(int player) => {for (final c in hands[player]) c.rank};

  /// Players [player] can ask (others still holding cards).
  List<int> targets(int player) => [
    for (var p = 0; p < players; p++)
      if (p != player && hands[p].isNotEmpty) p,
  ];

  int count(int player, int rank) => hands[player].where((c) => c.rank == rank).length;

  /// Asks [target] for [rank]. Returns how many came back.
  int ask(int player, int target, int rank) {
    if (isOver || player != turn || mustFish) throw StateError('Not your turn to ask');
    if (!veiled(hands[player]) && !askable(player).contains(rank)) {
      throw ArgumentError('You must hold the rank you ask for');
    }
    if (!targets(player).contains(target)) throw ArgumentError('Ask someone holding cards');
    final held = hands[target].where((c) => c.rank == rank).toList();
    final veil = this.veil;
    // Handed over face up, for all to see.
    final got = veil == null
        ? held
        : [
            for (var k = 0, n = veil.tell(held.length); k < n; k++)
              veil.show(k < held.length ? held[k] : PlayingCard.hidden),
          ];
    for (final c in got) {
      takeFrom(hands[target], c);
    }
    hands[player].addAll(got);
    events.add(Asked(player, target, rank, got));
    if (got.isNotEmpty) {
      _checkBooks(player);
      _afterGoAgain();
    } else {
      _asked = rank;
      if (pond.isEmpty) {
        // Nothing to fish: the turn just passes.
        _next();
      } else {
        mustFish = true;
      }
    }
    return got.length;
  }

  /// Draws after a miss.
  PlayingCard fish(int player) {
    if (isOver || player != turn || !mustFish) throw StateError('Not fishing');
    var card = pond.removeLast();
    // The card they asked for is shown; any other is theirs to know.
    final lucky = veil?.ask(card.rank == _asked) ?? card.rank == _asked;
    card = lucky ? veil?.show(card) ?? card : _give(player, card);
    hands[player].add(card);
    events.add(Fished(player, card, lucky: lucky));
    mustFish = false;
    _asked = null;
    _checkBooks(player);
    if (lucky) {
      _afterGoAgain();
    } else {
      _next();
    }
    return card;
  }

  void _checkBooks(int p) {
    for (;;) {
      final four = askable(p).where((r) => r > 0 && count(p, r) == 4).firstOrNull ?? 0;
      final rank = veil?.tell(four) ?? four;
      if (rank == 0) break;
      for (final suit in Suit.values) {
        takeFrom(hands[p], PlayingCard(rank, suit));
      }
      books[p].add(rank);
      events.add(Booked(p, rank));
    }
    if (booksMade == 13) _end();
  }

  void _afterGoAgain() {
    if (isOver) return;
    _startTurn();
  }

  void _next() {
    if (isOver) return;
    turn = (turn + 1) % players;
    _startTurn();
  }

  /// A player out of cards draws one; with none to draw they sit out.
  void _startTurn() {
    for (var guard = 0; guard < players * 2 && !isOver; guard++) {
      if (hands[turn].isNotEmpty && targets(turn).isNotEmpty) return;
      if (hands[turn].isEmpty && pond.isNotEmpty) {
        final card = _give(turn, pond.removeLast());
        hands[turn].add(card);
        events.add(Fished(turn, card, lucky: false));
        if (targets(turn).isNotEmpty) return;
      }
      events.add(SatOut(turn));
      turn = (turn + 1) % players;
    }
    // Nobody can ask anyone: count the books.
    if (!isOver) _end();
  }

  void _end() {
    if (winners != null) return;
    final best = books.map((b) => b.length).reduce(max);
    winners = [
      for (var p = 0; p < players; p++)
        if (books[p].length == best) p,
    ];
    events.add(GameEnded(winners!));
  }
}
