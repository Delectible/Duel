import 'dart:math';

import 'package:duel_engine/crazy_eights/crazy_eights.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Crazy Eights, from the event log:
/// turns, cards played, eights (and eights thrown with a big hand still
/// held), draws, suit changes, cards left at the end. Also cards played
/// in a row without drawing ('playRun'), eights after which the next
/// player had to draw ('eightHits') and, for the winner, the fewest cards
/// anyone else was left with ('leftThem').
List<Traits> eightsTraits(CrazyEights g) {
  final n = g.hands.length;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k) => t[p][k] = (t[p][k] ?? 0) + 1;
  final size = [for (var p = 0; p < n; p++) n == 2 ? 7 : 5];
  final run = List.filled(n, 0);
  int? eightBy;
  for (final e in g.events) {
    switch (e) {
      case Played(:final player, :final card, :final chose):
        add(player, 'turns');
        add(player, 'played');
        size[player]--;
        run[player]++;
        t[player]['playRun'] = max(t[player]['playRun'] ?? 0, run[player]);
        eightBy = card.rank == 8 ? player : null;
        if (card.rank == 8) {
          add(player, 'eights');
          if (size[player] >= 4) add(player, 'earlyEights');
          if (size[player] <= 1) add(player, 'lateEights');
          if (size[player] == 0) add(player, 'eightOut');
          if (chose != null && chose != card.suit) add(player, 'switches');
        }
      case Drew(:final player):
        add(player, 'draws');
        run[player] = 0;
        if (eightBy != null && eightBy != player) add(eightBy, 'eightHits');
        eightBy = null;
        size[player]++;
      case Passed(:final player):
        add(player, 'turns');
      case Reshuffled() || Won():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['left'] = g.hands[p].length;
    t[p]['games'] = 1;
    if (g.winner == p) {
      t[p]['wins'] = 1;
      t[p]['leftThem'] = [
        for (var q = 0; q < n; q++)
          if (q != p) g.hands[q].length,
      ].reduce(min);
    }
  }
  return t;
}

