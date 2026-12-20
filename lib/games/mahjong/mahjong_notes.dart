import 'dart:math';

import 'package:duel_engine/mahjong/mahjong.dart';

import '../../core/recap/recap.dart';

/// What everyone did in a game of Mahjong, from its events: hands won (and
/// how), tiles thrown into someone's win, calls, the biggest hand.
List<Traits> mahjongTraits(Mahjong g) {
  final t = [for (var p = 0; p < 4; p++) <String, int>{}];
  void add(int p, String k, [int n = 1]) => t[p][k] = (t[p][k] ?? 0) + n;
  for (final e in g.events) {
    switch (e) {
      case Claimed(:final meld):
        add(e.player, switch (meld.kind) {
          MeldKind.chow => 'chows',
          MeldKind.pung => 'pungs',
          MeldKind.kong => 'kongs',
        });
      case Konged():
        add(e.player, 'kongs');
      case Flowered():
        add(e.player, 'flowers');
      case Discarded():
        add(e.player, 'discards');
      case Won(:final result):
        final p = e.player;
        add(p, 'wins');
        if (result.selfDrawn) add(p, 'selfDrawn');
        if (result.melds.every((m) => m.concealed)) add(p, 'closedWins');
        if (result.fan >= 3) add(p, 'bigHands');
        t[p]['bestFan'] = max(t[p]['bestFan'] ?? 0, result.fan);
        final from = result.from;
        if (from != null) add(from, 'dealtIn');
      case HandDealt() || Drew() || WallEmpty():
        break;
    }
  }
  final hands = g.results.length;
  return [
    for (var p = 0; p < 4; p++)
      {...t[p], 'games': 1, 'hands': hands, if (g.leaders.length == 1 && g.leaders.single == p) 'won': 1},
  ];
}

class MahjongNotes extends GameNotes {
  const MahjongNotes();

  @override
  Set<String> get highs => const {'bestFan'};

  @override
  List<String> notes(Traits t, {required int players}) {
    final hands = t['hands'] ?? 0;
    if (hands < 1) return const [];
    final calls = (t['pungs'] ?? 0) + (t['chows'] ?? 0) + (t['kongs'] ?? 0);
    final wins = t['wins'] ?? 0;
    return [
      if (wins * 2 >= hands && wins >= 2) 'Wins a lot of hands',
      if ((t['dealtIn'] ?? 0) * 3 >= hands && (t['dealtIn'] ?? 0) >= 2) 'Throws winning tiles',
      if (calls >= hands * 2) 'Calls everything',
      if (calls == 0 && hands >= 2) 'Keeps a closed hand',
      if ((t['bigHands'] ?? 0) >= 1) 'Goes for big hands',
      if ((t['selfDrawn'] ?? 0) >= 2) 'Draws their own wins',
      if ((t['chows'] ?? 0) >= hands * 2) 'Loves a chow',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final hands = t['hands'] ?? 0;
    if (hands == 0) return const [];
    final dealtIn = t['dealtIn'] ?? 0;
    final calls = (t['pungs'] ?? 0) + (t['chows'] ?? 0);
    final wins = t['wins'] ?? 0;
    return [
      if (dealtIn > 0)
        CoachTip(
          'Watch what others need',
          'You threw the winning tile ${dealtIn == 1 ? 'once' : '$dealtIn times'}, and paid for the whole table. '
              'Late in a hand, when someone has called two or three sets, throw tiles that are already out on the '
              'table: fewer are left for them to wait on.',
        ),
      if (wins == 0 && calls == 0)
        const CoachTip(
          'Call to get there',
          'You didn\'t call a single pung or chow. Claiming a discard finishes a set at once: when it brings your '
              'hand closer, call it.',
        ),
      if (calls >= hands * 3)
        const CoachTip(
          'Not every call helps',
          'Every call shows your hand and loses Concealed Hand (1 fan). Call when it brings you closer to winning, '
              'not just because you can.',
        ),
      const CoachTip(
        'Throw the loners',
        'Lone winds and dragons nobody can chow with, and ones and nines, are the first to go. Keep tiles that sit '
            'next to each other: 4 and 5 wait on a 3 or a 6.',
      ),
      if ((t['bigHands'] ?? 0) > 0)
        const CoachTip('Big hand', 'You won a hand worth 3 fan or more: flushes and pungs pay.', good: true),
      if (wins > 0 && dealtIn == 0)
        const CoachTip('Safe hands', 'You won hands and never threw anyone their winner.', good: true),
      if (won) const CoachTip('Top of the table', 'The most points after the last hand: a win.', good: true),
    ];
  }

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.flush',
      'Big hand',
      'Win a Mahjong hand worth 3 fan or more.',
      75,
      (g, _) => (g.you!.traits['bigHands'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.limit',
      'Limit hand',
      'Win a Mahjong hand worth the limit (10 fan).',
      200,
      (g, _) => (g.you!.traits['bestFan'] ?? 0) >= limitFan,
    ),
    GameFeat(
      '$gameId.clean',
      'Never fed',
      'Win a four-hand game of Mahjong without throwing anyone a winning tile.',
      100,
      (g, _) => g.youWon && (g.you!.traits['hands'] ?? 0) >= 4 && (g.you!.traits['dealtIn'] ?? 0) == 0,
    ),
  ];
}
