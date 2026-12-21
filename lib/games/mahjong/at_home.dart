import 'package:flutter/material.dart';

import '../../core/help/home_guide.dart';

/// Hong Kong style Mahjong with a real set, simplified as Duel plays it.
const mahjongAtHome = HomeGuide(
  helpers: [HomeHelper.dice, HomeHelper.scores],
  needs: [
    (
      Icons.grid_view_rounded,
      'A Mahjong set of 144 tiles: three suits (dots, bamboo and characters) numbered 1 to 9, four of each; four '
          'of each wind (East, South, West, North) and dragon (red, green, white); and 8 flowers and seasons.',
    ),
    (Icons.groups_rounded, 'Exactly 4 players.'),
    (Icons.edit_rounded, 'Pen and paper for the points, or the Score counter in Tabletop.'),
  ],
  setup: [
    'Turn every tile face down and shuffle them around the table. Build a wall: everyone stacks a row of 18 '
        'tiles, two high, in front of them, and the four rows are pushed together into a square.',
    'Roll dice or pick someone to be East: the dealer. The others are South (on East\'s right), West (across) '
        'and North. Play goes round to the right.',
    'East breaks the wall and deals: everyone takes 13 tiles, and East a 14th. Stand your tiles up so only you '
        'see them.',
    'Flowers and seasons are bonus tiles: put any you have face up in front of you and take a new tile from the '
        'far end of the wall for each.',
  ],
  play: [
    'East starts by throwing a tile face up into the middle and saying what it is. Then each player in turn takes '
        'a tile from the wall and throws one, so you always hold 13.',
    'Sets are three in a row in one suit (a chow, like 4 5 6 of bamboo) or three the same (a pung). Four the same '
        'is a kong: lay it down and take an extra tile from the far end of the wall.',
    'When someone throws a tile you need, call it straight away: "Pung!" or "Kong!" if you hold two or three '
        'of it (anyone can), or "Chow!" if it finishes a run and you\'re next. Lay the set down face up and throw a '
        'tile: play carries on from you.',
    'Two calls at once: Mahjong beats Pung and Kong, which beat Chow.',
    'Leave the last 14 tiles of the wall alone. If the wall gets down to them and nobody has won, the hand is a '
        'draw.',
  ],
  win: [
    'Win with four sets and a pair (14 tiles in all), by drawing the last tile yourself or calling "Mahjong!" on '
        'someone\'s throw. Seven different pairs also wins.',
    'Score the hand in fan: Self-drawn 1, Concealed Hand (nothing called) 1, a pung of dragons 1, a pung of your '
        'own wind 1, of East (the round\'s wind) 1, your own flower or season 1, All Chows 1, All Pungs 3, one suit '
        'with honours 3, one suit only 7, Seven Pairs 4. A hand with nothing is a Chicken Hand.',
    'Points: 0 fan is 1, 1 fan 2, 2 fan 4, 3 fan 8, 4 fan 16, 5 fan 24, 6 fan 32, 7 fan 48, 8 fan 64, 9 fan 96, '
        '10 or more 128. Drew it yourself: everyone pays you the points. Won on a throw: the thrower pays three '
        'times the points.',
    'The deal moves to the next player each hand. After four hands (one East round), the most points wins.',
  ],
);
