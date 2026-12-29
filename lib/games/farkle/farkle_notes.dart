import 'dart:math';

import 'package:duel_engine/farkle/farkle.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// The chance a roll of n dice (index) scores nothing.
const farkleOdds = [0.0, 0.667, 0.444, 0.278, 0.157, 0.077, 0.023];

/// What each player did in a game of Farkle, kept as it's played: turns,
/// rolls, Farkles (and on how few dice), hot dice, banks and how big, and
/// keeps that cost dice (a loose 5 kept to roll on, hot dice passed up).
class FarkleTally {
  FarkleTally(int players)
    : traits = [for (var p = 0; p < players; p++) <String, int>{}],
      _behind = List.filled(players, 0);

  final List<Traits> traits;

  /// The keep waiting to see whether its player rolls on: who, and what
  /// it gave away.
  ({int p, bool looseFive, bool missedHot})? _kept;

  /// The furthest behind the leader each has been.
  final List<int> _behind;

  /// Hot dice this turn.
  int _hot = 0;

  void _add(int p, String k, [int n = 1]) => traits[p][k] = (traits[p][k] ?? 0) + n;
  void _max(int p, String k, int v) => traits[p][k] = max(traits[p][k] ?? 0, v);

  /// [g]'s player is about to roll (before [FarkleGame.roll]).
  void rolling(FarkleGame g) {
    final p = g.turn;
    if (g.turnPoints == 0 && g.rolled.isEmpty && g.diceLeft == 6) {
      _add(p, 'turns');
      for (var q = 0; q < g.players; q++) {
        _behind[q] = max(_behind[q], g.scores.reduce(max) - g.scores[q]);
      }
      _hot = 0;
    }
    _add(p, 'rolls');
    if (g.diceLeft <= 2) {
      _add(p, 'fewDice');
      if (g.turnPoints >= 500) _add(p, 'riskyRolls');
    }
    final k = _kept;
    if (k != null && k.p == p) {
      if (k.looseFive) _add(p, 'looseFives');
      if (k.missedHot) _add(p, 'missedHot');
    }
    _kept = null;
  }

  /// [g]'s roll was a Farkle (before [FarkleGame.pass]).
  void farkled(FarkleGame g) {
    final p = g.turn;
    _add(p, 'farkles');
    _add(p, 'lost', g.turnPoints);
    if (g.rolled.length <= 2) _add(p, 'farkleFew');
  }

  /// [g]'s player keeps [keep] of the roll (before [FarkleGame.keep]).
  void keeping(FarkleGame g, Set<int> keep) {
    final p = g.turn;
    final dice = g.rolled;
    final kept = [for (final i in keep) dice[i]];
    final all = keep.length == dice.length;
    if (all) {
      _add(p, 'hot');
      _hot++;
      _max(p, 'hotTurn', _hot);
    }
    // A loose 5 (not part of three or more) kept beside other scoring
    // dice, when it could have been rolled again.
    final fives = kept.where((d) => d == 5).length;
    final looseFive = !all && fives > 0 && fives < 3 && kept.length >= 2;
    // Every die scored, but some were left to roll: hot dice passed up.
    final missedHot = !all && farkleScore(dice) != null;
    _kept = (p: p, looseFive: looseFive, missedHot: missedHot);
  }

  /// [g]'s player banks (before [FarkleGame.bank]).
  void banking(FarkleGame g) {
    final p = g.turn;
    final pts = g.turnPoints;
    _kept = null;
    _add(p, 'banks');
    _add(p, 'banked', pts);
    _max(p, 'bestTurn', pts);
    if (pts >= 1000) _add(p, 'thousands');
    if (g.hotDice) _add(p, 'hotBanked');
    if (!g.hotDice && g.diceLeft >= 4 && pts < 300) _add(p, 'timidBanks');
  }

  List<Traits> finish(FarkleGame g) {
    final w = g.winners;
    int next(int p) => [
      for (var q = 0; q < g.players; q++)
        if (q != p) g.scores[q],
    ].fold(0, max);
    return [
      for (var p = 0; p < g.players; p++)
        {
          ...traits[p],
          'games': 1,
          if (w.length == 1 && w.single == p) ...{
            'wins': 1,
            // How far ahead, how far behind you'd been, and whether someone
            // else had set the score to beat.
            'ahead': g.scores[p] - next(p),
            'behind': _behind[p],
            if (g.closer != p) 'chased': 1,
          },
        },
    ];
  }
}

