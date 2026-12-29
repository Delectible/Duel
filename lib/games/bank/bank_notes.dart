import 'dart:math';

import 'package:duel_engine/bank/bank.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Bank!, kept as it's played (the
/// engine keeps the rolls, not who banked when): rolls, banks (how much,
/// on which roll), rounds lost to a 7 and what they lost, rounds nobody
/// banked more in ('topBanks'), banks right before the 7 ('justInTime').
class BankTally {
  BankTally(int players) : traits = [for (var p = 0; p < players; p++) <String, int>{}];

  final List<Traits> traits;

  void _add(int p, String k, [int n = 1]) => traits[p][k] = (traits[p][k] ?? 0) + n;
  void _max(int p, String k, int v) => traits[p][k] = max(traits[p][k] ?? 0, v);

  /// Who has banked since the last roll.
  final Set<int> _lately = {};

  /// The round's done: whoever banked the most.
  void _top(BankGame g) {
    final most = g.bankedAt.fold(0, (m, b) => max(m, b ?? 0));
    if (most == 0) return;
    for (var p = 0; p < g.players; p++) {
      if (g.bankedAt[p] == most) _add(p, 'topBanks');
    }
  }

  /// [r] was just rolled in [g] by [roller].
  void rolled(BankGame g, int roller, BankRoll r) {
    _add(roller, 'rolls');
    if (r.kind == BankRollKind.doubled) _add(roller, 'doubles');
    if (r.kind != BankRollKind.bust) {
      _lately.clear();
      return;
    }
    for (final p in _lately) {
      _add(p, 'justInTime');
    }
    _lately.clear();
    _top(g);
    _add(roller, 'sevens');
    final last = g.round >= g.rounds;
    for (final p in g.stillIn) {
      _add(p, 'busts');
      _add(p, 'lost', r.before);
      // The last round: banking before the 7 would have won it, whoever
      // else banked too.
      if (last) {
        final mine = g.scores[p] + r.before;
        final best = [
          for (var q = 0; q < g.players; q++)
            if (q != p) g.banked[q] ? g.scores[q] : g.scores[q] + r.before,
        ].fold(0, max);
        if (mine > best) _add(p, 'threwWin');
      }
    }
  }

  /// [p] just banked in [g].
  void banked(BankGame g, int p) {
    final amount = g.bankedAt[p] ?? 0;
    _add(p, 'banks');
    _add(p, 'banked', amount);
    _add(p, 'bankRolls', g.rolls);
    _max(p, 'bestBank', amount);
    _max(p, 'latest', g.rolls);
    if (g.rolls < bankSafeRolls) _add(p, 'freeBanks');
    if (g.rolls >= 8) _add(p, 'lateBanks');
    if (g.stillIn.isEmpty && g.players > 1) _add(p, 'lastIn');
    _lately.add(p);
    if (g.stillIn.isEmpty) _top(g);
    // The last round: banked short of someone who's already banked more
    // (they can't lose it), so the game's gone.
    if (g.round >= g.rounds) {
      final ahead = [
        for (var q = 0; q < g.players; q++)
          if (q != p && g.banked[q] && g.scores[q] > g.scores[p]) q,
      ];
      if (ahead.isNotEmpty) _add(p, 'lockedLoss');
    }
  }

  /// Everyone's traits for the finished game.
  List<Traits> finish(BankGame g) {
    final w = g.winners;
    return [
      for (var p = 0; p < g.players; p++)
        {
          ...traits[p],
          'rounds': g.rounds,
          'games': 1,
          'score': g.scores[p],
          if (w.length == 1 && w.single == p) ...{
            'wins': 1,
            'ahead':
                g.scores[p] -
                [
                  for (var q = 0; q < g.players; q++)
                    if (q != p) g.scores[q],
                ].fold(0, max),
          },
        },
    ];
  }
}

class BankNotes extends GameNotes {
  const BankNotes();

  @override
  Set<String> get highs => const {'bestBank', 'latest', 'score', 'ahead'};

  @override
  List<String> notes(Traits t, {required int players}) {
    final rounds = t['rounds'] ?? 0, banks = t['banks'] ?? 0, busts = t['busts'] ?? 0;
    if (rounds < 3) return const [];
    final avgRoll = banks == 0 ? 0.0 : (t['bankRolls'] ?? 0) / banks;
    final avgBank = banks == 0 ? 0.0 : (t['banked'] ?? 0) / banks;
    return [
      if (busts >= 3 && busts * 10 >= rounds * 7) 'Gets caught by the 7',
      if (banks >= 3 && avgRoll <= 5) 'Banks early',
      if (banks >= 3 && avgRoll >= 10) 'Pushes their luck',
      if (busts == 0 && rounds >= 5)
        'Never caught by a 7'
      else if (rounds >= 5 && busts * 10 <= rounds * 3)
        'Rarely caught by a 7',
      if ((t['lastIn'] ?? 0) * 4 >= rounds && (t['lastIn'] ?? 0) >= 2) 'Last to bank',
      if (banks >= 3 && avgBank >= 350) 'Banks big',
      if ((t['freeBanks'] ?? 0) >= 2) 'Banks in the safe rolls',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final rounds = t['rounds'] ?? 0, banks = t['banks'] ?? 0, busts = t['busts'] ?? 0;
    if (rounds == 0) return const [];
    final avgRoll = banks == 0 ? 0.0 : (t['bankRolls'] ?? 0) / banks;
    final lost = t['lost'] ?? 0;
    return [
      if ((t['threwWin'] ?? 0) > 0 || (t['lockedLoss'] ?? 0) > 0)
        const CoachTip(
          'Play to the scores',
          'In the last round, look at the scores before each roll. Ahead: bank as soon as banking puts you out '
              'of reach. Behind: you need to stay in until banking puts you past everyone who has already banked; '
              'banking for less only locks in the loss.',
        ),
      if (busts >= 2 && busts * 2 > rounds)
        CoachTip(
          'Bank sooner',
          'You lost $lost to sevens. After the third roll, every roll has a 1 in 6 chance of a 7. One more roll '
              'is 83% safe, two 69%, four under 50%: the longer you wait, the likelier you lose the lot. When the '
              'bank is more than you could stand to lose, take it.',
        ),
      if ((t['freeBanks'] ?? 0) > 0)
        const CoachTip(
          'Ride the safe rolls',
          'You banked before the third roll. The first three rolls can\'t hurt you (a 7 adds 70), so banking '
              'then gives away free points. Wait until at least the third roll is in.',
        ),
      if (banks >= 3 && avgRoll <= 5 && busts * 4 <= rounds)
        const CoachTip(
          'Roll a little longer',
          'You banked early most rounds. After the safe rolls a 7 is 1 in 6, but doubles are 1 in 6 too and '
              'double the bank, and every other roll adds about 7. While the bank is still small, a few more rolls '
              'are worth the risk.',
        ),
      if (busts == 0 && banks > 0)
        const CoachTip('Never caught', 'No 7 took a bank off you. Good timing.', good: true),
      if (won) const CoachTip('Top of the bank', 'Most points at the end: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'busts',
      'Rounds lost to a 7',
      of: ['busts'],
      per: ['rounds'],
      high: 0.5,
      least: 3,
      tooHigh: Fix(
        'Bank sooner',
        'Pick a number before the round, say 200, and bank the moment you pass it.',
      ),
    ),
    Measure(
      'roll',
      'The roll you bank on',
      of: ['bankRolls'],
      per: ['banks'],
      low: 5,
      high: 10,
      top: 15,
      percent: false,
      least: 2,
      weight: 0.7,
      tooLow: Fix('Roll a little longer', 'Stay in for two more rolls than feels right, one round in three.'),
      tooHigh: Fix('Bank sooner', 'Bank by the tenth roll, whatever the others do.'),
    ),
    Measure(
      'free',
      'Banks in the safe rolls',
      of: ['freeBanks'],
      per: ['banks'],
      high: 0,
      weight: 1.3,
      tooHigh: Fix('Ride the safe rolls', 'Never bank before the third roll is in.'),
    ),
    Measure(
      'kept',
      'Points you kept',
      of: ['banked'],
      per: ['banked', 'lost'],
      low: 0.45,
      weight: 0.7,
      tooLow: Fix('Bank sooner', 'When the bank would double your score, take it.'),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.total('Bank in 5 rounds', 'banks', 5),
      Tasks.inOne('Bank 200 or more in one go', 'bestBank', 200),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Bank the most in 8 rounds', 'topBanks', 8),
      Tasks.games(
        'Play a game without banking in the three safe rolls',
        (g, t) => (t['banks'] ?? 0) >= 3 && (t['freeBanks'] ?? 0) == 0,
      ),
    ],
    [
      Tasks.winAt('Win against Normal bots or better', 1, 1),
      Tasks.inOne('Bank 400 or more in one go', 'bestBank', 400),
      Tasks.total('Bank on the last roll before a 7, twice', 'justInTime', 2),
    ],
    [
      Tasks.winAt('Win 3 games against Normal bots or better', 1, 3),
      Tasks.inOne('Bank the most in 4 rounds of one game', 'topBanks', 4),
      Tasks.total('Be the last one in and still bank, 6 times', 'lastIn', 6),
    ],
    [
      Tasks.winsInARow('Win 2 games in a row', 2),
      Tasks.inOne('Bank 800 or more in one go', 'bestBank', 800),
      Tasks.games(
        'Bank in 5 rounds of a game, never in the three safe rolls',
        (g, t) => (t['banks'] ?? 0) >= 5 && (t['freeBanks'] ?? 0) == 0,
      ),
    ],
    [
      Tasks.winAt('Win against Hard bots or better', 2, 1),
      Tasks.inOne('Bank just before a 7 twice in one game', 'justInTime', 2),
      Tasks.games('Win by 500 or more', (g, t) => g.youWon && (t['ahead'] ?? 0) >= 500),
    ],
    [
      Tasks.winAt('Win 5 games against Hard bots or better', 2, 5),
      Tasks.inOne('Bank the most in 5 rounds of one game', 'topBanks', 5),
      Tasks.inOne('Finish a game with 2,000 points or more', 'score', 2000),
    ],
    [
      Tasks.winsInARow('Win 2 in a row against Hard bots or better', 2, level: 2),
      Tasks.inOne('Bank 1,000 or more in one go', 'bestBank', 1000),
      Tasks.games(
        'Beat Hard bots with 2,000 points or more',
        (g, t) => Tasks.beat(g, 2) && (t['score'] ?? 0) >= 2000,
      ),
    ],
    [
      Tasks.winAt('Win 12 games against Hard bots or better', 2, 12),
      Tasks.games('Beat Hard bots by 800 or more', (g, t) => Tasks.beat(g, 2) && (t['ahead'] ?? 0) >= 800),
      Tasks.inOne('Bank 1,250 or more in one go', 'bestBank', 1250),
    ],
    [
      Tasks.winsInARow('Win 4 in a row against Hard bots or better', 4, level: 2),
      Tasks.games(
        'Beat Hard bots with 2,500 points or more',
        (g, t) => Tasks.beat(g, 2) && (t['score'] ?? 0) >= 2500,
      ),
      Tasks.games(
        'Beat three Hard bots or more, banking the most 4 times',
        (g, t) => g.size >= 4 && Tasks.beat(g, 2) && (t['topBanks'] ?? 0) >= 4,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.big',
      'Big bank',
      'Bank 500 or more in one go.',
      100,
      (g, _) => (g.you!.traits['bestBank'] ?? 0) >= 500,
    ),
    GameFeat(
      '$gameId.steel',
      'Nerves of steel',
      'Bank on the 10th roll of a round or later.',
      75,
      (g, _) => (g.you!.traits['latest'] ?? 0) >= 10,
    ),
    GameFeat(
      '$gameId.clean',
      'Untouchable',
      'Win a game of 10 rounds or more without losing a round to a 7.',
      100,
      (g, _) => g.youWon && (g.you!.traits['rounds'] ?? 0) >= 10 && (g.you!.traits['busts'] ?? 0) == 0,
    ),
  ];
}
