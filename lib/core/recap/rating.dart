import 'dart:math';

import 'package:duel_engine/difficulty.dart';

/// Every game with a rank (and mastery), by id, as the store's checklist
/// says it. (A test holds it against the catalog.)
const rankedGames = <String, String>{
  'holdem': 'Poker',
  'blackjack': 'Blackjack',
  'spades': 'Spades',
  'hearts': 'Hearts',
  'gofish': 'Go Fish',
  'bs': 'BS',
  'crazy8': 'Crazy Eights',
  'gops': 'Goofspiel',
  'blitz': 'Blitz',
  'bank': 'Bank!',
  'farkle': 'Farkle',
  'liars': 'Liar\'s Dice',
  'sunk': 'Sunk',
  'mahjong': 'Mahjong',
  'connect4': 'Four in a Row',
};

/// Your rank in one game: an Elo number, how many games are in it, the
/// highest it's been and where it has been lately.
class Rating {
  Rating({this.value = Ratings.start, this.games = 0, this.best = 0, List<int>? past}) : past = past ?? [];

  double value;
  int games;

  /// The highest since it settled ([placed]); 0 = not yet.
  int best;

  /// The last [keep] numbers, the newest last.
  final List<int> past;

  static const keep = 20;

  int get shown => value.round();

  /// Enough games in to mean something (until then it moves fast).
  bool get placed => games >= Ratings.placing;

  /// What the last game did to it.
  int get lastChange => past.length < 2 ? 0 : past.last - past[past.length - 2];

  void moveTo(double to) {
    if (past.isEmpty) past.add(shown);
    value = to.clamp(Ratings.lowest, Ratings.highest).toDouble();
    games++;
    past.add(shown);
    if (past.length > keep) past.removeAt(0);
    if (placed) best = max(best, shown);
  }

  List<Object?> toJson() => [(value * 10).round() / 10, games, best, past];

  static Rating? fromJson(Object? j) {
    if (j case [final num value, final int games, final int best, final List<Object?> past]) {
      return Rating(value: value.toDouble(), games: games, best: best, past: past.whereType<int>().toList());
    }
    return null;
  }
}

/// How one game's numbers are spread: how much a better player really wins
/// ([spread]: 400 is chess's, more = more luck; [duel] with just the two of
/// you, when that's different) and what bots of each level are worth in it. Measured, not guessed: `tool/balance/ratings.dart`
/// plays the bots against each other and prints this table.
class RatingScale {
  const RatingScale(this.spread, this.bots, {double? duel}) : duel = duel ?? spread;

  final double spread, duel;

  /// Easy, Normal, Hard, Extra Hard.
  final List<int> bots;

  int bot(Difficulty d) => bots[d.index];
}

/// The ranking: Elo, against everyone at the table at once.
///
/// Easy bots are worth 800 and Hard 1200 in every game, so a number means
/// the same everywhere; how often a better player actually wins is in each
/// game's own [RatingScale.spread], so luck is paid for: losing to a Hard
/// bot at Go Fish costs little, because everyone does.
abstract final class Ratings {
  static const start = 1000.0;
  static const lowest = 100.0, highest = 3000.0;

  /// Games before a rank settles.
  static const placing = 10;

  static const _usual = RatingScale(900, [800, 1000, 1200, 1300]);

