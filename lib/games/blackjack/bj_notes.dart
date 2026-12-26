import 'dart:math';

import 'package:duel_engine/blackjack/bj_bot.dart';
import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';

import '../../core/avatars/faces.dart';
import '../../core/recap/coaching.dart';
import '../../core/recap/recap.dart';

/// The catalog's id for Blackjack Tables.
const bjGameId = 'blackjack';

/// Rounds you play at a table before leaving writes the session down.
const bjSessionRounds = 5;

/// The book's move: basic strategy, plus late surrender (hard 16 against
/// 9, 10 or an Ace; hard 15 against a 10) where the house allows it.
BjMove bjBook(BjHand h, PlayingCard up, List<BjMove> allowed) {
  final book = basicStrategy(h, up, allowed);
  if (book == BjMove.split || !allowed.contains(BjMove.surrender) || h.soft) return book;
  final d = bjValue(up), t = h.total;
  return (t == 16 && d >= 9) || (t == 15 && d == 10) ? BjMove.surrender : book;
}

/// How a move strayed from the book (each a trait key).
enum BjSlip {
  hitShouldStand,
  standShouldHit,
  noDouble,
  badDouble,
  noSplit,
  badSplit,
  noSurrender,
  badSurrender,
}

/// How [chosen] strays from the book for [h] against [up], or null if
/// it's the book's move.
BjSlip? bjSlip(BjHand h, PlayingCard up, List<BjMove> allowed, BjMove chosen) {
  final book = bjBook(h, up, allowed);
  if (chosen == book) return null;
  if (chosen == BjMove.split) return BjSlip.badSplit;
  if (book == BjMove.split) return BjSlip.noSplit;
  if (chosen == BjMove.surrender) return BjSlip.badSurrender;
  if (book == BjMove.surrender) return BjSlip.noSurrender;
  if (chosen == BjMove.double) return BjSlip.badDouble;
  if (book == BjMove.double) return BjSlip.noDouble;
  return chosen == BjMove.hit ? BjSlip.hitShouldStand : BjSlip.standShouldHit;
}

/// Insurance only pays with a true count of +3 or more.
const bjInsureCount = 3;

/// Every move made in [r], with the hand as it stood: replayed from the
/// round's events (splits included).
List<({int seat, List<PlayingCard> cards, BjMove move})> bjMovesOf(BjRound r) {
  final hands = [
    for (var s = 0; s < r.seats; s++) <List<PlayingCard>>[[]],
  ];
  final out = <({int seat, List<PlayingCard> cards, BjMove move})>[];
  for (final e in r.events) {
    switch (e) {
      case BjDealt(:final seat, :final hand, :final card) when seat >= 0:
        while (hands[seat].length <= hand) {
          hands[seat].add([]);
        }
        hands[seat][hand].add(card);
      case BjMoved(:final seat, :final hand, :final move):
        out.add((seat: seat, cards: [...hands[seat][hand]], move: move));
        if (move == BjMove.split) {
          final h = hands[seat][hand];
          hands[seat].insert(hand + 1, [h.removeLast()]);
        }
      default:
        break;
    }
  }
  return out;
}

/// Someone at the table this session.
class BjPlayed {
  BjPlayed(this.who, {this.bot = true});

  Persona who;
  bool bot;
  final Traits traits = {};

  /// Chips won (lost: below 0) this session.
  int net = 0;
}

/// One sitting at a table: what you and everyone you sat with did, round
/// by round, and how your decisions compared with the book. Written down
/// as one game when you leave (after [bjSessionRounds] rounds).
class BjSession {
  final Traits you = {};
  int net = 0;

  /// Everyone else, by name.
  final Map<String, BjPlayed> others = {};

  /// Rounds in a row by the book (this one so far: [_slipped]).
  int _run = 0;
  bool _slipped = false;

  int get rounds => you['rounds'] ?? 0;

  static void _add(Traits t, String k, [int n = 1]) => t[k] = (t[k] ?? 0) + n;

  /// You chose [m] for [h] against [up] with [allowed] open.
  void decided(BjHand h, PlayingCard up, List<BjMove> allowed, BjMove m) {
    _add(you, 'decisions');
    final slip = bjSlip(h, up, allowed, m);
    if (slip == null) {
      _add(you, 'byBook');
    } else {
      _add(you, slip.name);
      _add(you, 'slips');
      _slipped = true;
    }
  }

  /// Your answer to insurance; [trueCount] is the shoe's (null: unknown,
  /// online).
  void insured(bool yes, {double? trueCount}) {
    _add(you, 'offered');
    if (!yes) return;
    _add(you, 'insured');
    if ((trueCount ?? 0) < bjInsureCount) {
      _add(you, 'badInsure');
      _add(you, 'slips');
      _slipped = true;
    }
  }

