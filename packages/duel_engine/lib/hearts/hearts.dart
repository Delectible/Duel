import 'dart:math';

import '../cards.dart';
import '../veil.dart';

/// What happened, in order: the commentary and animations read these.
sealed class HeartsEvent {
  const HeartsEvent();
}

/// Everyone passed three cards at once ([by] seats along; 0: a hold hand,
/// nothing passed), and [leader] has the 2 of clubs.
class Passed extends HeartsEvent {
  const Passed(this.by, this.leader);
  final int by;
  final int leader;
}

class Played extends HeartsEvent {
  const Played(this.player, this.card);
  final int player;
  final PlayingCard card;
}

/// The first heart of the hand was played: they may be led now.
class HeartsBroken extends HeartsEvent {
  const HeartsBroken(this.player);
  final int player;
}

class TrickTaken extends HeartsEvent {
  const TrickTaken(this.player, this.cards, this.number);
  final int player;

  /// (player, card) in the order played.
  final List<(int, PlayingCard)> cards;

  /// 1 to 13 (17 with three players).
  final int number;

  int get points => cards.fold(0, (sum, c) => sum + Hearts.worth(c.$2));
}

class HandScored extends HeartsEvent {
  const HandScored({required this.taken, required this.points, required this.scores, this.moon});

  /// Points in the tricks each player took.
  final List<int> taken;

  /// What went on each score (as [taken], but for a shot moon).
  final List<int> points;

  /// Everyone's score after the hand.
  final List<int> scores;

  /// Who took all 26 (shot the moon).
  final int? moon;
}

class GameWon extends HeartsEvent {
  const GameWon(this.winners);
  final List<int> winners;
}

enum HeartsPhase { pass, play, handOver, gameOver }

/// Hearts, 3 or 4 players, each for themselves; the fewest points win.
/// Pure Dart, no Flutter.
///
/// - The whole deck is dealt: 13 cards each, or 17 with three players (the
///   2 of diamonds sits out).
/// - Everyone passes three cards, all at once: left, right, across, then a
///   hand with no pass (three players: left, right, none), and round again.
/// - The 2 of clubs leads. Follow suit if you can; the highest card of the
///   suit led takes the trick and leads next. No hearts and no Queen of
///   spades on the first trick (unless that's all you have). Hearts can't
///   be led until one has been played (unless that's all you have).
/// - Each heart taken is a point, the Queen of spades 13. All 26 in one
///   hand shoots the moon: nothing for you, 26 for everyone else.
/// - Once someone reaches [target] the lowest score wins (a tie shares it).
class Hearts {
  Hearts({required this.players, this.target = 50, Random? rng, this.dealer = 0, this.veil})
    : assert(players == 3 || players == 4),
      rng = rng ?? Random() {
    scores = List.filled(players, 0);
    _startHand();
  }

  final int players;
  final int target;
  final Random rng;

  /// Online: what this side may see (null: everything).
  final Veil? veil;

  static const queen = PlayingCard(12, Suit.spades);
  static const two = PlayingCard(2, Suit.clubs);

  /// All the points in a hand.
  static const allPoints = 26;

  /// What [c] costs whoever takes it.
  static int worth(PlayingCard c) => c.isHidden
      ? 0
      : c.suit == Suit.hearts
      ? 1
      : c == queen
      ? 13
      : 0;

  int dealer;

  /// Tricks (and cards each) in a hand.
  int get tricks => tricksFor(players);
  static int tricksFor(int players) => players == 3 ? 17 : 13;

  /// How far each hand's cards are passed, seats to the left (0: a hold).
  static int passes(int players, int hand) =>
      (players == 3 ? const [1, 2, 0] : const [1, 3, 2, 0])[(hand - 1) % players];

  /// This hand's pass, in seats to the left (0: nobody passes).
  int get passBy => passes(players, handNumber);

  int passTo(int player) => (player + passBy) % players;
  int passFrom(int player) => (player - passBy) % players;

  late List<List<PlayingCard>> hands;
  late List<int> scores;

  /// The cards each player passed on this hand, once everyone has.
  late List<List<PlayingCard>> passed;

  /// The cards each player was passed this hand.
  late List<List<PlayingCard>> received;

  /// Points in the tricks each player has taken this hand.
  late List<int> taken;

  /// The trick being played: (player, card) in order.
  List<(int, PlayingCard)> trick = [];

  /// Every card played this hand (card memory for bots).
  final Set<PlayingCard> seen = {};

  var heartsBroken = false;
  var tricksPlayed = 0;
  var phase = HeartsPhase.pass;

  /// Whose turn it is to play (while passing: nobody's).
  late int turn;

  /// Hands dealt so far (1 while playing the first).
  var handNumber = 0;

  /// The lowest score, or everyone who shares it (null while playing).
  List<int>? winners;

  final List<HeartsEvent> events = [];

  /// Where this hand's events start in [events].
  var handStart = 0;

  Iterable<HeartsEvent> get handEvents => events.skip(handStart);

  bool get isOver => phase == HeartsPhase.gameOver;

