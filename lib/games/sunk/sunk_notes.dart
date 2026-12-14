import 'package:duel_engine/sunk/sunk.dart';

import '../../core/recap/recap.dart';

/// What each diver did in a game of Sunk, from the event log (all public:
/// bags are on the table): draws (and deep ones, with 4+ treasures in the
/// bag and no Spare Air), dives ended surfacing or sunk, points banked and
/// lost, early surfacing (2 or fewer treasures), runs and full hauls, big
/// banks (40+), Spare Air used, Boo!s, Hooks, Cut Lines and Maps (taken or
/// passed), and being hooked or cut.
List<Traits> sunkTraits(SunkGame g, {List<SunkEvent> before = const []}) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  final bag = List.filled(n, 0);
  final air = List.filled(n, 0);
  for (final e in [...before, ...g.events]) {
    switch (e) {
      case SunkDrew(:final player, :final card, :final forced):
        if (forced) {
          add(player, 'scared');
        } else {
          add(player, 'draws');
          if (bag[player] >= 4 && air[player] == 0) add(player, 'deep');
        }
        if (card.isTreasure) {
          bag[player]++;
        } else if (card.kind == SunkKind.air) {
          air[player]++;
        } else if (!forced) {
          add(player, switch (card.kind) {
            SunkKind.boo => 'boos',
            SunkKind.hook => 'hooks',
            SunkKind.cut => 'cuts',
            _ => 'maps',
          });
        }
      case SunkSaved(:final player):
        bag[player]--;
        air[player]--;
        add(player, 'saved');
      case SunkBusted(:final player, :final lost):
        bag[player] = 0;
        add(player, 'busts');
        add(player, 'lost', lost);
        if (lost >= 20) add(player, 'bigBusts');
      case SunkSurfaced(:final player, :final points, :final run, :final haul):
        if (!haul && bag[player] <= 2) add(player, 'early');
        bag[player] = 0;
        add(player, 'surfaced');
        add(player, 'banked', points);
        if (run) add(player, 'runs');
        if (haul) add(player, 'hauls');
        if (points >= 40) add(player, 'bigBanks');
      case SunkHooked(:final player, :final from, :final card):
        if (card != null) {
          bag[player]++;
          bag[from]--;
          add(from, 'hooked');
        }
      case SunkCut(:final target, :final card):
        if (card != null) {
          bag[target]--;
          add(target, 'cutOn');
        }
      case SunkPeeked(:final player, :final took):
        add(player, took ? 'mapTook' : 'mapPassed');
      case SunkBoo() || SunkRoundOver():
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
      if (v('runs') >= games * 2) 'Collects runs',
      if (v('hooks') + v('cuts') >= games * 2) 'Loves a Hook or a Cut',
      if (v('mapPassed') >= 2 && v('mapPassed') >= v('mapTook')) 'Reads the Map well',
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
          'Bank when the risk passes the haul',
          'Every treasure in your bag is a number that can sink you. With four or more, a quarter to a third '
              'of draws sink you: unless you\'ve Spare Air, a full bag is worth taking up.',
        ),
      if (v('bigBusts') > 0)
        const CoachTip(
          'Don\'t gamble a big bag',
          'You lost 20 or more in one dive. The bigger the bag, the more one bad card costs: surface and keep it.',
        ),
      if (v('early') >= dives * 0.5 && v('busts') <= dives * 0.2)
        const CoachTip(
          'Dive a little deeper',
          'You often came up with one or two treasures. With so few in your bag, a sinking card is rare: '
              'another draw or two is usually worth it.',
        ),
      if (dives >= games * 3)
        const CoachTip(
          'Count the sea',
          'The sea is only reshuffled when it runs dry, so what\'s gone stays gone. Once most of a number is '
              'out, holding it is safe.',
        ),
      if (v('mapTook') > 0 && v('mapPassed') == 0 && v('maps') >= 2)
        const CoachTip(
          'Pass on a bad Map',
          'A Map shows the next card first. If it\'s a number you hold, pass: it stays on top for the next diver.',
        ),
      if (v('hauls') > 0)
        const CoachTip('Full haul', 'Six different treasures: a big bonus. Well dived.', good: true),
      if (v('saved') > 0 && v('busts') == 0)
        const CoachTip('Never sunk', 'Spare Air saved you and you never lost a bag.', good: true),
      if (won && games == 1) const CoachTip('Treasure hunter', 'You brought up the most: a win.', good: true),
    ];
  }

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
