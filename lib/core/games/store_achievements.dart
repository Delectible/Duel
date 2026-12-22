import 'package:flutter/material.dart';

import '../account/account.dart';
import '../account/achievements.dart';
import '../theme/toon.dart';

/// An achievement in Play Games and Game Center. Duel decides
/// ([earned], from the account's own record) and tells them, never the
/// other way round.
///
/// Names, words, points and icons are also in the stores: change one here,
/// change it there (docs/dev/online.md). No commas in names or words: Play
/// Console's import can't take them. [id] never changes.
class StoreAchievement {
  const StoreAchievement(
    this.id,
    this.title,
    this.text,
    this.points,
    this.icon,
    this.tint,
    this.earned, {
    this.hidden = false,
  });

  final String id;
  final String title;
  final String text;

  /// Play Games' XP and Game Center's points: 1,000 between them all, in
  /// fives, at most 100 each.
  final int points;
  final IconData icon;
  final Color tint;
  final bool Function(Account a) earned;

  /// Its name is kept secret until it's earned.
  final bool hidden;

  static int _played(Account a) => a.notebook.records.values.where((r) => r.played > 0).length;
  static int _won(Account a) => a.notebook.records.values.fold(0, (n, r) => n + r.won);

  static bool Function(Account) _feat(String id) =>
      (a) => a.notebook.feats.containsKey(id);
  static bool Function(Account) _poker(Achievement x) =>
      (a) => a.earned.containsKey(x);

