import 'package:flutter/material.dart';

import '../../../core/help/game_guide.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'poker_controller.dart';

/// Stages of a Texas Hold'em hand for the "How to play" sheet.
const pokerGuide = [
  GuideStage(
    'deal',
    'The deal and the blinds',
    'The dealer button (D) moves one seat each hand. The two players after it put in the blinds, small '
        'forced bets so there is something to win. When the button reaches you, shuffle and deal.',
    icon: Icons.style_rounded,
  ),
  GuideStage(
    'preflop',
    'Before the flop',
    'You get two cards only you can see. Fold to give up the hand, Call to match the bet, or Raise to bet '
        'more. Good starting cards: pairs, two high cards, cards of the same suit.',
    icon: Icons.front_hand_rounded,
  ),
  GuideStage(
    'board',
    'Flop, turn and river',
    'Shared cards come out in the middle: three (the flop), then one (the turn), then one (the river), with '
        'a betting round after each. Your hand is your best five of the seven; tap its name for the chart. '
        'If nobody has bet you can Check (bet nothing).',
    icon: Icons.view_carousel_rounded,
  ),
  GuideStage(
    'raise',
    'Betting tools',
    'Raise… opens the panel: − and + change it by a big blind (hold to repeat); Min, ½ Pot, Pot and All-in '
        'jump to common sizes. All-in puts every chip in; you can only win as much as you put in from each '
        'player (side pots).',
    icon: Icons.casino_rounded,
  ),
  GuideStage(
    'reads',
    'Reading the table',
    'Every bot plays its own hidden way, and they study you too. Tap a player for your read on them: how '
        'many hands they play, how often they fold to a bet, bluffs caught. Watch how long they think and '
        'how big they bet. Hands shows the last hands; the line by your buttons gives pot odds and outs '
        '(Settings can hide it).',
    icon: Icons.psychology_rounded,
  ),
  GuideStage(
    'showdown',
    'Showdown',
    'Hands still in at the end are turned over. The best five-card hand wins the pot; equal hands split it. '
        'If everyone else folds, the last player wins without showing. Tap Next hand when you have read it.',
    icon: Icons.visibility_rounded,
  ),
  GuideStage(
    'end',
    'Winning the Sit & Go',
    'The blinds go up every few hands (the top bar shows when), so stacks keep moving. Lose all your chips '
        "and you're out; the last player with chips wins.",
    icon: Icons.emoji_events_rounded,
  ),
];

/// Five-card draw: its own deal, swap and last round; the rest as Hold'em.
final drawGuide = [
  for (final g in pokerGuide)
    if (g.id == 'preflop')
      const GuideStage(
        'preflop',
        'Your five cards',
        'You get five cards only you can see; nothing is shared. Fold to give up the hand, Call to match '
            'the bet, or Raise to bet more. A pair of Jacks or better is a good start; so are four cards of '
            'one suit, if it\'s cheap.',
        icon: Icons.front_hand_rounded,
      )
    else if (g.id == 'board') ...[
      const GuideStage(
        'swap',
        'The swap',
        'Once, each player can swap any of their cards for new ones. Tap the ones you don\'t want, then '
            'Swap; or Keep all. With a pair, swap the other three. Everyone sees how many you swap, never '
            'which cards.',
        icon: Icons.swap_vert_rounded,
      ),
      const GuideStage(
        'board',
        'After the swap',
        'One last round of betting. Someone who swapped three probably had a pair; one card, two pair or a '
            'draw; none, a made hand (or a good story). If nobody has bet you can Check (bet nothing).',
        icon: Icons.view_carousel_rounded,
      ),
    ] else if (g.id == 'reads')
      const GuideStage(
        'reads',
        'Reading the table',
        'Every bot plays its own hidden way, and they study you too. Tap a player for your read on them: how '
            'many hands they play, how often they fold to a bet, bluffs caught. Watch how many they swap and '
            'how big they bet afterwards. Hands shows the last hands.',
        icon: Icons.psychology_rounded,
      )
    else
      g,
];

/// The guide at a cash table: cashing out instead of a Sit & Go's end,
/// and at the Kitchen Table ([toPlay] > 0) its no-blinds house rule.
List<GuideStage> cashGuide({int toPlay = 0, bool draw = false}) => [
  for (final g in draw ? drawGuide : pokerGuide)
    if (toPlay > 0 && g.id == 'deal')
      const GuideStage(
        'deal',
        'The deal: no blinds',
        'The Kitchen Table plays house rules: no blinds. Everyone is dealt in for free, so you can look at '
            'your cards before you pay anything. When the button reaches you, shuffle and deal.',
        icon: Icons.style_rounded,
      )
    else if (toPlay > 0 && g.id == 'preflop')
      GuideStage(
        'preflop',
        '${draw ? 'Your five cards' : 'Before the flop'}: $toPlay to play',
        'To play the hand, put in $toPlay (Play $toPlay) or raise. Fold and you are out of the hand, at no '
            'cost. It starts left of the button. If nobody else stays in, you take your $toPlay back. '
            '${draw ? 'Then comes the swap, and the last round of betting.' : 'From the flop on it is the usual betting.'}',
        icon: Icons.front_hand_rounded,
      )
    else if (g.id == 'end')
      const GuideStage(
        'end',
        'Cashing out',
        'Your chips come from your balance. Top up between hands, buy back in if you run out, and cash out '
            'whenever you like: whatever is in front of you goes back to it.',
        icon: Icons.paid_rounded,
      )
    else
      g,
];

/// Which stage the table is in, for "You are here".
String? pokerStage(PokerController c) {
  switch (c.phase) {
    case TablePhase.shuffle:
      return 'deal';
    case TablePhase.finished:
      return 'end';
    case TablePhase.payout:
      return 'showdown';
    case TablePhase.dealing || TablePhase.acting || TablePhase.collecting:
      final h = c.hand;
      if (h == null) return 'deal';
      if (h.drawing) return 'swap';
      return h.street == Street.preflop ? 'preflop' : 'board';
  }
}

/// The guide at the Final Table: what's different about it, then the hand.
List<GuideStage> finaleGuide({bool draw = false}) => [
  const GuideStage(
    'finale',
    'The Final Table',
    'All five bosses at once, each sharper than at their own table, and all of them remember how you '
        'play. They sit down with 2,000 chips each to your 1,500. You have to be the last one standing: '
        'second place pays nothing.',
    icon: Icons.local_fire_department_rounded,
  ),
  const GuideStage(
    'truce',
    'The truce',
    'While three or more bosses are left, they go easy on each other: with you out of the hand they '
        'rarely bet into one another, and with you all in they check it down to see you beaten. The chips '
        'have to come from you taking them. With two bosses left the truce is off.',
    icon: Icons.handshake_rounded,
  ),
  ...draw ? drawGuide : pokerGuide,
];