  // (Extra Hard is never put above 1500 nor below Hard, and no spread above
  // 2000: `ratings.dart` says why.)
  static const scales = <String, RatingScale>{
    'spades': RatingScale(390, [800, 1050, 1200, 1500], duel: 790),
    'hearts': RatingScale(960, [800, 1020, 1200, 1290]),
    'gofish': RatingScale(1290, [800, 1030, 1200, 1260], duel: 1200),
    'bs': RatingScale(2000, [800, 1060, 1200, 1250], duel: 660),
    'crazy8': RatingScale(2000, [800, 1040, 1200, 1270], duel: 660),
    'gops': RatingScale(2000, [800, 1010, 1200, 1500], duel: 1010),
    'blitz': RatingScale(2000, [800, 1030, 1200, 1500], duel: 700),
    'bank': RatingScale(2000, [800, 1090, 1200, 1500], duel: 1030),
    'farkle': RatingScale(960, [800, 1050, 1200, 1200], duel: 920),
    'liars': RatingScale(1730, [800, 1070, 1200, 1350], duel: 810),
    'sunk': RatingScale(450, [800, 1100, 1200, 1270], duel: 300),
    'mahjong': RatingScale(710, [800, 1070, 1200, 1260]),
    'connect4': RatingScale(660, [800, 1040, 1200, 1500]),
    // `tool/poker/rank.dart table`: alone and six at a table.
    'holdem': RatingScale(1100, [800, 1080, 1200, 1260]),
    // `tool/balance/blackjack_rating.dart`: nobody plays anybody, so only
    // what bots of each level are worth when they play by the book.
    'blackjack': RatingScale(900, [800, 1000, 1200, 1350]),
  };

  static RatingScale scale(String gameId) => scales[gameId] ?? _usual;

  /// What a bot of level [d] is worth in [gameId].
  static int bot(String gameId, Difficulty d) => scale(gameId).bot(d);

  /// The share of points [mine] should take off [theirs] ([duel]: with
  /// nobody else at the table).
  static double expected(String gameId, double mine, double theirs, {bool duel = false}) {
    final s = scale(gameId);
    return 1 / (1 + pow(10, (theirs - mine) / (duel ? s.duel : s.spread)));
  }

  /// How far one game can move it. (Tried out by `ratings.dart settle`:
  /// bigger steps early on only swing more, smaller ones take too long.)
  static double step(int games) => games < placing
      ? 56
      : games < 30
      ? 30
      : 20;

  /// One game: against each of [others] (their rank) you scored 1 (ahead),
  /// 0.5 (level) or 0. [weight]: how much of a game it was.
  static void played(
    String gameId,
    Rating r,
    List<({double rating, double score})> others, {
    double weight = 1,
  }) {
    if (others.isEmpty) return;
    var sum = 0.0;
    for (final o in others) {
      sum += o.score - expected(gameId, r.value, o.rating, duel: others.length == 1);
    }
    r.moveTo(r.value + step(r.games) * weight * sum / others.length);
  }

  /// A game that shows how well you played rather than whether you won
  /// (Blackjack: how close to the book): the rank moves towards what that
  /// play is worth, by [weight] (0..1).
  static void showed(Rating r, double worth, {required double weight}) =>
      r.moveTo(r.value + (worth - r.value) * weight.clamp(0.0, 1.0));

  /// How much better a rank wins at poker's cash tables: big blinds a hand
  /// for each point, and how far one hand swings either way. Measured by
  /// `tool/poker/rank.dart cash`.
  static const cashEdge = 0.0025, cashSwing = 17.0;

  /// [hands] at a cash table, [won] big blinds each on average, against
  /// others worth [table]. A lucky evening counts for little: the more
  /// hands, the more it says.
  static void sat(Rating r, {required double won, required int hands, required double table}) {
    // Where you might truly be, either side of the number you have.
    final unsure = r.placed ? 120.0 : 220.0;
    final says = hands * pow(cashEdge * unsure / cashSwing, 2);
    showed(r, table + (won / cashEdge).clamp(-600.0, 600.0), weight: says / (1 + says));
  }

  /// The number in words: the strongest bots you're level with.
  static String words(String gameId, int rating) {
    final s = scale(gameId).bots;
    if (rating >= max(s[3], s[2] + 60) + 100) return 'Better than any bot here';
    if (rating >= max(s[3], s[2] + 60) - 30) return 'Level with Extra Hard bots';
    if (rating >= s[2] - 30) return 'Level with Hard bots';
    if (rating >= s[1] - 30) return 'Level with Normal bots';
    if (rating >= s[0] - 30) return 'Level with Easy bots';
    return 'Room to climb';
  }
}
