import 'package:duel_engine/cards.dart';
import 'package:duel_engine/hearts/hearts.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Hearts, from the event log (every
/// trick is public): 'hands' played, 'points' taken in tricks, 'hearts'
/// and 'queens' taken, 'clean' hands (none at all), 'moons' shot, high
/// hearts led (Jack up, 'ledHigh'), 'given' (Queens thrown on someone
/// else's trick) and 'under' (moons shot at them).
List<Traits> heartsTraits(Hearts g) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  for (final e in g.events) {
    switch (e) {
      case TrickTaken(:final player, :final cards):
        final (leader, led) = cards.first;
        if (led.suit == Suit.hearts && led.rank >= 11) add(leader, 'ledHigh');
        for (final (p, c) in cards) {
          if (c.suit == Suit.hearts) add(player, 'hearts');
          if (c == Hearts.queen) {
            add(player, 'queens');
            if (p != player) add(p, 'given');
          }
        }
      case HandScored(:final taken, :final moon):
        for (var p = 0; p < n; p++) {
          add(p, 'hands');
          if (taken[p] > 0) add(p, 'points', taken[p]);
          if (taken[p] == 0) add(p, 'clean');
          if (moon != null) add(p, p == moon ? 'moons' : 'under');
        }
      case Passed() || Played() || HeartsBroken() || GameWon():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['games'] = 1;
    if (g.winners?.contains(p) ?? false) t[p]['wins'] = 1;
  }
  return t;
}

class HeartsNotes extends GameNotes {
  const HeartsNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final hands = t['hands'] ?? 0;
    if (hands < 2) return const [];
    final per = 1 / hands, fair = Hearts.allPoints / players;
    final games = t['games'] ?? 1, moons = t['moons'] ?? 0;
    return [
      if (moons > 0) moons == 1 ? 'Has shot the moon' : 'Shoots the moon',
      if ((t['queens'] ?? 0) * per >= 1.6 / players) 'The Queen finds them',
      if ((t['given'] ?? 0) * per >= 0.4) 'Hands the Queen to others',
      if ((t['clean'] ?? 0) * per >= 0.45) 'Often takes nothing',
      if ((t['points'] ?? 0) * per >= fair * 1.4) 'Takes a lot of points',
      if ((t['points'] ?? 0) * per <= fair * 0.6) 'Ducks almost everything',
      if (games >= 3 && (t['wins'] ?? 0) * players >= games * 1.5) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final hands = t['hands'] ?? 0;
    if (hands < 1) return const [];
    final queens = t['queens'] ?? 0, moons = t['moons'] ?? 0, clean = t['clean'] ?? 0;
    final hearts = t['hearts'] ?? 0, under = t['under'] ?? 0, given = t['given'] ?? 0;
    return [
      if (moons > 0)
        CoachTip(
          'Shot the moon',
          'You took all 26 ${moons == 1 ? 'in one hand' : 'in $moons hands'}: 26 each for the others, nothing '
              'for you.',
          good: true,
        ),
      if (clean * 2 >= hands && hands >= 2)
        CoachTip('Clean hands', 'You took no points in $clean of $hands hands. That\'s Hearts.', good: true),
      if (given > 0 && queens == 0)
        CoachTip(
          'Good timing',
          'The Queen of spades went to someone else, from you${given == 1 ? '' : ', $given times'}.',
          good: true,
        ),
      if (queens > moons)
        CoachTip(
          'Mind the Queen',
          'You took the Queen of spades ${queens == 1 ? 'once' : '$queens times'}, 13 points a go. With fewer '
              'than four low spades, pass her on, and the Ace and King of spades too.',
        ),
      if ((hearts - moons * 13) >= hands * 5)
        const CoachTip(
          'Play under',
          'You took a lot of hearts. When there are points in a trick, play your highest card that still loses '
              'it, and save low hearts for the end of the hand.',
        ),
      if ((t['ledHigh'] ?? 0) >= 2 && moons == 0)
        const CoachTip(
          'Lead hearts low',
          'A high heart you lead comes back with everyone else\'s. Lead a low one and let someone climb over it.',
        ),
      if (under > 0)
        const CoachTip(
          'Stop the moon',
          'Someone took all 26 and you got 26 for it. When one player has every point so far, take a heart '
              'yourself: one point beats 26.',
        ),
      if (clean == 0 && hands >= 3 && queens <= moons)
        const CoachTip(
          'Empty a suit',
          'Pass away your last clubs or diamonds. With none left you can throw high hearts, and the Queen, on '
              'other people\'s tricks.',
        ),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => [
    // (Shooting the moon takes all of them, on purpose.)
    if ((traits['moons'] ?? 0) == 0)
      Measure(
        'points',
        'Points a hand',
        of: const ['points'],
        per: const ['hands'],
        high: Hearts.allPoints / players,
        top: 20,
        percent: false,
        tooHigh: const Fix(
          'Play under',
          'In a trick with points, play your highest card that still loses it.',
        ),
      ),
    Measure(
      'queen',
      'Hands you took the Queen',
      of: const ['queens', '-moons'],
      per: const ['hands'],
      high: 1 / players,
      least: 2,
      tooHigh: const Fix(
        'Mind the Queen',
        'Pass the Queen, King and Ace of spades unless you hold four low ones.',
      ),
    ),
    const Measure(
      'clean',
      'Hands with no points',
      of: ['clean'],
      per: ['hands'],
      low: 0.25,
      least: 3,
      weight: 0.8,
      tooLow: Fix('Empty a suit', 'Pass your last clubs or diamonds, so you can throw hearts on them later.'),
    ),
    const Measure(
      'led',
      'High hearts you led',
      of: ['ledHigh'],
      per: ['hands'],
      high: 0.4,
      least: 2,
      weight: 0.7,
      tooHigh: Fix('Lead hearts low', 'When you lead a heart, lead your lowest.'),
    ),
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.moon',
      'Moonshot',
      'Shoot the moon: take all 26 points in one hand of Hearts.',
      150,
      (g, _) => (g.you!.traits['moons'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.queenless',
      'Never met her',
      'Win a game of Hearts without taking the Queen of spades.',
      75,
      (g, _) => g.youWon && (g.you!.traits['queens'] ?? 0) == 0,
    ),
    GameFeat(
      '$gameId.clean',
      'Spotless',
      'Take no points at all in three hands of one game of Hearts.',
      75,
      (g, _) => (g.you!.traits['clean'] ?? 0) >= 3,
    ),
  ];
}
