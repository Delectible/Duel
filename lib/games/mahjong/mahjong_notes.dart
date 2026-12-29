import 'dart:math';

import 'package:duel_engine/mahjong/mahjong.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What everyone did in a game of Mahjong, from its events: hands won (and
/// how), discards that gave someone Mahjong, calls, joker swaps, the
/// dearest line. Also lines won from each part of the card ('in.quints'),
/// lines worth 35 or more ('dear'), and how far clear of the next best
/// ('ahead').
List<Traits> mahjongTraits(Mahjong g) {
  final t = [for (var p = 0; p < 4; p++) <String, int>{}];
  void add(int p, String k, [int n = 1]) => t[p][k] = (t[p][k] ?? 0) + n;
  for (final e in g.events) {
    switch (e) {
      case Called():
        add(e.player, 'calls');
      case Exchanged():
        add(e.player, 'swaps');
      case Discarded(:final tile):
        add(e.player, 'discards');
        if (isJoker(tile)) add(e.player, 'jokersThrown');
      case Won(:final result):
        final p = e.player;
        add(p, 'wins');
        if (result.selfDrawn) add(p, 'selfDrawn');
        if (result.made!.line.concealed) add(p, 'concealedWins');
        if (result.jokerless) add(p, 'jokerless');
        if (result.made!.line.pairsOnly) add(p, 'pairsWins');
        add(p, 'in.${result.made!.line.section.name}');
        if (result.value >= 35) add(p, 'dear');
        t[p]['bestLine'] = max(t[p]['bestLine'] ?? 0, result.value);
        final from = result.from;
        if (from != null) add(from, 'dealtIn');
      case HandDealt() || Drew() || Passed() || Voted() || WallGame():
        break;
    }
  }
  final hands = g.results.length;
  return [
    for (var p = 0; p < 4; p++)
      {
        ...t[p],
        'games': 1,
        'hands': hands,
        'ahead': max(
          0,
          g.scores[p] -
              [
                for (var q = 0; q < 4; q++)
                  if (q != p) g.scores[q],
              ].reduce(max),
        ),
        if (g.leaders.length == 1 && g.leaders.single == p) 'won': 1,
      },
  ];
}

class MahjongNotes extends GameNotes {
  const MahjongNotes();

  @override
  Set<String> get highs => const {'bestLine'};

