part of 'deck_table.dart';

/// Which cards make up the deck: one or two decks, jokers, and how low it
/// goes (2: the full 52; 6: 36 cards; 7: 32; 9: Euchre's 24).
class DeckSpec {
  const DeckSpec({this.decks = 1, this.jokers = 0, this.low = 2});

  /// Short decks the setup offers (the lowest rank kept).
  static const lows = [2, 6, 7, 9];

  final int decks;

  /// Jokers in each deck (0 to 2).
  final int jokers;
  final int low;

  /// How many cards.
  int get size => decks * ((15 - low) * 4 + jokers);

  /// Every card, in order (the second deck's end in '+').
  List<TableCard> cards() => [
    for (var d = 0; d < decks; d++) ...[
      for (var rank = low; rank <= 14; rank++)
        for (final suit in Suit.values) TableCard('${PlayingCard(rank, suit)}${d == 1 ? '+' : ''}'),
      for (var j = 0; j < jokers; j++) TableCard('X${j == 0 ? 'R' : 'B'}${d == 1 ? '+' : ''}'),
    ],
  ];

  /// "52 cards", "2 decks, 108 cards", "24 cards, 9 to Ace", "52 + 2 jokers".
  String get label {
    final base = (15 - low) * 4;
    final parts = [
      if (decks > 1) '$decks decks, $size cards' else '$base cards',
      if (low > 2) '$low to Ace',
      if (jokers > 0) '${decks * jokers} joker${decks * jokers == 1 ? '' : 's'}',
    ];
    return parts.join(', ');
  }

  DeckSpec copyWith({int? decks, int? jokers, int? low}) =>
      DeckSpec(decks: decks ?? this.decks, jokers: jokers ?? this.jokers, low: low ?? this.low);

  Map<String, Object?> toJson() => {'decks': decks, 'jokers': jokers, 'low': low};