  void _startHand() {
    handNumber++;
    handStart = events.length;
    hands = [for (var p = 0; p < players; p++) <PlayingCard>[]];
    passed = [for (var p = 0; p < players; p++) const []];
    received = [for (var p = 0; p < players; p++) const []];
    taken = List.filled(players, 0);
    trick = [];
    seen.clear();
    heartsBroken = false;
    tricksPlayed = 0;
    turn = (dealer + 1) % players;
    var deck = [
      for (final c in PlayingCard.fullDeck)
        if (players == 4 || c != const PlayingCard(2, Suit.diamonds)) c,
    ]..shuffle(rng);
    deck = veil?.cover(deck) ?? deck;
    for (final (i, c) in deck.indexed) {
      final p = (dealer + 1 + i) % players;
      hands[p].add(veil?.give(p, c) ?? c);
    }
    phase = HeartsPhase.pass;
  }

  /// Whether [player] could pass [cards] now.
  bool canPass(int player, List<PlayingCard> cards) =>
      phase == HeartsPhase.pass &&
      passBy != 0 &&
      cards.length == 3 &&
      cards.toSet().length == 3 &&
      cards.every(hands[player].contains);

  /// Everyone's three cards change hands at once ([cards], by player;
  /// face down where this phone can't see them; empty in a hold hand), and
  /// the 2 of clubs is to lead.
  void swap([List<List<PlayingCard>> cards = const []]) {
    if (phase != HeartsPhase.pass) throw StateError('Not passing');
    if (passBy != 0) {
      if (cards.length != players) throw ArgumentError('Everyone passes');
      for (final (p, c) in cards.indexed) {
        final hidden = c.length == 3 && c.every((x) => x.isHidden) && veiled(hands[p]);
        if (!hidden && !canPass(p, c)) throw ArgumentError('Pass three of your cards');
      }
      for (final (p, c) in cards.indexed) {
        c.forEach(hands[p].remove);
      }
      passed = [
        for (final c in cards) [...c],
      ];
      received = [
        for (var p = 0; p < players; p++) [for (final c in cards[passFrom(p)]) veil?.give(p, c) ?? c],
      ];
      for (var p = 0; p < players; p++) {
        hands[p].addAll(received[p]);
      }
    }
    // Who has the 2 of clubs, counted from the dealer: they're about to
    // play it, and a phone may not be able to tell.
    final holder = hands.indexWhere((h) => h.contains(two));
    final told = veil?.tell((holder - dealer) % players);
    turn = told == null ? holder : (dealer + told) % players;
    phase = HeartsPhase.play;
    events.add(Passed(passBy, turn));
  }

  Suit? get ledSuit => trick.isEmpty ? null : trick.first.$2.suit;

  /// The cards [player] may play now.
  List<PlayingCard> legal(int player) {
    if (phase != HeartsPhase.play || player != turn) return const [];
    final hand = hands[player];
    final led = ledSuit;
    List<PlayingCard> or(Iterable<PlayingCard> some) => some.isEmpty ? hand : some.toList();
    if (led == null) {
      if (tricksPlayed == 0) return or(hand.where((c) => c == two));
      return heartsBroken ? hand : or(hand.where((c) => c.suit != Suit.hearts));
    }
    final follow = hand.where((c) => c.suit == led).toList();
    if (follow.isNotEmpty) return follow;
    return tricksPlayed == 0 ? or(hand.where((c) => worth(c) == 0)) : hand;
  }

  /// Who's taking the trick so far: (player, card).
  (int, PlayingCard)? get winning {
    if (trick.isEmpty) return null;
    final led = trick.first.$2.suit;
    return trick.reduce((a, b) => b.$2.suit == led && b.$2.rank > a.$2.rank ? b : a);
  }

  void play(int player, PlayingCard card) {
    // (Another player's hand, face down here: the referee checked it.)
    final ok = veiled(hands[player])
        ? phase == HeartsPhase.play && player == turn
        : legal(player).contains(card);
    if (!ok) throw StateError('Can not play $card now');
    takeFrom(hands[player], card);
    trick.add((player, card));
    seen.add(card);
    events.add(Played(player, card));
    if (card.suit == Suit.hearts && !heartsBroken) {
      heartsBroken = true;
      events.add(HeartsBroken(player));
    }
    if (trick.length < players) {
      turn = (turn + 1) % players;
      return;
    }
    final (w, _) = winning!;
    tricksPlayed++;
    final won = TrickTaken(w, trick, tricksPlayed);
    taken[w] += won.points;
    events.add(won);
    trick = [];
    turn = w;
    if (tricksPlayed == tricks) scoreHand();
  }

  /// Scores the hand (called after the last trick; tests call it directly).
  void scoreHand() {
    final moon = taken.indexOf(allPoints);
    final points = [for (var p = 0; p < players; p++) moon < 0 ? taken[p] : (p == moon ? 0 : allPoints)];
    for (var p = 0; p < players; p++) {
      scores[p] += points[p];
    }
    events.add(
      HandScored(taken: [...taken], points: points, scores: [...scores], moon: moon < 0 ? null : moon),
    );
    if (scores.any((s) => s >= target)) {
      final low = scores.reduce(min);
      winners = [
        for (var p = 0; p < players; p++)
          if (scores[p] == low) p,
      ];
      phase = HeartsPhase.gameOver;
      events.add(GameWon(winners!));
    } else {
      phase = HeartsPhase.handOver;
    }
  }

  /// Deal the next hand (the deal moves one seat left).
  void nextHand() {
    if (phase != HeartsPhase.handOver) throw StateError('Hand not over');
    dealer = (dealer + 1) % players;
    _startHand();
  }
}
