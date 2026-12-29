import 'package:duel_engine/four_in_a_row/four_in_a_row.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Four in a Row, replayed from its
/// moves: discs dropped, in the middle column and on the edges, threats
/// made (a new four waiting to be dropped), two at once, the other's four
/// blocked or missed, wins missed, and spaces given away (a disc right under
/// the other's winning space); the winner's four ('four') across, up or
/// slanted.
/// [winner]: who won (online it can be by time or by giving up; null: a
/// draw, or as the board says).
List<Traits> rowTraits(FourInARow g, {int? winner}) {
  final t = [<String, int>{}, <String, int>{}];
  void add(int p, String k) => t[p][k] = (t[p][k] ?? 0) + 1;
  final b = FourInARow(first: g.first);
  for (final col in g.moves) {
    if (!b.canDrop(col)) break;
    final p = b.turn, o = 1 - p;
    final mine = b.winningMoves(p), theirs = b.winningMoves(o);
    b.drop(col);
    add(p, 'moves');
    if (col == FourInARow.cols ~/ 2) add(p, 'centre');
    if (col == 0 || col == FourInARow.cols - 1) add(p, 'edge');
    if (b.winner == p) break;
    if (mine.isNotEmpty) add(p, 'missedWins');
    if (theirs.contains(col)) {
      add(p, 'blocks');
    } else if (theirs.length == 1) {
      // One four waiting (two at once can't both be blocked).
      add(p, 'missedBlocks');
    }
    if (b.isOver) break;
    final now = b.winningMoves(p);
    if (now.length > mine.where((c) => c != col).length) add(p, 'threats');
    if (now.length >= 2) add(p, 'doubles');
    if (!theirs.contains(col) && b.winningMoves(o).contains(col)) add(p, 'gifts');
  }
  t[g.first]['first'] = 1;
  final w = winner ?? g.winner;
  for (var p = 0; p < 2; p++) {
    t[p]['games'] = 1;
    if (w == p) t[p]['wins'] = 1;
  }
  if (g.winner != null && g.winner == w && g.winningLine.length == 4) {
    final (c0, r0) = g.winningLine.first;
    final (c1, r1) = g.winningLine.last;
    final kind = c0 == c1 ? 'upDown' : (r0 == r1 ? 'across' : 'diagonal');
    t[w!]
      ..['four'] = 1
      ..[kind] = 1;
  }
  return t;
}

