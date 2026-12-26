import 'dart:math';

import '../cards.dart';
import '../difficulty.dart';
import '../thought.dart';
import 'crazy_eights.dart';
import 'eights_search.dart';

/// A bot's move: play [card] (naming [suit] for an eight), draw, or pass.
sealed class EightsMove {
  const EightsMove();
}

class PlayCard extends EightsMove {
  const PlayCard(this.card, {this.suit});

  final PlayingCard card;
  final Suit? suit;
}

class DrawCard extends EightsMove {
  const DrawCard();
}

class PassTurn extends EightsMove {
  const PassTurn();
}

/// Crazy Eights bot.
/// - Easy: a sloppy player: often overlooks cards that only fit by number,
///   plays any card that fits (eights too), names a random suit.
/// - Normal: keeps its eights for when it's stuck, plays towards the suit
///   it holds most, names that suit; now and then overlooks a card that
///   fits by number.
/// - Hard: never overlooks a card; reads what the table has shown (who
///   drew on what) and looks ahead ([EightsSearch]) to pick the card or
///   suit that wins most often.
/// - Extra Hard: the same look-ahead over every move there is (an eight
///   while something else still fits, too), many times as thorough.
class EightsBot {
  EightsBot({required this.difficulty, required this.rng});

  final Difficulty difficulty;
  final Random rng;

  /// How often a turn's cards that only fit by number go unnoticed (tuned
  /// with tool/balance/eights.dart: Easy slips more head to head, Normal
  /// more at a busy table).
  static double missRate(Difficulty d, int players) => switch (d) {
    Difficulty.easy => players == 2 ? 0.65 : 0.5,
    Difficulty.normal => players == 2 ? 0.3 : 0.4,
    Difficulty.hard || Difficulty.extraHard => 0,
  };

  /// Extra Hard's think (the app takes it in steps, see [Thought]).
  Thought<EightsMove> think(CrazyEights g, int me) {
    final options = g.playable(me);
    if (options.isEmpty) return Settled(g.canDraw ? const DrawCard() : const PassTurn());
    final moves = <({PlayingCard? card, Suit? suit})>[
      for (final c in options)
        if (c.rank != 8) (card: c, suit: null),
    ];
    final eight = options.where((c) => c.rank == 8).firstOrNull;
    if (eight != null) {
      for (final s in Suit.values) {
        moves.add((card: eight, suit: s));
      }
    }
    moves.add((card: null, suit: null)); // keep it, or draw though something fits
    if (g.drawn == null && !g.canDraw) moves.removeLast();
    return Said(
      EightsSearch(rng: rng).think(g, me, moves),
      (m) => m.card == null
          ? (g.drawn == null ? const DrawCard() : const PassTurn())
          : PlayCard(m.card!, suit: m.suit),
    );
  }

  /// [decide], as a think the app can spread over the wait.
  Thought<EightsMove> thought(CrazyEights g, int me) =>
      difficulty == Difficulty.extraHard ? think(g, me) : OnTheSpot(() => decide(g, me));

  EightsMove decide(CrazyEights g, int me) {
    if (difficulty == Difficulty.extraHard) return think(g, me).finish();
    var options = g.playable(me);
    final miss = missRate(difficulty, g.players);
    if (miss > 0 && g.drawn == null && rng.nextDouble() < miss) {
      options = options.where((c) => c.rank == 8 || c.suit == g.suit).toList();
    }
    if (options.isEmpty) return g.canDraw ? const DrawCard() : const PassTurn();
    final hand = g.hands[me];

    if (difficulty.sharp) return _search(g, me, options);

    if (difficulty == Difficulty.easy) {
      final card = options[rng.nextInt(options.length)];
      return PlayCard(card, suit: card.rank == 8 ? Suit.values[rng.nextInt(4)] : null);
    }

    // Suits I hold most of (eights don't count: they go anywhere).
    final counts = {for (final s in Suit.values) s: 0};
    for (final c in hand) {
      if (c.rank != 8) counts[c.suit] = counts[c.suit]! + 1;
    }

    double score(PlayingCard c) {
      if (c.rank == 8) return -10; // last resort
      return counts[c.suit]! + c.rank / 20; // stay in my long suit; shed high cards first, a little
    }

    final plain = options.where((c) => c.rank != 8).toList();
    // Holding only eights that fit: play one (it's what they're for). But
    // a drawn eight we may keep for later if we have other cards.
    final pool = plain.isNotEmpty ? plain : options;
    pool.sort((a, b) => score(b).compareTo(score(a)));
    final card = pool.first;
    if (card.rank != 8) return PlayCard(card);
    final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    return PlayCard(card, suit: best);
  }

  /// Hard: keeps eights for when nothing else fits, like Normal, and lets
  /// the look-ahead choose which card, which suit to name, or whether to
  /// keep a card it just drew.
  EightsMove _search(CrazyEights g, int me, List<PlayingCard> options) {
    final moves = <({PlayingCard? card, Suit? suit})>[];
    final plain = options.where((c) => c.rank != 8).toList();
    if (plain.isNotEmpty) {
      for (final c in plain) {
        moves.add((card: c, suit: null));
      }
    } else {
      for (final s in Suit.values) {
        moves.add((card: options.first, suit: s));
      }
    }
    if (g.drawn != null) moves.add((card: null, suit: null)); // keep it
    if (moves.length == 1) return PlayCard(moves.single.card!);
    final m = EightsSearch(rng: rng).best(g, me, moves);
    if (m.card == null) return const PassTurn();
    return PlayCard(m.card!, suit: m.suit);
  }
}