class FarkleNotes extends GameNotes {
  const FarkleNotes();

  @override
  Set<String> get highs => const {'bestTurn', 'hotTurn', 'ahead', 'behind'};

  @override
  List<String> notes(Traits t, {required int players}) {
    final turns = t['turns'] ?? 0;
    if (turns < 4) return const [];
    final farkles = t['farkles'] ?? 0, banks = t['banks'] ?? 0, rolls = t['rolls'] ?? 0;
    final avgBank = banks == 0 ? 0.0 : (t['banked'] ?? 0) / banks;
    return [
      if (farkles >= 4 && farkles * 2 >= turns) 'Farkles a lot',
      if ((t['riskyRolls'] ?? 0) * 4 >= turns) 'Pushes their luck',
      if (rolls < turns * 1.8 || (t['timidBanks'] ?? 0) * 4 >= turns) 'Banks early',
      if ((t['hot'] ?? 0) * 2 >= turns) 'Finds hot dice',
      if (banks >= 3 && avgBank >= 1200) 'Goes for big turns',
      if (farkles * 5 < turns && turns >= 8) 'Rarely farkles',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final turns = t['turns'] ?? 0;
    if (turns == 0) return const [];
    final farkles = t['farkles'] ?? 0;
    final missed = t['missedHot'] ?? 0, loose = t['looseFives'] ?? 0;
    return [
      if (missed > 0)
        CoachTip(
          'Take the hot dice',
          'You left scoring dice on the table to roll ${missed == 1 ? 'once' : '$missed times'}. When every die '
              'scores, keep them all: you get six fresh dice, which Farkle only about 2% of the time, instead of '
              'rolling one or two (67% and 44%).',
        ),
      if ((t['farkleFew'] ?? 0) >= 2 || (t['riskyRolls'] ?? 0) >= 2)
        const CoachTip(
          'Know when to stop',
          'With few dice left the Farkle odds jump: one die Farkles 67% of the time, two 44%, three 28%. '
              'With a good turn already kept, bank instead of rolling one or two dice.',
        ),
      if (loose > 0)
        const CoachTip(
          'Keep only what you need',
          'You kept a 5 next to other scoring dice and rolled on. A 5 is only 50: rolling it again with the rest '
              'gives you more dice, more chances to score and to get hot dice. Keep the fewest dice that score when '
              'you mean to roll on.',
        ),
      if ((t['hotBanked'] ?? 0) > 0)
        const CoachTip(
          'Roll the hot dice',
          'You banked straight after hot dice. Six fresh dice almost never Farkle (about 2%): roll them '
              'at least once more.',
        ),
      if ((t['timidBanks'] ?? 0) >= 2)
        const CoachTip(
          'Don\'t bank small with lots of dice',
          'You banked under 300 with four or more dice to roll. Four dice Farkle only 16% of the time, five 8%: '
              'roll on and build the turn.',
        ),
      if (turns >= 6 && farkles * 6 < turns)
        const CoachTip('Steady hands', 'You rarely lost a turn to a Farkle.', good: true),
      if ((t['hot'] ?? 0) > 0 && missed == 0)
        const CoachTip('Hot dice', 'You used every scoring die to roll all six again.', good: true),
      if (won) const CoachTip('Banked the most', 'Top score at the end: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'farkles',
      'Turns lost to a Farkle',
      of: ['farkles'],
      per: ['turns'],
      high: 0.4,
      least: 4,
      tooHigh: Fix('Know when to stop', 'Bank as soon as you have 300 and three dice or fewer left.'),
    ),
    Measure(
      'hot',
      'Hot dice you took',
      of: ['hot'],
      per: ['hot', 'missedHot'],
      low: 1,
      weight: 1.2,
      tooLow: Fix('Take the hot dice', 'Before you keep, check: does every die score? Then keep them all.'),
    ),
    Measure(
      'bank',
      'Points a bank',
      of: ['banked'],
      per: ['banks'],
      low: 300,
      top: 1500,
      percent: false,
      least: 3,
      weight: 0.8,
      tooLow: Fix(
        'Don\'t bank small with lots of dice',
        'With four dice or more to roll and under 300, roll again.',
      ),
    ),
    Measure(
      'risky',
      'Turns you risked a good score',
      of: ['riskyRolls'],
      per: ['turns'],
      high: 0.15,
      least: 4,
      tooHigh: Fix('Know when to stop', 'With 500 or more kept and one or two dice left, bank.'),
    ),
    Measure(
      'fives',
      'Turns you kept a spare 5',
      of: ['looseFives'],
      per: ['turns'],
      high: 0.15,
      least: 4,
      weight: 0.7,
      tooHigh: Fix(
        'Keep only what you need',
        'When you mean to roll again, keep one scoring die and roll the 5.',
      ),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.inOne('Bank 500 or more in one turn', 'bestTurn', 500),
      Tasks.total('Get hot dice', 'hot', 1),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.inOne('Bank 1,500 or more in one turn', 'bestTurn', 1500),
      Tasks.games(
        'Finish a game with no bank under 300 with 4 dice or more left',
        (g, t) => (t['banks'] ?? 0) >= 3 && (t['timidBanks'] ?? 0) == 0,
      ),
    ],
    [
      Tasks.winAt('Win against Normal bots or better', 1, 1),
      Tasks.total('Get hot dice 6 times', 'hot', 6),
      Tasks.games(
        'Play 2 games without passing up hot dice',
        (g, t) => (t['hot'] ?? 0) > 0 && (t['missedHot'] ?? 0) == 0,
        n: 2,
      ),
    ],
    [
      Tasks.winAt('Win 3 games against Normal bots or better', 1, 3),
      Tasks.total('Bank 1,000 or more 12 times', 'thousands', 12),
      Tasks.games(
        'Finish a game with a Farkle in a quarter of your turns or fewer',
        (g, t) => (t['turns'] ?? 0) >= 6 && (t['farkles'] ?? 0) * 4 <= (t['turns'] ?? 0),
      ),
    ],
    [
      Tasks.winsInARow('Win 2 games in a row', 2),
      Tasks.inOne('Bank 2,500 or more in one turn', 'bestTurn', 2500),
      Tasks.inOne('Get hot dice twice in one turn', 'hotTurn', 2),
    ],
    [
      Tasks.winAt('Win against Hard bots or better', 2, 1),
      Tasks.games('Win after being 2,000 or more behind', (g, t) => g.youWon && (t['behind'] ?? 0) >= 2000),
      Tasks.inOne('Bank 1,000 or more 5 times in one game', 'thousands', 5),
    ],
    [
      Tasks.winAt('Win 5 games against Hard bots or better', 2, 5),
      Tasks.games('Win by 3,000 or more', (g, t) => g.youWon && (t['ahead'] ?? 0) >= 3000),
      Tasks.inOne('Bank 3,000 or more in one turn', 'bestTurn', 3000),
    ],
    [
      Tasks.winsInARow('Win 2 in a row against Hard bots or better', 2, level: 2),
      Tasks.games(
        'Win on the last turn, past a score someone else set',
        (g, t) => g.youWon && (t['chased'] ?? 0) > 0,
      ),
      Tasks.games('Beat Hard bots by 4,000 or more', (g, t) => Tasks.beat(g, 2) && (t['ahead'] ?? 0) >= 4000),
    ],
    [
      Tasks.winAt('Win 12 games against Hard bots or better', 2, 12),
      Tasks.inOne('Get hot dice three times in one turn', 'hotTurn', 3),
      Tasks.games(
        'Beat Hard bots after being 3,000 or more behind',
        (g, t) => Tasks.beat(g, 2) && (t['behind'] ?? 0) >= 3000,
      ),
    ],
    [
      Tasks.winsInARow('Win 4 in a row against Hard bots or better', 4, level: 2),
      Tasks.inOne('Bank 4,000 or more in one turn', 'bestTurn', 4000),
      Tasks.games(
        'Beat Hard bots with one Farkle at most',
        (g, t) => Tasks.beat(g, 2) && (t['turns'] ?? 0) >= 6 && (t['farkles'] ?? 0) <= 1,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.big',
      'Big turn',
      'Bank 3,000 or more in one turn.',
      100,
      (g, _) => (g.you!.traits['bestTurn'] ?? 0) >= 3000,
    ),
    GameFeat(
      '$gameId.hotHot',
      'On fire',
      'Get hot dice twice in one turn.',
      75,
      (g, _) => (g.you!.traits['hotTurn'] ?? 0) >= 2,
    ),
    GameFeat(
      '$gameId.clean',
      'No Farkles',
      'Win a game of Farkle without a single Farkle.',
      150,
      (g, _) => g.youWon && (g.you!.traits['farkles'] ?? 0) == 0,
    ),
  ];
}
