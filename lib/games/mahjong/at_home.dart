import 'package:flutter/material.dart';

import '../../core/help/home_guide.dart';

/// American Mahjong with a real set, as Duel plays it.
const mahjongAtHome = HomeGuide(
  helpers: [HomeHelper.dice, HomeHelper.scores],
  needs: [
    (
      Icons.grid_view_rounded,
      'An American Mahjong set of 152 tiles: Bams, Craks and Dots numbered 1 to 9, four of each; four of each wind '
          '(North, East, West, South) and dragon (Red, Green, and White, called Soap); 8 flowers and 8 jokers. Racks '
          'to stand your tiles on help.',
    ),
    (
      Icons.view_list_rounded,
      'A card of winning hands that everyone can see. Duel\'s own card is in the game: open Mahjong, tap Card, and '
          'keep it on the table. Clubs usually play the National Mah Jongg League\'s card, new each year.',
    ),
    (Icons.groups_rounded, 'Exactly 4 players.'),
    (
      Icons.edit_rounded,
      'Two dice, and pen and paper for the points (or the Dice and Score counter in Tabletop).',
    ),
  ],
  setup: [
    'Turn every tile face down and shuffle them. Everyone builds a wall in front of their rack: 19 tiles long, two '
        'high. Push the four walls together into a square.',
    'Pick East (the dealer) by a roll of the dice. East rolls two dice, counts that many stacks from the right end '
        'of their own wall, and breaks the wall there.',
    'Starting at the break and going clockwise round the walls, East takes four tiles, then each player in turn '
        '(to East\'s right), three times round. Then East takes the first and third tiles along the top, and the '
        'others one each: East holds 14, everyone else 13.',
    'The Charleston. Everyone picks three tiles they don\'t want and passes them face down: first to the right, '
        'then across, then to the left. On that last pass you may "blind pass": pass on one, two or all three of '
        'the tiles coming to you without looking, in place of your own. Jokers may never be passed.',
    'If everyone agrees, do a second Charleston the other way: left, across, right (the last may be blind again). '
        'Anyone may say no. Last, you and the player across may swap up to three tiles: the lower of your two '
        'numbers.',
  ],
  play: [
    'East starts by discarding a tile face up in the middle and naming it. Then, going round to the right, each '
        'player draws the next tile from the wall and discards one.',
    'A pung is three of the same tile, a kong four, a quint five (so at least one joker). You may call the tile '
        'just discarded, from anyone, to complete one of these for the line you\'re going for: lay the group face '
        'up on your rack and discard. Play goes on from you; the players in between miss their turn.',
    'You can never call a tile for a pair or a single, unless it is the very tile that completes your hand. If '
        'two players want the same tile, Mahjong comes first, then whoever is next in turn.',
    'Jokers stand in for any tile in a group of three or more, never in a pair or a single. A discarded joker is '
        'dead: nobody may call it.',
    'If a group on anyone\'s rack shows a joker and you hold the real tile, on your turn (after drawing or '
        'calling) you may swap them and keep the joker.',
    'Lines marked C are concealed: you may not call for them, except the last tile for Mahjong. Take care not to '
        'expose a group your line doesn\'t have: your hand would be dead.',
  ],
  win: [
    'Mahjong is 14 tiles that match one line of the card exactly, by drawing the last tile yourself or calling '
        'it. If the wall runs out first it\'s a wall game: nobody pays.',
    'The winner collects the line\'s value from each player. Whoever discarded the winning tile pays double. If '
        'the winner drew it, everyone pays double.',
    'A hand with no jokers at all is paid double again (not lines from Singles & Pairs, which can\'t use them).',
    'East moves on to the next player each hand. Play four hands, or as many as you like: the most points wins.',
  ],
);
