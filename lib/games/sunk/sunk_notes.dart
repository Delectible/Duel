import 'package:duel_engine/sunk/sunk.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each diver did in a game of Sunk, from the event log (all public:
/// bags and the drift are face up): cards turned up (and deep ones, with 4+
/// treasures in the bag and no Spare Air), choices between two, dives
/// ended surfacing or sunk, points banked and lost, early surfacing (2 or
/// fewer treasures), full hauls, big banks (40+) and the best one, Spare Air used,
/// Captain Boos turned up, frights suffered, the score and how far ahead.
List<Traits> sunkTraits(SunkGame g, {List<SunkEvent> before = const []}) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  final bag = List.filled(n, 0);
  final air = List.filled(n, 0);
  for (final e in [...before, ...g.events]) {
    switch (e) {
      case SunkFlipped(:final player, :final card, :final scared):
        if (player < 0) break;
        if (scared) {
          add(player, 'scared');
        } else if (card.kind == SunkKind.boo) {
          add(player, 'boos');
        } else {
          add(player, 'draws');
          if (bag[player] >= 4 && air[player] == 0) add(player, 'deep');
        }
      case SunkChoosing(:final player):
        add(player, 'choices');
      case SunkKept(:final player, :final card):
        if (card.isTreasure) {
          bag[player]++;
        } else {
          air[player]++;
        }
      case SunkSaved(:final player):
        air[player]--;
        add(player, 'saved');
      case SunkBusted(:final player, :final lost):
        bag[player] = 0;
        add(player, 'busts');
        add(player, 'lost', lost);
        if (lost >= 20) add(player, 'bigBusts');
      case SunkSurfaced(:final player, :final points, :final haul):
        if (!haul && bag[player] <= 2) add(player, 'early');
        bag[player] = 0;
        add(player, 'surfaced');
        add(player, 'banked', points);
        if (haul) add(player, 'hauls');
        if (points >= 40) add(player, 'bigBanks');
        if (points >= 25) add(player, 'goodBanks');
        if (points > (t[player]['bestBank'] ?? 0)) t[player]['bestBank'] = points;
      case SunkRoundOver():
        for (var p = 0; p < n; p++) {
          air[p] = 0;
        }
      case SunkBoo() || SunkReshuffled():
        break;
    }
  }
  final top = g.scores.reduce((a, b) => a > b ? a : b);
  final tops = g.scores.where((s) => s == top).length;
  for (var p = 0; p < n; p++) {
    t[p]['dives'] = (t[p]['surfaced'] ?? 0) + (t[p]['busts'] ?? 0);
    t[p]['games'] = 1;
    t[p]['score'] = g.scores[p];
    if (g.isOver && tops == 1 && g.scores[p] == top) {
      t[p]['wins'] = 1;
      t[p]['ahead'] =
          top -
          [
            for (var q = 0; q < n; q++)
              if (q != p) g.scores[q],
          ].fold(0, (a, b) => a > b ? a : b);
    }
  }
  return t;
}

class SunkNotes extends GameNotes {
  const SunkNotes();

  @override
  Set<String> get highs => const {'bestBank', 'score', 'ahead'};

