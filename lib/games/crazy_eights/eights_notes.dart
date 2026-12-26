import 'package:duel_engine/crazy_eights/crazy_eights.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Crazy Eights, from the event log:
/// turns, cards played, eights (and eights thrown with a big hand still
/// held), draws, suit changes, cards left at the end.
List<Traits> eightsTraits(CrazyEights g) {
  final n = g.hands.length;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k) => t[p][k] = (t[p][k] ?? 0) + 1;
  final size = [for (var p = 0; p < n; p++) n == 2 ? 7 : 5];
  for (final e in g.events) {
    switch (e) {
      case Played(:final player, :final card, :final chose):
        add(player, 'turns');
        add(player, 'played');
        size[player]--;
        if (card.rank == 8) {
          add(player, 'eights');
          if (size[player] >= 4) add(player, 'earlyEights');
          if (size[player] <= 1) add(player, 'lateEights');
          if (size[player] == 0) add(player, 'eightOut');
          if (chose != null && chose != card.suit) add(player, 'switches');
        }
      case Drew(:final player):
        add(player, 'draws');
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
    if (g.winner == p) t[p]['wins'] = 1;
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
