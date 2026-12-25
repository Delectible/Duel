import 'package:flutter/material.dart';

import '../../core/help/home_guide.dart';

/// Hearts with a real deck.
const heartsAtHome = HomeGuide(
  helpers: [HomeHelper.cards, HomeHelper.scores],
  needs: [
    (Icons.style_rounded, standardDeck),
    (Icons.groups_rounded, '4 players is best, each for themselves. 3 players works too: see Setup.'),
    (Icons.edit_rounded, 'Pen and paper to write down the scores.'),
  ],
  setup: [
    'Pick someone to deal. They shuffle and deal out the whole deck face down, one card at a time, going left, '
        'so everyone has 13 cards. Three players: take the 2 of diamonds out first, and deal 17 each.',
    'Pick up your cards and sort them by suit.',
    'Pick three cards you don\'t want and put them face down for the player on your left. Everyone does this at '
        'the same time, and nobody looks at their new cards until they have passed their own.',
    'The next hand, pass three to the right. The hand after that, to the player across from you. On the fourth '
        'hand nobody passes. Then start again with left. (Three players: left, right, then no pass.)',
  ],
  play: [
    'Whoever has the 2 of clubs starts by playing it face up in the middle. Going left, everyone else plays one '
        'card. Those cards are a trick.',
    'You must follow suit: if a club was led, you must play a club if you have one. If you have none, you may '
        'play any card.',
    'The highest card of the suit that was led takes the trick. Ace is the highest card. Whoever took it puts '
        'the trick face down in front of them and leads the next one.',
    'You do not want points. Every heart you take is 1 point, and the Queen of spades is 13.',
    'In the first trick nobody may play a heart or the Queen of spades (unless they have nothing else).',
    'You can not lead a heart until someone has thrown a heart on another suit. This is called breaking hearts. '
        '(Unless hearts are all you have left.)',
    'Keep going until everyone has played all their cards.',
  ],
  win: [
    'Count the points in the tricks you took and add them to your score. There are 26 in every hand.',
    'Took all 26 yourself? You shot the moon: you score nothing, and everyone else gets 26.',
    'Pass the deal to the left and play another hand.',
    'When someone reaches 100 points (or 50, for a shorter game) it is over, and the lowest score wins.',
  ],
);
