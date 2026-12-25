import 'dart:math';

enum Suit {
  clubs,
  diamonds,
  hearts,
  spades;

  bool get isRed => this == diamonds || this == hearts;

  String get letter => const ['c', 'd', 'h', 's'][index];
}

/// A playing card. Ranks run 2..14 (Jack 11, Queen 12, King 13, Ace 14).
class PlayingCard {
  const PlayingCard(this.rank, this.suit) : assert(rank >= 2 && rank <= 14);
  const PlayingCard._hidden() : rank = 0, suit = Suit.clubs;

  /// A face-down card this phone can't see (online: another player's, the
  /// deck's). All alike: it matches no rank, and says nothing.
  static const hidden = PlayingCard._hidden();

  bool get isHidden => rank == 0;

  /// Parses short notation: 'As', 'Td', '7h', '10c'.
  factory PlayingCard.parse(String s) {
    final suit = Suit.values.firstWhere((x) => x.letter == s[s.length - 1].toLowerCase());
    final r = s.substring(0, s.length - 1).toUpperCase();
    final rank = switch (r) {
      'A' => 14,
      'K' => 13,
      'Q' => 12,
      'J' => 11,
      'T' || '10' => 10,
      _ => int.parse(r),
    };
    return PlayingCard(rank, suit);
  }

  final int rank;
  final Suit suit;

  /// 0..51, unique per card.
  int get id => (rank - 2) * 4 + suit.index;

  /// What's printed in the card's corner.
  String get rankLabel => switch (rank) {
    14 => 'A',
    13 => 'K',
    12 => 'Q',
    11 => 'J',
    0 => '',
    _ => '$rank',
  };

  @override
  bool operator ==(Object other) => other is PlayingCard && other.id == id;

  @override
  int get hashCode => id;

  @override
  String toString() => isHidden ? '??' : '${rank == 10 ? 'T' : rankLabel}${suit.letter}';

  static List<PlayingCard> parseAll(String s) =>
      s.split(' ').where((x) => x.isNotEmpty).map(PlayingCard.parse).toList();

  static final List<PlayingCard> fullDeck = [
    for (var rank = 2; rank <= 14; rank++)
      for (final suit in Suit.values) PlayingCard(rank, suit),
  ];
}

/// A shuffled 52-card deck dealt from the top.
class Deck {
  Deck.shuffled(Random rng) : _cards = [...PlayingCard.fullDeck]..shuffle(rng), _cardAt = null;

  /// A deck in a fixed order (tests); the rest of the deck follows.
  Deck.stacked(List<PlayingCard> top)
    : _cards = [...top, ...PlayingCard.fullDeck.where((c) => !top.contains(c))],
      _cardAt = null;

  /// A deck whose cards are only looked up as they're dealt: [cardAt]
  /// gives the i-th card off the top. Online, a phone knows its own cards
  /// and the board as it's turned, never the rest (a stand-in fills in).
  Deck.lazy(PlayingCard Function(int i) cardAt) : _cards = const [], _cardAt = cardAt;

  final List<PlayingCard> _cards;
  final PlayingCard Function(int i)? _cardAt;
  var _next = 0;

  /// Shuffles [cards] back in at the bottom (five-card draw: thrown-away
  /// cards, when the deck runs short). A [Deck.lazy] has no need to.
  void restock(Iterable<PlayingCard> cards, Random rng) {
    if (_cardAt == null) _cards.addAll([...cards]..shuffle(rng));
  }

  int get remaining => _cardAt != null ? 52 - _next : _cards.length - _next;

  PlayingCard draw() {
    final at = _cardAt;
    return at != null ? at(_next++) : _cards[_next++];
  }
}

/// Rank names for hand descriptions.
String rankName(int rank) => const [
  '', '', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', //
  'Ten', 'Jack', 'Queen', 'King', 'Ace',
][rank];

String rankPlural(int rank) => rank == 6 ? 'Sixes' : '${rankName(rank)}s';

String suitName(Suit s, {bool plural = true}) {
  final n = const ['club', 'diamond', 'heart', 'spade'][s.index];
  return plural ? '${n}s' : n;
}

String rankWord(int rank) => switch (rank) {
  14 => 'Ace',
  13 => 'King',
  12 => 'Queen',
  11 => 'Jack',
  _ => '$rank',
};

/// "7 of hearts", "Queen of spades".
String cardName(PlayingCard c) => '${rankWord(c.rank)} of ${suitName(c.suit)}';

/// Every game shows a hand this way: the suits in it, spades first, then
/// alternating red and black wherever the cards allow it, so neighbouring
/// suits are easy to tell apart (never black, red, red, black).
List<Suit> suitOrder(Set<Suit> suits) {
  const black = [Suit.spades, Suit.clubs], red = [Suit.hearts, Suit.diamonds];
  final left = {...suits};
  final out = <Suit>[];
  final blacks = black.where(left.contains).length, reds = red.where(left.contains).length;
  var redNext = !left.contains(Suit.spades) && reds > blacks;
  while (left.isNotEmpty) {
    final pick =
        (redNext ? red : black).where(left.contains).firstOrNull ??
        (redNext ? black : red).firstWhere(left.contains);
    out.add(pick);
    left.remove(pick);
    redNext = !pick.isRed;
  }
  return out;
}

/// A hand grouped by suit ([suitOrder]), low to high within a suit.
List<PlayingCard> sortBySuit(Iterable<PlayingCard> cards) {
  final order = suitOrder({for (final c in cards) c.suit});
  return [...cards]..sort(
    (a, b) =>
        a.suit != b.suit ? order.indexOf(a.suit).compareTo(order.indexOf(b.suit)) : a.rank.compareTo(b.rank),
  );
}

/// A hand by rank, low to high; cards of one rank in [suitOrder] (of
/// that rank's suits), so their colours take turns too.
List<PlayingCard> sortByRank(Iterable<PlayingCard> cards) {
  final orders = <int, List<Suit>>{};
  List<Suit> order(int rank) => orders[rank] ??= suitOrder({
    for (final c in cards)
      if (c.rank == rank) c.suit,
  });
  return [...cards]..sort(
    (a, b) => a.rank != b.rank
        ? a.rank.compareTo(b.rank)
        : order(a.rank).indexOf(a.suit).compareTo(order(a.rank).indexOf(b.suit)),
  );
}