  @override
  List<String> notes(Traits t, {required int players}) {
    final dives = t['dives'] ?? 0;
    if (dives < 2) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    final draws = v('draws');
    return [
      if (v('busts') >= dives * 0.5) 'Sinks a lot',
      if (v('busts') <= dives * 0.15 && dives >= 4) 'Rarely sinks',
      if (draws >= dives * 4) 'Dives deep',
      if (v('early') >= dives * 0.4) 'Surfaces early',
      if (v('deep') >= dives) 'Pushes their luck',
      if (v('hauls') >= games) 'Goes for full hauls',
      if (v('boos') >= games * 2) 'Friends with the ghost',
      if (games >= 3 && v('wins') * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final dives = t['dives'] ?? 0;
    if (dives < 2) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    final banked = v('banked'), lost = v('lost');
    return [
      if (v('busts') >= 2 && lost >= banked * 0.5)
        const CoachTip(
          'Keep the card with fewer twins',
          'Each number in your bag is one you can\'t keep again. Big numbers have the most copies (eight 8s, '
              'one 1): when you choose, look at the strip and keep the one with fewer left in the sea.',
        ),
      if (v('bigBusts') > 0)
        const CoachTip(
          'Don\'t gamble a big bag',
          'You lost 20 or more in one dive. If the drift card doesn\'t fit your bag, a dive is a blind flip: '
              'with a big bag, surface and keep it.',
        ),
      if (v('early') >= dives * 0.5 && v('busts') <= dives * 0.2)
        const CoachTip(
          'Dive while the drift fits',
          'You often came up with one or two treasures. When the face-up drift card is one you can keep, a dive '
              'can\'t sink you: take the free treasure.',
        ),
      if (dives >= games * 3 && v('busts') >= 2)
        const CoachTip(
          'Count the sea',
          'The sea is only reshuffled when it runs dry, so what\'s gone stays gone. The strip under the table '
              'shows how many of each number are left: red ones are numbers you hold.',
        ),
      if (v('hauls') > 0)
        const CoachTip('Full haul', 'Six different treasures: a big bonus. Well dived.', good: true),
      if (v('saved') > 0 && v('busts') == 0)
        const CoachTip('Never sunk', 'Spare Air saved you and you never lost a bag.', good: true),
      if (won && games == 1) const CoachTip('Treasure hunter', 'You brought up the most: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'busts',
      'Dives that sank',
      of: ['busts'],
      per: ['dives'],
      high: 0.4,
      least: 3,
      tooHigh: Fix(
        'Don\'t gamble a big bag',
        'With four treasures in the bag, surface unless the drift card fits.',
      ),
    ),
    Measure(
      'kept',
      'Points you brought up',
      of: ['banked'],
      per: ['banked', 'lost'],
      low: 0.55,
      weight: 0.8,
      tooLow: Fix(
        'Keep the card with fewer twins',
        'When you choose, keep the number with fewer left in the sea.',
      ),
    ),
    Measure(
      'early',
      'Dives you left early',
      of: ['early'],
      per: ['dives'],
      high: 0.35,
      least: 3,
      tooHigh: Fix('Dive while the drift fits', 'If the face-up drift card fits your bag, always take it.'),
    ),
    Measure(
      'deep',
      'Cards a dive',
      of: ['draws'],
      per: ['dives'],
      low: 2.5,
      top: 7,
      percent: false,
      least: 3,
      weight: 0.5,
      tooLow: Fix('Stay down longer', 'Go for a third treasure before you think about coming up.'),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.total('Surface 5 times with treasure', 'surfaced', 5),
      Tasks.inOne('Bank 20 or more from one dive', 'bestBank', 20),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Bank 200 points in all', 'banked', 200),
      Tasks.total('Use Spare Air to save a dive', 'saved', 1),
    ],
    [
      Tasks.winAt('Win against Normal bots or better', 1, 1),
      Tasks.inOne('Bank 30 or more from one dive', 'bestBank', 30),
      Tasks.games(
        'Finish a game sinking once at most',
        (g, t) => (t['dives'] ?? 0) >= 3 && (t['busts'] ?? 0) <= 1,
      ),
    ],
    [
      Tasks.winAt('Win 3 games against Normal bots or better', 1, 3),
      Tasks.total('Bank 25 or more from a dive, 6 times', 'goodBanks', 6),
      Tasks.total('Surface with six different treasures', 'hauls', 1),
    ],
    [
      Tasks.winsInARow('Win 2 games in a row', 2),
      Tasks.inOne('Finish a game with 120 points or more', 'score', 120),
      Tasks.games(
        'Finish a game without sinking',
        (g, t) => (t['dives'] ?? 0) >= 3 && (t['busts'] ?? 0) == 0,
      ),
    ],
    [
      Tasks.winAt('Win against Hard bots or better', 2, 1),
      Tasks.inOne('Bank 40 or more from one dive', 'bestBank', 40),
      Tasks.games('Win by 30 points or more', (g, t) => g.youWon && (t['ahead'] ?? 0) >= 30),
    ],
    [
      Tasks.winAt('Win 5 games against Hard bots or better', 2, 5),
      Tasks.inOne('Bank 25 or more four times in one game', 'goodBanks', 4),
      Tasks.games('Win without sinking', (g, t) => g.youWon && (t['busts'] ?? 0) == 0),
    ],
    [
      Tasks.winsInARow('Win 2 in a row against Hard bots or better', 2, level: 2),
      Tasks.inOne('Finish a game with 150 points or more', 'score', 150),
      Tasks.inOne('Surface with six different treasures twice in one game', 'hauls', 2),
    ],
    [
      Tasks.winAt('Win 12 games against Hard bots or better', 2, 12),
      Tasks.inOne('Surface with six different treasures 3 times in one game', 'hauls', 3),
      Tasks.games(
        'Beat Hard bots by 60 points or more',
        (g, t) => Tasks.beat(g, 2) && (t['ahead'] ?? 0) >= 60,
      ),
    ],
    [
      Tasks.winsInARow('Win 4 in a row against Hard bots or better', 4, level: 2),
      Tasks.inOne('Finish a game with 180 points or more', 'score', 180),
      Tasks.games(
        'Beat three Hard bots or more without sinking',
        (g, t) => g.size >= 4 && Tasks.beat(g, 2) && (t['busts'] ?? 0) == 0,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.haul',
      'Full haul',
      'Surface with six different treasures.',
      75,
      (g, _) => (g.you!.traits['hauls'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.dry',
      'Bone dry',
      'Win a game of Sunk without ever sinking.',
      100,
      (g, _) => g.youWon && (g.you!.traits['busts'] ?? 0) == 0,
    ),
    GameFeat(
      '$gameId.big',
      'Big catch',
      'Bank 40 or more from one dive.',
      100,
      (g, _) => (g.you!.traits['bigBanks'] ?? 0) > 0,
    ),
  ];
}
