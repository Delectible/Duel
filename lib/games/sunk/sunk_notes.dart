import 'package:duel_engine/sunk/sunk.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/recap.dart';

/// What each diver did in a game of Sunk, from the event log (all public:
/// bags and the drift are face up): cards turned up (and deep ones, with 4+
/// treasures in the bag and no Spare Air), choices between two, dives
/// ended surfacing or sunk, points banked and lost, early surfacing (2 or
/// fewer treasures), full hauls, big banks (40+), Spare Air used, Captain
/// Boos turned up, frights suffered.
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
    if (g.isOver && tops == 1 && g.scores[p] == top) t[p]['wins'] = 1;
  }
  return t;
}

class SunkNotes extends GameNotes {
  const SunkNotes();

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