  /// A bet of [amount] at the start of a round ([who] null: you), at a
  /// table whose most is [most].
  void betMade(Persona? who, int amount, int most) {
    final t = who == null ? you : others.putIfAbsent(who.name, () => BjPlayed(who)).traits;
    _add(t, 'betSum', amount);
    _add(t, 'bets');
    if (amount * 2 >= most) _add(t, 'bigBets');
  }

  /// The round [r] is settled: [youSeat] is you, [seats] who sat where.
  void settled(BjRound r, int youSeat, List<({Persona who, bool bot})?> seats) {
    final up = r.upCard;
    Traits of(int s) {
      if (s == youSeat) return you;
      final w = seats[s]!;
      return others.putIfAbsent(w.who.name, () => BjPlayed(w.who, bot: w.bot)).traits;
    }

    for (final m in bjMovesOf(r)) {
      if (m.seat != youSeat && seats[m.seat] == null) continue;
      final t = of(m.seat);
      _add(t, switch (m.move) {
        BjMove.hit => 'hits',
        BjMove.stand => 'stands',
        BjMove.double => 'doubles',
        BjMove.split => 'splits',
        BjMove.surrender => 'surrenders',
      });
      final total = bjTotal(m.cards);
      if (m.move == BjMove.stand &&
          !total.soft &&
          total.total >= 12 &&
          total.total <= 16 &&
          bjValue(up) >= 7) {
        _add(t, 'stiffStands');
      }
    }
    for (final s in r.inPlay) {
      if (s != youSeat && seats[s] == null) continue;
      final t = of(s);
      _add(t, 'rounds');
      if (r.insurance[s] > 0 && s != youSeat) _add(t, 'insured');
      for (final h in r.hands[s]) {
        _add(t, 'hands');
        if (h.bust) _add(t, 'busts');
        if (h.result == BjResult.blackjack) _add(t, 'blackjacks');
        if (h.result == BjResult.win || h.result == BjResult.blackjack) _add(t, 'handsWon');
        if (h.cards.length >= 5 && h.total == 21) _add(t, 'fiveCard21');
      }
      if (s == youSeat) {
        net += r.net(s);
      } else {
        others[seats[s]!.who.name]!.net += r.net(s);
      }
    }
    if (r.hands[youSeat].isNotEmpty) {
      _run = _slipped ? 0 : _run + 1;
      you['bookRun'] = max(you['bookRun'] ?? 0, _run);
    }
    _slipped = false;
  }

  /// The session as one game: you first if you left up, everyone else by
  /// what they won (the [most] who played most hands); null until you've
  /// played [bjSessionRounds] rounds.
  GameRecap? recap({
    required Persona me,
    required String Function(int) money,
    Difficulty? difficulty,
    bool online = false,
    int most = 4,
    String title = 'Blackjack Tables',
  }) {
    if (rounds < bjSessionRounds) return null;
    final met =
        (others.values.where((o) => (o.traits['hands'] ?? 0) > 0).toList()
              ..sort((a, b) => (b.traits['hands'] ?? 0).compareTo(a.traits['hands'] ?? 0)))
            .take(most)
            .toList();
    final nets = [net, for (final o in met) o.net];
    final places = placesFrom(nets, winner: net > 0 ? 0 : null);
    String line(int n) => n == 0 ? 'Even' : '${n > 0 ? '+' : '-'}${money(n.abs())}';
    final players = [
      RecapPlayer(
        who: me,
        place: places[0],
        line: line(net),
        traits: {...you, 'games': 1, if (net > 0) 'wins': 1},
        you: true,
        bot: false,
      ),
      for (final (i, o) in met.indexed)
        RecapPlayer(
          who: o.who,
          place: places[i + 1],
          line: line(o.net),
          traits: {...o.traits, 'games': 1},
          bot: o.bot,
        ),
    ]..sort((a, b) => a.place.compareTo(b.place));
    return GameRecap(
      gameId: bjGameId,
      title: title,
      difficulty: difficulty,
      online: online,
      notes: const BjNotes(),
      players: players,
    );
  }
}

class BjNotes extends GameNotes {
  const BjNotes();

  @override
  Set<String> get highs => const {'bookRun'};

  @override
  String winOne(String title) => 'Leave a table up';

  @override
  String winMany(String title, String n) => 'Leave a table up $n times';

  @override
  String get atHard => 'at a Hard table';

