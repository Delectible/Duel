import 'dart:math';

import 'package:duel_engine/blitz/blitz.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Blitz, from the event log (all of it
/// public): strikes (and Aces' blind hits), scouts, fortifies, pairs,
/// Blitzes, cards thrown away, cards lost to strikes and Blitzes, wars won
/// and lost, castles knocked out, and whether their hits went at the
/// biggest castle. Also the smallest their castle got ('low') and castles
/// knocked down by a Blitz of three cards or more ('bigBlitz').
List<Traits> blitzTraits(Blitz g) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  final size = List.filled(n, g.castleSize);
  final out = <int>{};
  final low = List.filled(n, g.castleSize);
  // The hit that might knock a castle out: (who, target, a Blitz).
  (int, int, bool)? lastHit;

  // A hit on [target] by [p]: at the biggest castle, or a smaller one when
  // there was a choice.
  void aim(int p, int target) {
    final others = [
      for (var q = 0; q < n; q++)
        if (q != p && !out.contains(q)) size[q],
    ];
    if (others.length < 2 || others.every((s) => s == others.first)) return;
    add(p, size[target] >= others.reduce(max) ? 'atLeader' : 'offLeader');
  }

  for (final e in g.events) {
    switch (e) {
      case TurnStarted(:final player):
        add(player, 'turns');
        lastHit = null;
      case Struck(:final player, :final card, :final target, :final blind):
        aim(player, target);
        add(player, 'strikes');
        if (blind) add(player, 'blind');
        if (!blind && card.rank == 14) add(player, 'aceUp');
        add(target, 'hits');
        size[target]--;
        low[target] = min(low[target], size[target]);
        lastHit = (player, target, false);
      case Scouted(:final player):
        add(player, 'scouts');
      case Fortified(:final player, :final added):
        add(player, 'fortifies');
        if (size[player] <= 3) add(player, 'lowFortify');
        size[player] += added - 1;
      case Paired(:final player):
        add(player, 'pairs');
      case Blitzed(:final player, :final target, :final knocked):
        aim(player, target);
        add(player, 'blitzes');
        add(player, 'knocked', knocked);
        if (knocked >= 3) add(player, 'bigBlitz');
        add(target, 'blitzed');
        size[target] -= knocked;
        low[target] = min(low[target], size[target]);
        lastHit = (player, target, true);
      case War(:final rank, :final fighters, :final losers, :final before):
        for (final p in fighters) {
          if (losers.contains(p)) {
            add(p, 'warsLost');
          } else {
            add(p, 'warsWon');
          }
        }
        if (before.length == n) {
          for (var p = 0; p < n; p++) {
            size[p] = before[p].length;
            if (losers.contains(p)) {
              final lost = before[p].where((c) => c.faceUp && c.card.rank == rank).length;
              size[p] -= min(lost, before[p].length - 1);
              low[p] = min(low[p], size[p]);
            }
          }
        }
      case Discarded(:final player):
        add(player, 'discards');
      case Passed(:final player):
        add(player, 'passes');
      case Out(:final player):
        out.add(player);
        size[player] = 0;
        t[player]['out'] = 1;
        final hit = lastHit;
        if (hit != null && hit.$2 == player) {
          add(hit.$1, 'knockouts');
          if (hit.$3) add(hit.$1, 'blitzKO');
        }
      case Drew() || Flipped() || Reshuffled() || Won():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['castle'] = g.castles[p].length;
    t[p]['games'] = 1;
    t[p]['low'] = low[p];
    if (g.winner == p) t[p]['wins'] = 1;
  }
  return t;
}