  static DeckSpec fromJson(Object? j) {
    if (j is! Map) return const DeckSpec();
    final low = (j['low'] as num?)?.toInt() ?? 2;
    return DeckSpec(
      decks: ((j['decks'] as num?)?.toInt() ?? 1).clamp(1, 2),
      jokers: ((j['jokers'] as num?)?.toInt() ?? 0).clamp(0, 2),
      low: lows.contains(low) ? low : 2,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DeckSpec && other.decks == decks && other.jokers == jokers && other.low == low;

  @override
  int get hashCode => Object.hash(decks, jokers, low);
}

/// One of the dealer's moves after the deal (the flop, the house's card):
/// [ops] run together as one move. A [repeat] step stays next until a new
/// hand (the house draws as often as it needs).
class DealerStep {
  const DealerStep(this.label, this.done, this.ops, {this.repeat = false});

  /// The dealer's button ("Flop"), and what the log says after the
  /// dealer's name ("dealt the flop").
  final String label, done;
  final List<Map<String, Object?>> ops;
  final bool repeat;
}

/// A game the dealer knows how to deal: how many each, what goes on the
/// table, the dealer's moves after, and which of a player's moves it uses
/// most ([actions] with nothing picked, [picks] with cards picked; any
/// other move is still in the More sheet, as with a real deck).
class DeckGame {
  const DeckGame({
    required this.id,
    required this.name,
    required this.line,
    required this.how,
    required this.tip,
    required this.each,
    this.spec = const DeckSpec(),
    this.min = 2,
    this.max = 10,
    this.startPile = 0,
    this.dealUp = false,
    this.house = false,
    this.pass = 0,
    this.steps = const [],
    this.actions = const [],
    this.picks = const [],
    this.labels = const {},
    this.fixed,
  });

  final String id, name;

  /// What the deal is, in a few words ("2 each, then the flop…").
  final String line;

  /// How it's played, in two or three sentences (the guide).
  final String how;

  /// What to do on a turn, in one short line (under the table).
  final String tip;

  /// Cards each for this many players (0: the whole deck, evenly; any
  /// left over are set aside face down).
  final int Function(int players) each;

  final DeckSpec spec;
  final int min, max;

  /// Cards turned up after the deal to start the discard pile.
  final int startPile;

  /// Everyone's cards dealt face up in front of them (Blackjack).
  final bool dealUp;

  /// The house gets two cards in the middle, the second face down.
  final bool house;

  /// Cards everyone passes after the deal (Hearts), all at once.
  final int pass;

  final List<DealerStep> steps;

  /// A player's moves shown up front: with nothing picked ([actions]) and
  /// with cards picked ([picks]). Names: draw, take, hit, top, topDown,
  /// fold, showHand, takeTrick, takeCards; play, discard, show, give, pass,
  /// swap, muck.
  final List<String> actions, picks;

  /// This game's words for some moves ({'show': 'Lay down'}).
  final Map<String, String> labels;

  bool fits(int players) => players >= min && players <= max;

  /// Your own deal: [n] each (0: none, just a shuffled deck), face up or
  /// not, and how many to turn up for a discard pile.
  static DeckGame custom({int n = 7, bool up = false, int pile = 0}) => DeckGame(
    id: 'custom',
    name: 'Your own deal',
    line: n == 0
        ? 'Just a shuffled deck'
        : '$n each${up ? ', face up' : ''}${pile > 0 ? ', one turned up' : ''}',
    how:
        'Deal any number each and play whatever you like: draw, play cards into the middle, '
        'discard, lay cards down in front of you or hand them to someone.',
    tip: 'Tap cards to pick them, then play, discard or lay them down.',
    each: _none,
    fixed: n,
    min: 1,
    startPile: pile,
    dealUp: up,
    actions: const ['draw', 'take'],
    picks: const ['play', 'discard', 'show', 'give'],
  );

  /// Your own deal's count (instead of [each]).
  final int? fixed;

  /// Cards each for [players].
  int count(int players, int deckSize) {
    if (fixed != null) return fixed!;
    final n = each(players);
    return n == 0 ? deckSize ~/ (players == 0 ? 1 : players) : n;
  }

  /// The game called [id] (null: not one of [deckGames]).
  static DeckGame? byId(String? id) {
    for (final g in deckGames) {
      if (g.id == id) return g;
    }
    return null;
  }
}

int _none(int _) => 0;
int _two(int _) => 2;
int _five(int _) => 5;
int _all(int _) => 0;
int _rummy(int p) => p <= 2 ? 10 : (p <= 4 ? 7 : 6);
int _goFish(int p) => p <= 3 ? 7 : 5;
int _crazy(int p) => p <= 2 ? 7 : 5;

const _burn = {'op': 'burn'};

/// The games the dealer offers, most played first.
const deckGames = [
  DeckGame(
    id: 'holdem',
    name: 'Texas Hold\'em',
    line: '2 each, then the flop, turn and river',
    how:
        'Look at your two cards and bet (the chip bank keeps the chips). The dealer burns one and turns '
        'three (the flop), then one (the turn), then one more (the river). Fold to give up; at the end '
        'everyone left shows.',
    tip: 'Look at your two cards and bet. Fold to give up, show at the end.',
    each: _two,
    max: 10,
    steps: [
      DealerStep('Flop', 'dealt the flop', [
        _burn,
        {'op': 'turn', 'n': 3},
      ]),
      DealerStep('Turn', 'dealt the turn', [
        _burn,
        {'op': 'turn', 'n': 1},
      ]),
      DealerStep('River', 'dealt the river', [
        _burn,
        {'op': 'turn', 'n': 1},
      ]),
    ],
    actions: ['fold', 'showHand'],
    picks: ['show'],
  ),
  DeckGame(
    id: 'draw5',
    name: 'Five-card draw',
    line: '5 each, swap up to 3',
    how:
        'Bet, then pick the cards you don\'t want and swap them for new ones (up to 3, or 4 with an Ace). '
        'Bet again, then show.',
    tip: 'Pick the cards you don\'t want, then Swap. Bet, then show.',
    each: _five,
    max: 6,
    actions: ['fold', 'showHand'],
    picks: ['swap'],
  ),
  DeckGame(
    id: 'rummy',
    name: 'Rummy',
    line: '7 each (10 for two), one turned up',
    how:
        'On your turn draw from the deck or take the top of the pile, lay down sets (three of a kind) '
        'and runs (three in a row of one suit), then discard one. Empty your hand to win.',
    tip: 'Draw or take the pile\'s top card, lay down sets and runs, discard one.',
    each: _rummy,
    max: 6,
    startPile: 1,
    actions: ['draw', 'take'],
    picks: ['show', 'discard'],
    labels: {'show': 'Lay down'},
  ),
  DeckGame(
    id: 'gofish',
    name: 'Go Fish',
    line: '7 each (5 for four or more)',
    how:
        'Ask someone for a rank you hold ("Any sevens?"). They give you all they have; none, and you go '
        'fish from the deck. Lay down every four of a kind; most fours wins.',
    tip: 'Ask someone for a rank. They give you theirs, or you go fish.',
    each: _goFish,
    max: 6,
    actions: ['draw'],
    picks: ['give', 'show'],
    labels: {'draw': 'Go fish', 'show': 'Lay down'},
  ),
  DeckGame(
    id: 'crazy8',
    name: 'Crazy Eights',
    line: '7 each (5 for three or more), one turned up',
    how:
        'Play a card on the pile that matches its suit or its rank; an eight goes on anything and you '
        'name the next suit. Can\'t play? Draw. First to empty their hand wins.',
    tip: 'Play a card matching the pile\'s suit or rank (eights are wild), or draw.',
    each: _crazy,
    max: 7,
    startPile: 1,
    actions: ['draw'],
    picks: ['discard'],
    labels: {'discard': 'Play on the pile'},
  ),
  DeckGame(
    id: 'hearts',
    name: 'Hearts',
    line: 'All dealt, pass 3, play tricks',
    how:
        'Pass 3 cards, then play tricks: follow the suit led if you can; the highest card of that suit '
        'takes the trick. Each heart you take is a point, the Queen of spades 13. Fewest points wins.',
    tip: 'Follow the suit led if you can; the highest of it takes the trick.',
    each: _all,
    min: 3,
    max: 6,
    pass: 3,
    actions: ['takeTrick'],
    picks: ['play', 'pass'],
  ),
  DeckGame(
    id: 'spades',
    name: 'Spades',
    line: 'All dealt (13 each for four), play tricks',
    how:
        'Bid how many tricks you\'ll take (the score counter has a Spades sheet), then play tricks: '
        'follow suit if you can; a spade beats any other suit.',
    tip: 'Follow suit if you can; spades beat the rest. Highest takes the trick.',
    each: _all,
    max: 6,
    actions: ['takeTrick'],
    picks: ['play'],
  ),
  DeckGame(
    id: 'euchre',
    name: 'Euchre',
    line: '24 cards (9 to Ace), 5 each, one turned up',
    how:
        'Order up the turned card as trumps or pass; if it\'s ordered, the dealer takes it and puts one '
        'away. Then play tricks: follow suit; the Jacks of trumps\' colour are the best cards.',
    tip: 'Order up the turned card or pass, then follow suit and take tricks.',
    each: _five,
    spec: DeckSpec(low: 9),
    max: 4,
    startPile: 1,
    actions: ['takeTrick', 'take'],
    picks: ['play', 'muck'],
  ),
  DeckGame(
    id: 'blackjack',
    name: 'Blackjack',
    line: '2 each face up, the house one up, one down',
    how:
        'Get closer to 21 than the house without going over (picture cards 10, Aces 1 or 11). Hit to '
        'take a card, stop when you\'re happy. Then the house turns its card and draws to 17.',
    tip: 'Hit to take a card, stop when you\'re happy. Over 21 is bust.',
    each: _two,
    max: 7,
    dealUp: true,
    house: true,
    steps: [
      DealerStep('Turn the house card', 'turned the house card', [
        {'op': 'reveal'},
      ]),
      DealerStep('House draws', 'drew a card for the house', [
        {'op': 'turn', 'n': 1},
      ], repeat: true),
    ],
    actions: ['hit'],
  ),
  DeckGame(
    id: 'war',
    name: 'War',
    line: 'The whole deck dealt, turn and compare',
    how:
        'Everyone turns their top card; the highest takes them all into their pile. A tie is war: three '
        'face down, then one up, and the highest takes the lot. Win every card to win.',
    tip: 'Everyone turns their top card; the highest takes them all.',
    each: _all,
    max: 4,
    actions: ['top', 'takeCards', 'topDown'],
  ),
];