  @override
  List<String> notes(Traits t, {required int players}) {
    final hands = t['hands'] ?? 0;
    if (hands < 5) return const [];
    final decisions = t['decisions'] ?? 0;
    return [
      if (decisions >= 10 && (t['byBook'] ?? 0) >= decisions * 0.95) 'Plays by the book',
      if ((t['stiffStands'] ?? 0) >= 2 && (t['stiffStands'] ?? 0) * 8 >= hands) 'Stands on stiffs',
      if ((t['doubles'] ?? 0) >= 2 && (t['doubles'] ?? 0) * 7 >= hands) 'Doubles a lot',
      if ((t['splits'] ?? 0) >= 2 && (t['splits'] ?? 0) * 10 >= hands) 'Splits a lot',
      if ((t['busts'] ?? 0) >= 3 && (t['busts'] ?? 0) * 4 >= hands) 'Busts a lot',
      if ((t['insured'] ?? 0) >= 2) 'Buys insurance',
      if ((t['surrenders'] ?? 0) >= 2) 'Gives up hands',
      if ((t['blackjacks'] ?? 0) >= 2 && (t['blackjacks'] ?? 0) * 10 >= hands) 'Gets the blackjacks',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final decisions = t['decisions'] ?? 0;
    if (decisions + (t['offered'] ?? 0) == 0) return const [];
    String times(int n) => n == 1 ? 'once' : '$n times';
    final slips = [
      for (final s in BjSlip.values)
        if ((t[s.name] ?? 0) > 0) (s, t[s.name]!),
      if ((t['badInsure'] ?? 0) > 0) (null, t['badInsure']!),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final total = t['slips'] ?? 0;
    return [
      for (final (s, n) in slips)
        switch (s) {
          BjSlip.hitShouldStand => CoachTip(
            'Let the dealer bust',
            'You hit ${times(n)} when the book stands. Stand on 17 or more. With 13 to 16, stand when the dealer '
                'shows 2 to 6, and with 12 against a 4, 5 or 6: the dealer has to draw and busts often.',
            todo: 'When the dealer shows 2 to 6, stand on 13 or more.',
          ),
          BjSlip.standShouldHit => CoachTip(
            'Hit your stiffs',
            'You stood ${times(n)} when the book hits. With 12 to 16 against a 7 or higher, the dealer usually '
                'makes 17 or more, so standing loses more often than hitting. Always hit a soft 17 or less, and a '
                'soft 18 against a 9, 10 or Ace.',
            todo: 'Against a 7 or higher, hit until you have 17.',
          ),
          BjSlip.noDouble => CoachTip(
            'Double when you\'re ahead',
            'You missed a double ${times(n)}. Double 11 against anything, 10 against 2 to 9, 9 against 3 to 6, and '
                'soft hands (an Ace with a 2 to 7) against the dealer\'s weak 4, 5 and 6. That\'s where the money '
                'is made.',
            todo: 'Double every 11, and every 10 against a 9 or lower.',
          ),
          BjSlip.badDouble => CoachTip(
            'Double only the good spots',
            'You doubled ${times(n)} when the book doesn\'t. Doubling puts more in for one card: do it with 9, 10 '
                'or 11, or a soft hand against a weak dealer card, not with 12 or more or against a 10 or an Ace.',
            todo: 'Double only on 9, 10 or 11.',
          ),
          BjSlip.noSplit => CoachTip(
            'Split the right pairs',
            'You didn\'t split ${times(n)} when the book does. Always split Aces and 8s. Split 2s, 3s and 7s '
                'against 2 to 7, 6s against 2 to 6, 9s against anything but 7, 10 or Ace.',
            todo: 'Split every pair of Aces and 8s, whatever the dealer shows.',
          ),
          BjSlip.badSplit => CoachTip(
            'Keep your 10s',
            'You split ${times(n)} when the book doesn\'t. Never split 10s (20 is a winner) or 5s (10 is a '
                'double). Split only the pairs the book says.',
            todo: 'Never split 10s or 5s.',
          ),
          BjSlip.noSurrender => CoachTip(
            'Give up the worst hands',
            'You played on ${times(n)} when the book gives up. Hard 16 against a 9, 10 or Ace, and hard 15 against '
                'a 10, lose about three times in four: half your bet back is better.',
            todo: 'Give up a hard 16 against a 9, 10 or Ace.',
          ),
          BjSlip.badSurrender => CoachTip(
            'Play it out',
            'You gave up ${times(n)} when the book plays on. Surrender only hard 15 or 16 against the dealer\'s '
                'strongest cards; anything else is worth playing.',
            todo: 'Give up only a hard 15 or 16. Play everything else.',
          ),
          null => CoachTip(
            'Skip insurance',
            'You bought insurance ${times(n)}. It pays 2 to 1, but the dealer has blackjack under an Ace less than '
                'a third of the time, so it loses in the long run. Say no, unless you count cards and the shoe is '
                'rich in 10s (a true count of +3 or more).',
            todo: 'Say no to insurance every time.',
          ),
        },
      if (decisions >= 5 && total == 0)
        const CoachTip(
          'By the book',
          'Every decision matched basic strategy. That\'s as well as blackjack can be played without counting.',
          good: true,
        )
      else if (decisions >= 10 && total * 10 <= decisions)
        CoachTip(
          'Nearly by the book',
          '${decisions - total} of your $decisions decisions matched basic strategy.',
          good: true,
        ),
      if (won)
        const CoachTip('Up on the house', 'You left the table with more than you sat down with.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure('book', 'Moves by the book', of: ['byBook'], per: ['decisions'], low: 0.9, least: 5, weight: 1.3),
    Measure(
      'doubles',
      'Good doubles you took',
      of: ['doubles', '-badDouble'],
      per: ['doubles', '-badDouble', 'noDouble'],
      low: 0.8,
      least: 2,
      weight: 0.8,
      tooLow: Fix('Double when you\'re ahead', 'Double every 11, and every 10 against a 9 or lower.'),
    ),
    Measure(
      'insure',
      'Insurance bought',
      of: ['badInsure'],
      per: ['offered'],
      high: 0,
      tooHigh: Fix('Skip insurance', 'Say no to insurance every time.'),
    ),
    Measure('busts', 'Hands that went bust', of: ['busts'], per: ['hands'], high: 0.22, least: 5, weight: 0),
    Measure('won', 'Hands you won', of: ['handsWon'], per: ['hands'], low: 0.4, least: 5, weight: 0),
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.natural',
      'Blackjack!',
      'Get a blackjack.',
      50,
      (g, _) => (g.you!.traits['blackjacks'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.five',
      'Five-card 21',
      'Make 21 with five cards or more.',
      100,
      (g, _) => (g.you!.traits['fiveCard21'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.book',
      'By the book',
      'Play 20 rounds in a row by basic strategy.',
      150,
      (g, _) => (g.you!.traits['bookRun'] ?? 0) >= 20,
    ),
  ];
}

/// Blackjack Showdown with the party: everyone plays their own hands
/// against the dealer, side by side, and finishes on a pile of chips. The
/// notes lead with a line on how each one played (bets, then a habit),
/// even after a short game.
class ShowdownNotes extends BjNotes {
  const ShowdownNotes();

  /// "Bet big, doubled 3 times", "Small steady bets, stood on stiffs".
  static String? style(Traits t) {
    final bets = t['bets'] ?? 0;
    if (bets == 0) return null;
    final avg = (t['betSum'] ?? 0) / bets;
    final big = t['bigBets'] ?? 0;
    final size = big * 2 >= bets
        ? 'Big bets'
        : avg <= 25
        ? 'Small bets'
        : big > 0
        ? 'Mixed bets'
        : 'Steady bets';
    String times(int n) => n == 1 ? 'once' : '$n times';
    final hands = max(1, t['hands'] ?? 0);
    final hits = t['hits'] ?? 0, stands = t['stands'] ?? 0;
    final decisions = t['decisions'] ?? 0;
    final habit = switch (t) {
      _ when (t['blackjacks'] ?? 0) >= 2 => '${t['blackjacks']} blackjacks',
      _ when (t['doubles'] ?? 0) >= 2 => 'doubled ${times(t['doubles']!)}',
      _ when (t['splits'] ?? 0) >= 2 => 'split ${times(t['splits']!)}',
      _ when (t['busts'] ?? 0) >= 2 && (t['busts'] ?? 0) * 3 >= hands => 'busted ${times(t['busts']!)}',
      _ when decisions >= 5 && (t['byBook'] ?? 0) == decisions => 'played by the book',
      _ when (t['stiffStands'] ?? 0) >= 2 => 'stood on stiffs',
      _ when hits >= hands * 1.2 => 'hit freely',
      _ when hits + stands >= 3 && hits * 3 <= stands => 'stood early',
      _ when (t['doubles'] ?? 0) == 1 => 'doubled once',
      _ when (t['busts'] ?? 0) == 0 && hands >= 3 => 'never bust',
      _ => null,
    };
    return habit == null ? size : '$size, $habit';
  }

  @override
  List<String> notes(Traits t, {required int players}) => [?style(t), ...super.notes(t, players: players)];

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) => [
    ...super.tips(t, players: players, won: false),
    if (won) const CoachTip('Most chips', 'You finished with the biggest pile at the table.', good: true),
  ];
}
