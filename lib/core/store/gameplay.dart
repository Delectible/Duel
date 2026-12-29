import 'package:flutter/material.dart';

import '../account/account.dart';
import '../account/achievements.dart';
import '../recap/rating.dart';
import '../theme/toon.dart';

/// Something to have done before an item can be bought: [have] of [of].
class StoreNeed {
  const StoreNeed(this.text, {required this.have, this.of = 1});

  final String text;
  final int have, of;

  bool get done => have >= of;
}

List<StoreNeed> _none(Account _) => const [];

/// Things from the store's Gameplay shelf: bought once, yours for good
/// (kept with everything else you own, as `play.<id>`).
class GameplayItem {
  const GameplayItem({
    required this.id,
    required this.name,
    required this.blurb,
    required this.points,
    required this.price,
    required this.icon,
    required this.color,
    this.needs = _none,
    this.before,
  });

  /// What to have done first (pips are never enough for these).
  final List<StoreNeed> Function(Account a) needs;

  /// How it's told to someone who shouldn't know yet what it is (null:
  /// they may).
  final ({String blurb, List<String> points, String need})? Function(Account a)? before;

  final String id, name, blurb;

  /// What you get, a few words each.
  final List<String> points;
  final int price;
  final IconData icon;
  final Color color;

  /// How it's saved among what you own.
  String get key => 'play.$id';
}

const extraHard = GameplayItem(
  id: 'extra_hard',
  name: 'Extra Hard',
  blurb: 'Bots that count, bluff and remember.',
  points: [
    'A fourth level: bot games, and parties you host',
    'Fiercest at Spades, Hearts and Goofspiel',
    'Learns your habits at BS, Liar\'s Dice and Goofspiel',
    'Poker from memory: no reads, no odds',
  ],
  price: 25000,
  icon: Icons.local_fire_department_rounded,
  color: Toon.purple,
);

/// Whether the secret last table has shown itself yet.
bool foundFinalTable(Account a) => a.bossesBeaten >= 5 || a.earned.containsKey(Achievement.finalTable);

const afterHours = GameplayItem(
  id: 'after_hours',
  name: 'After Hours',
  blurb: 'The bosses, once the doors are shut.',
  points: [
    'All five are back at a second ladder',
    'Each has mended the habit you beat them by',
    'Harder tables, higher stakes, bigger prizes',
  ],
  price: 100000,
  icon: Icons.nightlight_round,
  color: Color(0xFF3B3F8F),
  needs: _afterHoursNeeds,
  before: _afterHoursBefore,
);

List<StoreNeed> _afterHoursNeeds(Account a) => [
  StoreNeed(
    'Win the Final Table, all five bosses at once',
    have: a.earned.containsKey(Achievement.finalTable) ? 1 : 0,
  ),
];

({String blurb, List<String> points, String need})? _afterHoursBefore(Account a) => foundFinalTable(a)
    ? null
    : (
        blurb: 'The lounge closes. The lights stay on.',
        points: const [
          'Somebody is still playing in there',
          'They speak of you, though not kindly',
          'The door has no handle on this side',
        ],
        need: 'You haven\'t sat at the last table yet',
      );

const rankings = GameplayItem(
  id: 'ranks',
  name: 'Rankings',
  blurb: 'A number for how good you really are.',
  points: [
    'A rank of your own in every game',
    'Beat strong players to climb, luck evened out',
    'On your profile, and when anyone taps your face',
  ],
  price: 15000,
  icon: Icons.trending_up_rounded,
  color: Toon.teal,
  needs: _rankNeeds,
);

/// The ranked games you've beaten Hard bots at (or harder).
Set<String> hardWon(Account a) => {
  for (final id in rankedGames.keys)
    if ((a.notebook.records[id]?.hardWins ?? 0) > 0) id,
};

List<StoreNeed> _rankNeeds(Account a) => [
  StoreNeed('Beat Hard bots at every game', have: hardWon(a).length, of: rankedGames.length),
];

const gameplayItems = [extraHard, rankings, afterHours];