class RowNotes extends GameNotes {
  const RowNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final moves = t['moves'] ?? 0;
    if (moves < 4) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    return [
      if (v('doubles') >= games) 'Sets up double threats',
      if (v('centre') >= moves * 0.35) 'Plays the middle',
      if (v('edge') >= moves * 0.35) 'Hugs the edges',
      if (v('threats') >= moves * 0.2) 'Makes threats',
      if (v('missedBlocks') >= games && v('missedBlocks') * 2 >= games) 'Misses threats',
      if (v('gifts') >= games) 'Gives away spaces',
      if (v('diagonal') >= 2 && v('diagonal') * 2 >= v('wins')) 'Wins on the slant',
      if (games >= 3 && v('wins') * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final moves = t['moves'] ?? 0;
    if (moves < 3) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    return [
      if (v('missedWins') > 0)
        const CoachTip(
          'Look for your win first',
          'You had a four waiting and played somewhere else. Before every drop, check your own lines first.',
        ),
      if (v('missedBlocks') > 0)
        const CoachTip(
          'Block their three',
          'They had a four waiting and it wasn\'t blocked. Before every drop, check each of their lines of '
              'three with a free space.',
        ),
      if (v('gifts') > 0)
        const CoachTip(
          'Don\'t build their step',
          'You dropped a disc right under the space they needed, so they could drop straight in. If they win '
              'on the space above, play somewhere else.',
        ),
      if (moves >= games * 6 && v('centre') < moves * 0.15)
        const CoachTip(
          'Take the middle',
          'The middle column is part of more fours than any other. Start there, and keep discs in the middle '
              'three columns.',
        ),
      if (v('doubles') == 0 && !won)
        const CoachTip(
          'Make two threats at once',
          'One threat gets blocked. Line up so one drop leaves two fours waiting: they can only block one. '
              'Going first, threats on rows 1, 3 and 5 (from the bottom) are strongest; going second, rows 2, '
              '4 and 6.',
        ),
      if (v('doubles') > 0)
        const CoachTip(
          'Double threat',
          'You left two fours waiting at once. That\'s how games are won.',
          good: true,
        ),
      if (v('blocks') >= 2 && v('missedBlocks') == 0)
        const CoachTip('Sharp eyes', 'You blocked every four they set up.', good: true),
      if (won && games == 1 && v('doubles') == 0)
        const CoachTip('Four in a row', 'You lined them up: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'wins',
      'Wins you missed',
      of: ['missedWins'],
      per: ['games'],
      high: 0,
      top: 3,
      percent: false,
      weight: 2,
      tooHigh: Fix(
        'Look for your win first',
        'Before every drop, look for a three of yours with an open end.',
      ),
    ),
    Measure(
      'blocks',
      'Their fours you blocked',
      of: ['blocks'],
      per: ['blocks', 'missedBlocks'],
      low: 1,
      weight: 1.5,
      tooLow: Fix('Block their three', 'Before every drop, look for a three of theirs, slants too.'),
    ),
    Measure(
      'gifts',
      'Spaces you gave away',
      of: ['gifts'],
      per: ['games'],
      high: 0,
      top: 3,
      percent: false,
      weight: 1.2,
      tooHigh: Fix('Don\'t build their step', 'Before you drop, ask what lands on top of your disc.'),
    ),
    Measure(
      'middle',
      'Discs in the middle',
      of: ['centre'],
      per: ['moves'],
      low: 0.15,
      least: 6,
      weight: 0.8,
      tooLow: Fix('Take the middle', 'Play the middle column for your first two discs.'),
    ),
    Measure(
      'forks',
      'Double threats made',
      of: ['doubles'],
      per: ['games'],
      low: 1,
      top: 3,
      percent: false,
      weight: 0.3,
      tooLow: Fix('Make two threats at once', 'Build two threes that share a disc, then drop it.'),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.total('Block 2 fours', 'blocks', 2),
      Tasks.total('Have a four waiting to be dropped, 3 times', 'threats', 3),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Play the middle column 10 times', 'centre', 10),
      Tasks.games(
        'Win with every four of theirs blocked',
        (g, t) => g.youWon && (t['missedBlocks'] ?? 0) == 0,
      ),
    ],
    [
      Tasks.win('Win 3 games', 3),
      Tasks.total('Win with a diagonal four', 'diagonal', 1),
      Tasks.total('Block 8 fours', 'blocks', 8),
    ],
    [
      Tasks.winAt('Win against Normal bots or better', 1, 1),
      Tasks.total('Win 2 games with four across', 'across', 2),
      Tasks.games(
        'Win 2 games without giving away a space',
        (g, t) => g.youWon && (t['gifts'] ?? 0) == 0,
        n: 2,
      ),
    ],
    [
      Tasks.winAt('Win 4 games against Normal bots or better', 1, 4),
      Tasks.total('Leave two fours waiting at once', 'doubles', 1),
      Tasks.games(
        'Win in 12 of your own moves or fewer',
        (g, t) => g.youWon && (t['four'] ?? 0) > 0 && (t['moves'] ?? 99) <= 12,
      ),
    ],
    [
      Tasks.winsInARow('Win 3 games in a row', 3),
      Tasks.games('Win 2 games going second', (g, t) => g.youWon && (t['first'] ?? 0) == 0, n: 2),
      Tasks.games(
        'Beat Normal bots or better with a diagonal four, twice',
        (g, t) => Tasks.beat(g, 1) && (t['diagonal'] ?? 0) > 0,
        n: 2,
      ),
    ],
    [
      Tasks.winAt('Win against Hard bots or better', 2, 1),
      Tasks.games(
        'Block 4 fours or more in a game you don\'t lose',
        (g, t) => (g.youWon || g.drawn) && (t['blocks'] ?? 0) >= 4,
      ),
      Tasks.games(
        'Win in 9 of your own moves or fewer',
        (g, t) => g.youWon && (t['four'] ?? 0) > 0 && (t['moves'] ?? 99) <= 9,
      ),
    ],
    [
      Tasks.winAt('Win 4 games against Hard bots or better', 2, 4),
      Tasks.games(
        'Beat Hard bots with two fours waiting at once',
        (g, t) => Tasks.beat(g, 2) && (t['doubles'] ?? 0) > 0,
      ),
      Tasks.games('Beat Hard bots going second', (g, t) => Tasks.beat(g, 2) && (t['first'] ?? 0) == 0),
    ],
    [
      Tasks.winsInARow('Win 3 in a row against Hard bots or better', 3, level: 2),
      Tasks.games(
        'Beat Hard bots 5 times without giving away a space',
        (g, t) => Tasks.beat(g, 2) && (t['gifts'] ?? 0) == 0,
        n: 5,
      ),
      Tasks.games(
        'Beat Hard bots in 9 of your own moves or fewer',
        (g, t) => Tasks.beat(g, 2) && (t['four'] ?? 0) > 0 && (t['moves'] ?? 99) <= 9,
      ),
    ],
    [
      Tasks.winsInARow('Win 4 in a row against Hard bots or better', 4, level: 2),
      Tasks.games(
        'Beat Hard bots 5 times going second',
        (g, t) => Tasks.beat(g, 2) && (t['first'] ?? 0) == 0,
        n: 5,
      ),
      Tasks.games(
        'Beat Hard bots twice with two fours waiting at once',
        (g, t) => Tasks.beat(g, 2) && (t['doubles'] ?? 0) > 0,
        n: 2,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.slant',
      'On the slant',
      'Win Four in a Row with a diagonal four.',
      50,
      (g, _) => g.youWon && (g.you!.traits['diagonal'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.fork',
      'Fork',
      'Win after leaving two fours waiting at once.',
      100,
      (g, _) => g.youWon && (g.you!.traits['doubles'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.quick',
      'Quick four',
      'Win Four in a Row in 8 of your own moves or fewer.',
      75,
      (g, _) => g.youWon && (g.you!.traits['four'] ?? 0) > 0 && (g.you!.traits['moves'] ?? 99) <= 8,
    ),
  ];
}
