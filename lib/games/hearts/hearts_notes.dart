import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/hearts/hearts.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Hearts, from the event log (every
/// trick is public): 'hands' played, 'points' taken in tricks, 'hearts'
/// and 'queens' taken, 'clean' hands (none at all), 'moons' shot, high
/// hearts led (Jack up, 'ledHigh'), 'given' (Queens thrown on someone
/// else's trick) and 'under' (moons shot at them). Also Queens given to
/// whoever was winning ('givenLead'), clean hands in a row ('cleanRun'),
/// hands without a single trick ('noTrick'), the score they ended on
/// ('score') and how far under the next best ('ahead').
List<Traits> heartsTraits(Hearts g) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  final before = List.filled(n, 0), tricks = List.filled(n, 0), run = List.filled(n, 0);
  for (final e in g.events) {
    switch (e) {
      case TrickTaken(:final player, :final cards):
        final (leader, led) = cards.first;
        tricks[player]++;
        if (led.suit == Suit.hearts && led.rank >= 11) add(leader, 'ledHigh');
        for (final (p, c) in cards) {
          if (c.suit == Suit.hearts) add(player, 'hearts');
          if (c == Hearts.queen) {
            add(player, 'queens');
            if (p != player) {
              add(p, 'given');
              final others = [
                for (var q = 0; q < n; q++)
                  if (q != p) before[q],
              ];
              if (before[player] == others.reduce(min)) add(p, 'givenLead');
            }
          }
        }
      case HandScored(:final taken, :final moon, :final scores):
        for (var p = 0; p < n; p++) {
          add(p, 'hands');
          if (taken[p] > 0) add(p, 'points', taken[p]);
          if (taken[p] == 0) add(p, 'clean');
          if (moon != null) add(p, p == moon ? 'moons' : 'under');
          run[p] = taken[p] == 0 ? run[p] + 1 : 0;
          t[p]['cleanRun'] = max(t[p]['cleanRun'] ?? 0, run[p]);
          if (tricks[p] == 0) add(p, 'noTrick');
        }
        before.setAll(0, scores);
        tricks.fillRange(0, n, 0);
      case Passed() || Played() || HeartsBroken() || GameWon():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['games'] = 1;
    t[p]['score'] = g.scores[p];
    final next = [
      for (var q = 0; q < n; q++)
        if (q != p) g.scores[q],
    ].reduce(min);
    t[p]['ahead'] = max(0, next - g.scores[p]);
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
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.total('Take no points in a hand', 'clean', 1),
      Tasks.total('Give someone else the Queen of spades', 'given', 1),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Take no points in 4 hands', 'clean', 4),
      Tasks.games('Finish in the top two, twice', (g, t) => (g.you?.place ?? 9) <= 2, n: 2),
    ],
    [
      Tasks.win('Win 2 games', 2),
      Tasks.total('Give someone else the Queen of spades 4 times', 'given', 4),
      Tasks.inOne('Take no points in two hands of one game', 'clean', 2),
    ],
    [
      Tasks.winAt('Win 2 games against Normal bots or better', 1, 2),
      Tasks.inOne('Take no points in two hands in a row', 'cleanRun', 2),
      Tasks.games('Finish 2 games without ever taking the Queen', (g, t) => (t['queens'] ?? 0) == 0, n: 2),
    ],
    [
      Tasks.winAt('Win 3 games against Normal bots or better', 1, 3),
      Tasks.total('Shoot the moon', 'moons', 1),
      Tasks.total('Give the Queen to whoever is winning, 3 times', 'givenLead', 3),
    ],
    [
      Tasks.winAt('Win 2 games against Hard bots or better', 2, 2),
      Tasks.inOne('Take no points in three hands of one game', 'clean', 3),
      Tasks.games(
        'Win 2 games without ever taking the Queen',
        (g, t) => g.youWon && (t['queens'] ?? 0) == 0,
        n: 2,
      ),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Normal bots or better', 2, level: 1),
      Tasks.games('Win a game by 10 points or more', (g, t) => g.youWon && (t['ahead'] ?? 0) >= 10),
      Tasks.total('Get through 4 hands without taking a trick', 'noTrick', 4),
    ],
    [
      Tasks.winAt('Win 4 games against Hard bots or better', 2, 4),
      Tasks.games('Finish a game with 10 points or fewer', (g, t) => (t['score'] ?? 0) <= 10),
      Tasks.total('Give the Queen to whoever is winning, 6 times', 'givenLead', 6),
    ],
    [
      Tasks.winAt('Win 6 games against Hard bots or better', 2, 6),
      Tasks.inOne('Take no points in three hands in a row', 'cleanRun', 3),
      Tasks.games(
        'Beat Hard bots or better without ever taking the Queen, twice',
        (g, t) => Tasks.beat(g, 2) && (t['queens'] ?? 0) == 0,
        n: 2,
      ),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Hard bots or better', 2, level: 2),
      Tasks.games(
        'Beat Hard bots or better with 10 points or fewer, twice',
        (g, t) => Tasks.beat(g, 2) && (t['score'] ?? 0) <= 10,
        n: 2,
      ),
      Tasks.games(
        'Shoot the moon and win against Hard bots or better',
        (g, t) => Tasks.beat(g, 2) && (t['moons'] ?? 0) > 0,
      ),
    ],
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
