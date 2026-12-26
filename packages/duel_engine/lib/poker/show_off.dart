import 'dart:math';

import 'bot.dart';
import 'hand_eval.dart';
import 'poker_hand.dart';

/// What someone was holding when everybody folded to them.
enum Held { nothing, something, monster }

Held heldAtEnd(PokerHand h, int i) {
  final hole = h.players[i].hole;
  if (hole.length < 2) return Held.something;
  if (hole.length + h.board.length >= 5) {
    final c = evaluateHand([...hole, ...h.board]).category;
    if (c == HandCategory.highCard) return Held.nothing;
    return c.index >= HandCategory.twoPair.index ? Held.monster : Held.something;
  }
  final (a, b) = (hole[0].rank, hole[1].rank);
  if ((a == b && a >= 10) || min(a, b) >= 13) return Held.monster;
  return a != b && max(a, b) < 12 ? Held.nothing : Held.something;
}

/// How much of a show-off a way of playing is (0..1): the loud, pushy ones
/// love to turn their cards up, the quiet ones hardly ever do.
double cockiness(BotStyle s) =>
    (max(0.0, s.aggression - 0.3) * 0.7 + s.bluff * 1.1 + s.bullying * 0.15).clamp(0.02, 1.0);

/// The chance that the bot everybody folded to turns its cards up anyway
/// ([i]: its place in the hand; 0 if that's not how the hand ended).
/// The cocky ones rub a bluff in; the careful ones only ever show that
/// they had it. A pot of nothing but blinds is seldom worth it.
double showOffChance(BotStyle style, PokerHand h, int i) {
  if (h.showable != i) return 0;
  final cocky = cockiness(style);
  final held = switch (heldAtEnd(h, i)) {
    Held.nothing => cocky > 0.3 ? 0.75 : 0.1,
    Held.something => 0.2,
    Held.monster => cocky > 0.3 ? 0.55 : 0.8,
  };
  // The pot without what came back uncalled.
  final others = [
    for (final (k, p) in h.players.indexed)
      if (k != i) p.committed,
  ];
  final pot = others.fold(0, (a, b) => a + b) + min(h.players[i].committed, others.fold(0, max));
  final size = pot <= h.bigBlind * 4 ? 0.3 : (pot >= h.bigBlind * 12 ? 1.3 : 1.0);
  return min(0.6, cocky * held * size);
}