class BlitzNotes extends GameNotes {
  const BlitzNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final turns = t['turns'] ?? 0;
    if (turns < 4) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    final at = v('atLeader'), off = v('offLeader');
    return [
      if (v('blitzes') >= games * 2) 'Lands Blitzes',
      if (v('strikes') >= turns * 0.9) 'Strikes at every chance',
      if (v('strikes') <= turns * 0.35) 'Slow to strike',
      if (v('scouts') >= turns * 0.3) 'Scouts a lot',
      if (v('fortifies') >= turns * 0.25) 'Builds the castle up',
      if (at >= 3 && at >= off * 2) 'Goes after the leader',
      if (off >= 3 && off > at * 2) 'Picks on small castles',
      if (v('blind') >= games * 2) 'Hits face-down cards with Aces',
      if (v('discards') >= turns * 0.3) 'Often stuck for a move',
      if (games >= 3 && v('wins') * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final turns = t['turns'] ?? 0;
    if (turns < 4) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    return [
      if (v('offLeader') > v('atLeader') && v('offLeader') >= 2)
        const CoachTip(
          'Hit the leader',
          'Most of your hits went at a smaller castle. That helps the biggest castle win: aim at whoever has '
              'the most cards left.',
        ),
      if (v('scouts') > v('strikes') && v('scouts') >= 3)
        const CoachTip(
          'Strike more, scout less',
          'A scout spends a card just to turn one up, and anyone can hit it next. Strike when you can; scout '
              'only the castle you mean to hit.',
        ),
      if (v('aceUp') > 0 && v('blind') == 0)
        const CoachTip(
          'Aces for face-down cards',
          'Only an Ace can hit a face-down card. Use a matching value on a face-up card and keep your Aces '
              'for blind hits.',
        ),
      if (v('out') > 0 && v('fortifies') == 0)
        const CoachTip(
          'Fortify when you\'re low',
          'Matching your own face-up card swaps one card for two. With three or fewer left, a fortify can '
              'keep you in the game.',
        ),
      if (v('blitzes') == 0 && turns >= games * 8)
        const CoachTip(
          'Save up for a Blitz',
          'Five cards of one colour knock down every face-up card in a castle, then you draw five and go '
              'again. When your hand leans one colour, keep it that way.',
        ),
      if (v('discards') >= 3 && v('pairs') == 0)
        const CoachTip(
          'Pair up to dig',
          'You threw cards away with nothing to hit. A pair in your hand swaps for two new cards, and you '
              'still get your move.',
        ),
      if (v('blitzes') > 0)
        const CoachTip('BLITZ!', 'You landed a Blitz: a whole castle\'s front down in one go.', good: true),
      if (v('knockouts') > 0 && players > 2)
        const CoachTip(
          'Finisher',
          'You knocked a castle out. Fewer castles, fewer hits on yours.',
          good: true,
        ),
      if (won && games == 1 && v('blitzes') == 0)
        const CoachTip('Last castle standing', 'Yours was the one left: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'leader',
      'Hits at the biggest castle',
      of: ['atLeader'],
      per: ['atLeader', 'offLeader'],
      low: 0.5,
      least: 2,
      tooLow: Fix(
        'Hit the leader',
        'Before you strike, count the castles and pick the biggest one you can hit.',
      ),
    ),
    Measure(
      'strikes',
      'Turns you struck',
      of: ['strikes'],
      per: ['turns'],
      low: 0.4,
      least: 4,
      tooLow: Fix(
        'Strike more, scout less',
        'If any card in your hand can hit, strike before anything else.',
      ),
    ),
    Measure(
      'scouts',
      'Turns spent scouting',
      of: ['scouts'],
      per: ['turns'],
      high: 0.3,
      least: 4,
      weight: 0.8,
      tooHigh: Fix('Strike more, scout less', 'Scout only when you can hit what you turn up next turn.'),
    ),
    Measure(
      'stuck',
      'Turns with no move',
      of: ['discards'],
      per: ['turns'],
      high: 0.25,
      least: 4,
      weight: 0.8,
      tooHigh: Fix('Pair up to dig', 'Look for a pair first: it swaps for two new cards and costs nothing.'),
    ),
    Measure(
      'blitzes',
      'Blitzes a game',
      of: ['blitzes'],
      per: ['games'],
      low: 1,
      top: 3,
      percent: false,
      weight: 0.3,
      tooLow: Fix('Save up for a Blitz', 'Once you hold three of one colour, stop spending that colour.'),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.total('Strike 5 castle cards', 'strikes', 5),
      Tasks.total('Fortify your castle', 'fortifies', 1),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Land a Blitz', 'blitzes', 1),
      Tasks.total('Knock a castle out', 'knockouts', 1),
    ],
    [
      Tasks.win('Win 2 games', 2),
      Tasks.total('Swap a pair for two new cards, 8 times', 'pairs', 8),
      Tasks.inOne('Fortify twice in one game', 'fortifies', 2),
    ],
    [
      Tasks.winAt('Win 2 games against Normal bots or better', 1, 2),
      Tasks.inOne('Hit the biggest castle 4 times in one game', 'atLeader', 4),
      Tasks.total('Land 4 Blitzes', 'blitzes', 4),
    ],
    [
      Tasks.winAt('Win 4 games against Normal bots or better', 1, 4),
      Tasks.inOne('Land two Blitzes in one game', 'blitzes', 2),
      Tasks.games(
        'Win a game with 2 castle cards or more left',
        (g, t) => g.youWon && (t['castle'] ?? 0) >= 2,
      ),
    ],
    [
      Tasks.winAt('Win 3 games against Hard bots or better', 2, 3),
      Tasks.total('Knock a castle out with a Blitz', 'blitzKO', 1),
      Tasks.inOne('Knock two castles out in one game', 'knockouts', 2, times: 2),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Normal bots or better', 2, level: 1),
      Tasks.games(
        'Win 2 games after being down to your last castle card',
        (g, t) => g.youWon && (t['low'] ?? 0) == 1,
        n: 2,
      ),
      Tasks.total('Knock three cards down with one Blitz', 'bigBlitz', 1),
    ],
    [
      Tasks.winAt('Win 7 games against Hard bots or better', 2, 7),
      Tasks.games('Win 3 games against three or more', (g, t) => g.size >= 4 && g.youWon, n: 3),
      Tasks.total('Knock a castle out with a Blitz, 3 times', 'blitzKO', 3),
    ],
    [
      Tasks.winsInARow('Win three games in a row against Hard bots or better', 3, level: 2),
      Tasks.inOne('Land three Blitzes in one game', 'blitzes', 3),
      Tasks.games(
        'Beat Hard bots or better with 3 castle cards or more left',
        (g, t) => Tasks.beat(g, 2) && (t['castle'] ?? 0) >= 3,
      ),
    ],
    [
      MasteryTask.inARow(
        'Beat three Hard bots or better, two games in a row',
        (g, _) => g.size >= 4 && Tasks.beat(g, 2) ? 1 : 0,
        need: 2,
      ),
      Tasks.games(
        'Knock out every other castle yourself, against three or more',
        (g, t) => g.size >= 4 && (t['knockouts'] ?? 0) >= g.size - 1,
      ),
      Tasks.games(
        'Beat Hard bots or better with 4 castle cards or more left',
        (g, t) => Tasks.beat(g, 2) && (t['castle'] ?? 0) >= 4,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.lightning',
      'Lightning',
      'Knock a castle out with a Blitz.',
      75,
      (g, _) => (g.you!.traits['blitzKO'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.double',
      'Double Blitz',
      'Land two Blitzes in one game.',
      100,
      (g, _) => (g.you!.traits['blitzes'] ?? 0) >= 2,
    ),
    GameFeat(
      '$gameId.untouched',
      'Untouched',
      'Win a game of Blitz without losing a card to a strike or a Blitz.',
      150,
      (g, _) => g.youWon && (g.you!.traits['hits'] ?? 0) == 0 && (g.you!.traits['blitzed'] ?? 0) == 0,
    ),
  ];
}
