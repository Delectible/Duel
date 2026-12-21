import 'package:flutter/material.dart';

import '../../core/help/home_guide.dart';

/// Sunk with homemade cards.
const sunkAtHome = HomeGuide(
  helpers: [HomeHelper.cards, HomeHelper.scores],
  needs: [
    (
      Icons.style_rounded,
      'A deck of 42 homemade cards (index cards work): one 1, two 2s, three 3s and so on up to eight 8s (36 '
          'treasures), plus 3 Spare Air and 3 Captain Boo cards. Or use a normal deck: Ace = 1, 2 to 8 as they '
          'are, as many of each as its number; jokers for Captain Boo.',
    ),
    (Icons.groups_rounded, '2 to 6 players.'),
    (Icons.edit_rounded, 'Pen and paper for the scores, or the Score counter in Tabletop.'),
  ],
  setup: [
    'Shuffle the deck and put it face down in the middle: that\'s the sea.',
    'Turn the top card face up beside it: that\'s the drift. (A Captain Boo turned up here goes to the discard '
        'pile; turn up another.)',
    'Pick who dives first. You\'ll play 6 rounds (4 for a quick game).',
  ],
  play: [
    'On your turn, dive or surface.',
    'Dive: turn up the top card of the sea. Keep either that card or the drift card, and put it face up in front '
        'of you: that\'s your bag. The card you don\'t keep becomes the new drift.',
    'Your bag can hold each number only once. If neither card is one you can keep, you sink: your bag goes to the '
        'discard pile, the new card stays as the drift, and you\'re out for the round.',
    'Surface: add up your bag, write it on your score and put the cards on the discard pile. You\'re out for the '
        'round.',
    'Spare Air: you can keep it instead of a treasure. When you\'d sink, discard it instead and stay down. Spare '
        'Air is discarded at the end of the round.',
    'Captain Boo: when you turn him up, discard him. Everyone else still diving turns up one card each and must '
        'keep it (no drift), or sink. Then you turn up another card for yourself.',
    'Six different numbers in your bag and you surface at once with 15 extra.',
    'When everyone has surfaced or sunk, the round ends. The next player starts the next round; the drift card '
        'stays. When the sea runs out, shuffle the discard pile to make a new sea.',
  ],
  win: [
    'After the last round, the highest score wins.',
    'Tip: count the discard pile and bags. A number you hold is only dangerous while its twins are still in the '
        'sea.',
  ],
);