  static final all = <StoreAchievement>[
    // Any game. Four or more come within the first hour (Google asks for
    // that), but not all at once in the first game.
    StoreAchievement(
      'settling',
      'Settling in',
      'Finish five games.',
      5,
      Icons.event_seat_rounded,
      Toon.yellow,
      (a) => a.notebook.records.values.fold(0, (n, r) => n + r.played) >= 5,
    ),
    StoreAchievement(
      'first_win',
      'First of many',
      'Win a game of anything.',
      10,
      Icons.emoji_events_rounded,
      Toon.yellow,
      (a) => _won(a) >= 1,
    ),
    StoreAchievement(
      'three_games',
      'Trying things out',
      'Play three different games.',
      10,
      Icons.explore_rounded,
      Toon.teal,
      (a) => _played(a) >= 3,
    ),
    StoreAchievement(
      'company',
      'Good company',
      'Finish a game with another person.',
      10,
      Icons.group_rounded,
      Toon.purple,
      (a) => a.notebook.people.values.any((book) => book.values.any((p) => !p.bot && p.games > 0)),
    ),
    StoreAchievement(
      'three_days',
      'Back again',
      'Open Duel three days in a row.',
      10,
      Icons.local_fire_department_rounded,
      Toon.orange,
      (a) => a.notebook.streakDays >= 3,
    ),
    StoreAchievement(
      'seven_days',
      'Regular',
      'Open Duel seven days in a row.',
      25,
      Icons.calendar_month_rounded,
      Toon.orange,
      (a) => a.notebook.streakDays >= 7,
    ),
    StoreAchievement(
      'seven_games',
      'All-rounder',
      'Play seven different games.',
      25,
      Icons.hub_rounded,
      Toon.teal,
      (a) => _played(a) >= 7,
    ),
    StoreAchievement(
      'twelve_games',
      'The full tour',
      'Play twelve different games.',
      40,
      Icons.public_rounded,
      Toon.teal,
      (a) => _played(a) >= 12,
    ),
    StoreAchievement(
      'hard',
      'No easy games',
      'Beat Hard bots in any game.',
      20,
      Icons.fitness_center_rounded,
      Toon.red,
      (a) => a.notebook.records.values.any((r) => r.hardWins > 0),
    ),
    StoreAchievement(
      'wins_25',
      'Quite a collection',
      'Win 25 games of anything.',
      30,
      Icons.military_tech_rounded,
      Toon.yellow,
      (a) => _won(a) >= 25,
    ),
    StoreAchievement(
      'wins_100',
      'A hundred up',
      'Win 100 games of anything.',
      60,
      Icons.workspace_premium_rounded,
      Toon.yellow,
      (a) => _won(a) >= 100,
    ),
    // One from each game (Duel's own feats, the same words).
    StoreAchievement(
      'blackjack',
      'Blackjack!',
      'Get a blackjack.',
      10,
      Icons.bolt_rounded,
      Toon.green,
      _feat('blackjack.natural'),
    ),
    StoreAchievement(
      'by_the_book',
      'By the book',
      'Play 20 rounds of Blackjack in a row by basic strategy.',
      40,
      Icons.menu_book_rounded,
      Toon.green,
      _feat('blackjack.book'),
    ),
    StoreAchievement(
      'big_bank',
      'Big bank',
      'Bank 500 or more in one go in Bank!',
      20,
      Icons.savings_rounded,
      Toon.orange,
      _feat('bank.big'),
    ),
    StoreAchievement(
      'royal_haul',
      'Royal haul',
      'Take all three picture-card prizes in one game of Goofspiel.',
      25,
      Icons.diamond_rounded,
      Toon.purple,
      _feat('gops.royal'),
    ),
    StoreAchievement(
      'elephant',
      'Elephant memory',
      'Catch three cards in one game of Go Fish by remembering what was asked for.',
      25,
      Icons.psychology_rounded,
      Toon.blue,
      _feat('gofish.memory'),
    ),
    StoreAchievement(
      'nil',
      'Nothing doing',
      'Make a Nil bid in Spades: take no tricks at all.',
      25,
      Icons.do_not_disturb_on_rounded,
      Toon.blue,
      _feat('spades.nil'),
    ),
    StoreAchievement(
      'clean_hands',
      'Clean hands',
      'Win a game of BS without telling a lie.',
      30,
      Icons.clean_hands_rounded,
      Toon.teal,
      _feat('bs.honest'),
    ),
    StoreAchievement(
      'clean_sweep',
      'Clean sweep',
      'Win a game of Crazy Eights without drawing a card.',
      30,
      Icons.cleaning_services_rounded,
      Toon.orange,
      _feat('crazy8.noDraw'),
    ),
    StoreAchievement(
      'on_fire',
      'On fire',
      'Get hot dice twice in one turn of Farkle.',
      30,
      Icons.whatshot_rounded,
      Toon.red,
      _feat('farkle.hotHot'),
    ),
    StoreAchievement(
      'full_haul',
      'Full haul',
      'Surface with six different treasures in Sunk.',
      30,
      Icons.sailing_rounded,
      Toon.blue,
      _feat('sunk.haul'),
    ),
    StoreAchievement(
      'double_blitz',
      'Double Blitz',
      'Land two Blitzes in one game of Blitz.',
      30,
      Icons.flash_on_rounded,
      Toon.purple,
      _feat('blitz.double'),
    ),
    StoreAchievement(
      'fork',
      'Fork',
      'Win Four in a Row after leaving two fours waiting at once.',
      30,
      Icons.call_split_rounded,
      Toon.red,
      _feat('connect4.fork'),
    ),
    StoreAchievement(
      'concealed',
      'All my own',
      'Win a Mahjong hand on a concealed line.',
      40,
      Icons.visibility_off_rounded,
      Toon.green,
      _feat('mahjong.concealed'),
    ),
    StoreAchievement(
      'flawless',
      'Untouched',
      "Win a game of Liar's Dice without losing a die.",
      40,
      Icons.casino_rounded,
      Toon.orange,
      _feat('liars.flawless'),
    ),
    // Hold'em against bots.
    StoreAchievement(
      'first_table',
      'First table',
      "Win a Hold'em game against bots.",
      10,
      Icons.table_bar_rounded,
      Toon.green,
      _poker(Achievement.firstWin),
    ),
    StoreAchievement(
      'seven_deuce',
      'Seven-deuce glory',
      'Win a pot holding 7 and 2: the worst hand there is.',
      20,
      Icons.sentiment_very_satisfied_rounded,
      Toon.yellow,
      _poker(Achievement.sevenDeuce),
    ),
    StoreAchievement(
      'comeback',
      'Back from the dead',
      "Win a Hold'em game after dropping to 2 big blinds or less.",
      30,
      Icons.trending_up_rounded,
      Toon.teal,
      _poker(Achievement.comeback),
    ),
    StoreAchievement(
      'quads',
      'Four of a kind',
      'Win a showdown with four of a kind.',
      40,
      Icons.grid_view_rounded,
      Toon.blue,
      _poker(Achievement.quads),
    ),
    StoreAchievement(
      'champion',
      'Champion',
      'Win a poker tournament.',
      50,
      Icons.stars_rounded,
      Toon.yellow,
      _poker(Achievement.tourneyWin),
    ),
    StoreAchievement(
      'ladder',
      'Top of the ladder',
      'Beat all five bosses at the Boss Tables.',
      60,
      Icons.stairs_rounded,
      Toon.purple,
      _poker(Achievement.ladder),
    ),
    StoreAchievement(
      'royal',
      'Royal flush',
      'Win with the best hand in poker.',
      75,
      Icons.auto_awesome_rounded,
      Toon.red,
      _poker(Achievement.royal),
    ),
    StoreAchievement(
      'final_table',
      'Boss of Bosses',
      'Be the last one standing at the Final Table against all five bosses at once.',
      65,
      Icons.local_police_rounded,
      Toon.ink,
      _poker(Achievement.finalTable),
      hidden: true,
    ),
  ];
}
