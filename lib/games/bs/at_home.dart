import 'package:flutter/material.dart';

import '../../core/help/home_guide.dart';

/// BS with a real deck.
const bsAtHome = HomeGuide(
  helpers: [HomeHelper.cards, HomeHelper.first],
  needs: [
    (Icons.style_rounded, standardDeck),
    (Icons.groups_rounded, '3 to 6 players is best. With 2, read the tip under Setup.'),
    (Icons.record_voice_over_rounded, 'A straight face.'),
  ],
  setup: [
    'Shuffle and deal out the whole deck, one card at a time, round the table. It\'s fine if some players get one '
        'more card than others.',
    'Everyone sorts their cards and keeps them hidden.',
    'With only 2 or 3 players, put a pile of cards aside face down before dealing (about a third of the deck with 2, '
        'a quarter with 3) and never look at them. Otherwise you could work out everyone\'s cards from your own.',
    'The player left of the dealer goes first.',
  ],
  play: [
    'The first player puts 1 to 4 cards face down in the middle and says "One Ace", "Two Aces" and so on. Those '
        'cards are supposed to be Aces.',
    'The next player does the same with 2s, the next with 3s, and so on up to Kings, then back to Aces. You have to '
        'play on your turn, even if you don\'t have the rank: then you lie.',
    'After every play, anyone can say "BS!". Turn the cards just played face up.',
    'If any of them isn\'t the rank that was said, the player who put them down picks up the whole pile. If they '
        'were all true, the person who called picks up the whole pile.',
    'If two people call at once, the one sitting first after the player counts.',
    'If you ever hold all four cards of a rank, show them and put them aside out of the game. When that rank comes '
        'round, the player just puts one card of their choice aside with them, and nobody can call it.',
  ],
  win: [
    'The first player to get rid of their last card wins, as long as nobody calls BS on it, or the call is wrong.',
    'Tip: watch your own hand. If you hold three 9s, nobody else can have two.',
    'Tip: lie with cards you won\'t need soon, and lie small: one card is easier to get away with than three.',
  ],
);