class EightsNotes extends GameNotes {
  const EightsNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final turns = t['turns'] ?? 0;
    if (turns < 3) return const [];
    final eights = t['eights'] ?? 0, early = t['earlyEights'] ?? 0, late = t['lateEights'] ?? 0;
    final draws = t['draws'] ?? 0, games = t['games'] ?? 1;
    return [
      if (eights > 0 && early * 2 >= eights && early >= games) 'Throws eights early',
      if (eights > 0 && late * 2 >= eights && late >= games) 'Saves eights for the finish',
      if (draws > turns * 0.45) 'Draws a lot',
      if (draws < turns * 0.15 && turns >= 6) 'Rarely has to draw',
      if ((t['switches'] ?? 0) >= games * 2) 'Loves switching the suit',
      if (games >= 3 && (t['wins'] ?? 0) * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final turns = t['turns'] ?? 0;
    if (turns < 3) return const [];
    final early = t['earlyEights'] ?? 0, late = t['lateEights'] ?? 0;
    final draws = t['draws'] ?? 0, games = t['games'] ?? 1;
    return [
      if (early > 0)
        const CoachTip(
          'Save your eights',
          'You threw an eight with four or more cards still in hand. An eight fits anything: kept back, '
              'it gets you out when nothing else fits, often as your last card.',
        ),
      if (late > 0)
        const CoachTip(
          'Eight for the finish',
          'You kept an eight for the end. That\'s how it\'s done.',
          good: true,
        ),
      if (draws > turns * 0.4)
        const CoachTip(
          'Play to your long suit',
          'You drew a lot. When you name a suit with an eight, name the one you hold most of; when you match '
              'by number, switch to the suit you\'re long in, so the next turns fit.',
        ),
      if ((t['switches'] ?? 0) == 0 && (t['eights'] ?? 0) > 0)
        const CoachTip(
          'Change the suit',
          'You named the same suit as your eight. Naming a suit the others are short of makes them draw.',
        ),
      if (won && games == 1) const CoachTip('Hand emptied', 'Out first: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'draws',
      'Turns you had to draw',
      of: ['draws'],
      per: ['turns'],
      high: 0.35,
      least: 5,
      tooHigh: Fix(
        'Play to your long suit',
        'Before you name a suit or switch to one, count your hand and pick the suit you hold most of.',
      ),
    ),
    Measure(
      'early',
      'Eights played too early',
      of: ['earlyEights'],
      per: ['eights'],
      high: 0.25,
      tooHigh: Fix('Save your eights', 'Keep your first eight until you have three cards or fewer.'),
    ),
    Measure(
      'suit',
      'Eights that changed the suit',
      of: ['switches'],
      per: ['eights'],
      low: 0.5,
      weight: 0.4,
      tooLow: Fix('Change the suit', 'When you play an eight, name a suit the next player just drew on.'),
    ),
    Measure(
      'left',
      'Cards left at the end',
      of: ['left'],
      per: ['games'],
      high: 3,
      top: 10,
      percent: false,
      weight: 0.4,
      tooHigh: Fix(
        'Get the count down',
        'When two cards fit, play the one that leaves you another of its suit or number for next turn.',
      ),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Play an eight', 'eights', 1),
      Tasks.inOne('Play three cards in a row without drawing', 'playRun', 3),
    ],
    [
      Tasks.win('Win 2 games', 2),
      Tasks.total('Change the suit with an eight, 3 times', 'switches', 3),
      Tasks.games('Finish 3 games with 2 cards or fewer', (g, t) => (t['left'] ?? 0) <= 2, n: 3),
    ],
    [
      Tasks.winAt('Win 2 games against Normal bots or better', 1, 2),
      Tasks.total('Name a suit the next player has to draw for', 'eightHits', 1),
      Tasks.inOne('Play four cards in a row without drawing, twice', 'playRun', 4, times: 2),
    ],
    [
      Tasks.winAt('Win 4 games against Normal bots or better', 1, 4),
      Tasks.total('Play an eight with one card left or none after it', 'lateEights', 1),
      Tasks.games('Win a game drawing one card at most', (g, t) => g.youWon && (t['draws'] ?? 0) <= 1),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Normal bots or better', 2, level: 1),
      Tasks.inOne('Play five cards in a row without drawing, twice', 'playRun', 5, times: 2),
      Tasks.total('Name a suit the next player has to draw for, 3 times', 'eightHits', 3),
    ],
    [
      Tasks.winAt('Win 4 games against Hard bots or better', 2, 4),
      Tasks.games('Win a game without drawing a card', (g, t) => g.youWon && (t['draws'] ?? 0) == 0),
      Tasks.games(
        'Win with 2 cards or more left in every other hand, twice',
        (g, t) => g.youWon && (t['leftThem'] ?? 0) >= 2,
        n: 2,
      ),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Hard bots or better', 2, level: 2),
      Tasks.total('Play an eight with one card left or none after it, 3 times', 'lateEights', 3),
      Tasks.games(
        'Win 2 games against three Hard bots or better',
        (g, t) => g.size >= 4 && Tasks.beat(g, 2),
        n: 2,
      ),
    ],
    [
      Tasks.winAt('Win 5 games against Hard bots or better', 2, 5),
      Tasks.games(
        'Win by playing an eight as your last card',
        (g, t) => g.youWon && (t['eightOut'] ?? 0) > 0,
      ),
      Tasks.games(
        'Win a game against three or more without drawing a card',
        (g, t) => g.size >= 4 && g.youWon && (t['draws'] ?? 0) == 0,
      ),
    ],
    [
      Tasks.games(
        'Win 6 games against three Hard bots or better',
        (g, t) => g.size >= 4 && Tasks.beat(g, 2),
        n: 6,
      ),
      Tasks.games(
        'Win with 3 cards or more left in every other hand',
        (g, t) => g.youWon && (t['leftThem'] ?? 0) >= 3,
      ),
      Tasks.total('Name a suit the next player has to draw for, 4 times', 'eightHits', 4),
    ],
    [
      Tasks.winsInARow('Win three games in a row against Hard bots or better', 3, level: 2),
      Tasks.games(
        'Beat three Hard bots or better without drawing, twice',
        (g, t) => g.size >= 4 && Tasks.beat(g, 2) && (t['draws'] ?? 0) == 0,
        n: 2,
      ),
      MasteryTask.inARow(
        'Beat three Hard bots or better, two games in a row',
        (g, _) => g.size >= 4 && Tasks.beat(g, 2) ? 1 : 0,
        need: 2,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.noDraw',
      'Clean sweep',
      'Win a game of Crazy Eights without drawing a card.',
      100,
      (g, _) => g.youWon && (g.you!.traits['draws'] ?? 0) == 0,
    ),
    GameFeat(
      '$gameId.lastEight',
      'Saved the best',
      'Win by playing an eight as your last card.',
      75,
      (g, _) => g.youWon && (g.you!.traits['eightOut'] ?? 0) > 0,
    ),
  ];
}