  @override
  List<String> notes(Traits t, {required int players}) {
    final hands = t['hands'] ?? 0;
    if (hands < 1) return const [];
    final calls = t['calls'] ?? 0;
    final wins = t['wins'] ?? 0;
    return [
      if (wins * 2 >= hands && wins >= 2) 'Wins a lot of hands',
      if ((t['dealtIn'] ?? 0) * 3 >= hands && (t['dealtIn'] ?? 0) >= 2) 'Throws winning tiles',
      if (calls >= hands * 3) 'Calls everything',
      if (calls == 0 && hands >= 2) 'Keeps a concealed hand',
      if ((t['concealedWins'] ?? 0) >= 1) 'Wins without calling',
      if ((t['swaps'] ?? 0) >= hands * 2) 'Hunts for jokers',
      if ((t['selfDrawn'] ?? 0) >= 2) 'Draws their own wins',
      if ((t['jokerless'] ?? 0) >= 1) 'Wins without jokers',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final hands = t['hands'] ?? 0;
    if (hands == 0) return const [];
    final dealtIn = t['dealtIn'] ?? 0;
    final calls = t['calls'] ?? 0;
    final wins = t['wins'] ?? 0;
    return [
      if (dealtIn > 0)
        CoachTip(
          'Watch what they show',
          'You discarded the winning tile ${dealtIn == 1 ? 'once' : '$dealtIn times'}, and paid double for it. '
              'When someone has two or three groups face up, look at which lines still fit them, and hold on to '
              'the tiles those lines need.',
        ),
      if (wins == 0)
        const CoachTip(
          'Pick a line early',
          'After the Charleston, pin one or two lines from the card that your tiles already lean towards, and '
              'throw everything else. Changing lines late rarely gets there before the wall runs out.',
        ),
      if (wins == 0 && calls == 0 && hands >= 1)
        const CoachTip(
          'Call for your groups',
          'You never called a discard. On an exposed (X) line, calling for a pung or kong finishes a group at '
              'once, and it can be with jokers: two real tiles are not needed.',
        ),
      if ((t['jokersThrown'] ?? 0) > 0)
        const CoachTip(
          'Keep your jokers',
          'You discarded a joker. A joker stands in for any tile in a group of three or more, and nobody can '
              'call it once it\'s thrown: unless your line is all pairs, it\'s the last tile to give up.',
        ),
      const CoachTip(
        'Pass with a plan',
        'In the Charleston, keep pairs and tiles of the suit or numbers you\'re collecting, and pass winds and '
            'lone tiles. Never pass a pair or flowers you might want.',
      ),
      if ((t['concealedWins'] ?? 0) > 0)
        const CoachTip(
          'Concealed',
          'You won a concealed (C) line: every tile but the last your own.',
          good: true,
        ),
      if ((t['jokerless'] ?? 0) > 0)
        const CoachTip('No jokers', 'You won without a single joker: the line paid double.', good: true),
      if (wins > 0 && dealtIn == 0)
        const CoachTip('Safe hands', 'You won hands and never threw anyone their Mahjong.', good: true),
      if (won) const CoachTip('Top of the table', 'The most points after the last hand: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'wins',
      'Hands you won',
      of: ['wins'],
      per: ['hands'],
      low: 0.2,
      least: 2,
      weight: 0.7,
      tooLow: Fix(
        'Pick a line early',
        'Choose two lines from the card before the Charleston ends, and stick to them.',
      ),
    ),
    Measure(
      'fed',
      'Hands you threw the winner',
      of: ['dealtIn'],
      per: ['hands'],
      high: 0.2,
      tooHigh: Fix(
        'Watch what they show',
        'Late in a hand, throw only tiles someone else has thrown before.',
      ),
    ),
    Measure(
      'calls',
      'Calls a hand',
      of: ['calls'],
      per: ['hands'],
      low: 0.5,
      high: 3,
      top: 5,
      percent: false,
      least: 2,
      weight: 0.5,
      tooLow: Fix('Call for your groups', 'On an X line, call the first tile that finishes a group.'),
      tooHigh: Fix('Call less, hide more', 'Let the first call go by unless it finishes a group you need.'),
    ),
    Measure(
      'jokers',
      'Jokers thrown away',
      of: ['jokersThrown'],
      per: ['games'],
      high: 0,
      top: 3,
      percent: false,
      weight: 1.3,
      tooHigh: Fix('Keep your jokers', 'Never discard a joker unless your line is all pairs.'),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.total('Play 4 hands', 'hands', 4),
      Tasks.total('Call 3 discards', 'calls', 3),
      Tasks.games('Finish a game without throwing a joker away', (g, t) => (t['jokersThrown'] ?? 0) == 0),
    ],
    [
      Tasks.total('Win a hand', 'wins', 1),
      Tasks.total('Swap a tile for a joker', 'swaps', 1),
      Tasks.games('Finish a game without throwing the winner their tile', (g, t) => (t['dealtIn'] ?? 0) == 0),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Draw the winning tile yourself', 'selfDrawn', 1),
      Tasks.total('Win 3 hands', 'wins', 3),
    ],
    [
      Tasks.winAt('Win 2 games against Normal bots or better', 1, 2),
      Tasks.total('Win a hand on a concealed (C) line', 'concealedWins', 1),
      Tasks.total('Win a hand from Consecutive Run', 'in.runs', 1),
    ],
    [
      Tasks.total('Win 5 hands against Normal bots or better', 'wins', 5, level: 1),
      Tasks.inOne('Win two hands in one game', 'wins', 2),
      Tasks.total('Swap tiles for jokers 6 times', 'swaps', 6),
    ],
    [
      Tasks.winAt('Win 2 games against Hard bots or better', 2, 2),
      Tasks.games(
        'Win a game without throwing anyone their winning tile',
        (g, t) => g.youWon && (t['dealtIn'] ?? 0) == 0,
      ),
      Tasks.total('Win a hand from Winds & Dragons', 'in.winds', 1),
    ],
    [
      Tasks.games('Win 2 games by 50 points or more', (g, t) => g.youWon && (t['ahead'] ?? 0) >= 50, n: 2),
      Tasks.total('Draw the winning tile yourself, 5 times', 'selfDrawn', 5),
      Tasks.total('Win a hand from 369', 'in.threes', 1),
    ],
    [
      Tasks.winAt('Win 4 games against Hard bots or better', 2, 4),
      Tasks.total('Win 12 hands against Hard bots or better', 'wins', 12, level: 2),
      Tasks.total('Win 3 hands on concealed (C) lines', 'concealedWins', 3),
    ],
    [
      Tasks.winAt('Win 5 games against Hard bots or better', 2, 5),
      Tasks.total('Win a hand worth 35 points or more on the card', 'dear', 1),
      Tasks.games(
        'Win by 100 points against Hard bots or better, twice',
        (g, t) => Tasks.beat(g, 2) && (t['ahead'] ?? 0) >= 100,
        n: 2,
      ),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Hard bots or better', 2, level: 2),
      Tasks.games(
        'Win a hand with no joker in it',
        (g, t) => (t['jokerless'] ?? 0) + (t['pairsWins'] ?? 0) > 0,
      ),
      Tasks.games(
        'Beat Hard bots or better, never throwing a winning tile, 3 times',
        (g, t) => Tasks.beat(g, 2) && (t['dealtIn'] ?? 0) == 0,
        n: 3,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.concealed',
      'All my own',
      'Win a Mahjong hand on a concealed (C) line.',
      75,
      (g, _) => (g.you!.traits['concealedWins'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.jokerless',
      'No jokers',
      'Win a Mahjong hand without a joker.',
      100,
      (g, _) => (g.you!.traits['jokerless'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.pairs',
      'Singles & Pairs',
      'Win a Mahjong hand from the Singles & Pairs section.',
      200,
      (g, _) => (g.you!.traits['pairsWins'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.clean',
      'Never fed',
      'Win a four-hand game of Mahjong without discarding anyone\'s winning tile.',
      100,
      (g, _) => g.youWon && (g.you!.traits['hands'] ?? 0) >= 4 && (g.you!.traits['dealtIn'] ?? 0) == 0,
    ),
  ];
}
