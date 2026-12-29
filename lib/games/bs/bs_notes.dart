import 'package:duel_engine/bs/bs.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of BS, from what the table saw: 'plays'
/// (and 'cards' put down, 'bigPlays' of three or four), Ghost 'feeds',
/// 'answers' (others' plays they could call), 'calls' ('callsRight' /
/// 'callsWrong'), lies 'caught' (and 'bigCaught' on a pile of 8 or
/// more), pile 'pickups' and cards 'picked'. [told] is each seat's plays
/// with a lie (the end-of-game stats show everyone's), giving 'lies' and
/// 'escapes'. [proven]: plays you could prove were lies from your own
/// hand (more claimed than you left out there); called or not, they
/// give your 'proven' and 'provenCalled'. Also a last play stopped by a
/// right call ('stopped'), a right call on a pile of 8 or more ('bigCalls'),
/// lies let go on one that size ('bigEscapes'), and the most cards picked
/// up at once ('worst').
List<Traits> bsTraits(BsGame g, {List<int>? told, Set<BsPlay> proven = const {}}) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  // Everyone's cards, counted along.
  final cards = List.filled(n, bsHandSize(n));
  var pileSize = 0;
  for (final e in g.events) {
    switch (e) {
      case BsPlayed(:final play):
        cards[play.player] -= play.count;
        add(play.player, 'plays');
        add(play.player, 'cards', play.count);
        if (play.count >= 3) add(play.player, 'bigPlays');
      case BsFed(:final player):
        cards[player]--;
        add(player, 'feeds');
      case BsResolved(:final play, :final callers, :final lied, :final taker, :final pile):
        for (var p = 0; p < n; p++) {
          if (p != play.player) add(p, 'answers');
        }
        if (proven.contains(play)) {
          add(0, 'proven');
          if (callers.contains(0)) add(0, 'provenCalled');
        }
        for (final c in callers) {
          add(c, 'calls');
          add(c, lied! ? 'callsRight' : 'callsWrong');
        }
        if (taker != null) {
          add(taker, 'pickups');
          add(taker, 'picked', pile);
          cards[taker] += pile;
          if (pile > (t[taker]['worst'] ?? 0)) t[taker]['worst'] = pile;
        } else if (!play.honest) {
          add(play.player, pileSize + play.count >= 8 ? 'bigEscapes' : 'smallEscapes');
        }
        pileSize = taker == null ? pileSize + play.count : 0;
        if (lied == true) {
          final first = callers.first;
          if (cards[play.player] == pile) add(first, 'stopped');
          if (pile >= 8) add(first, 'bigCalls');
        }
        if (lied == true) {
          add(play.player, 'caught');
          if (pile >= 8) add(play.player, 'bigCaught');
        }
      case BsBooked(:final player):
        cards[player] -= 4;
      case BsWon():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    final lies = told?[p] ?? g.liesTold[p];
    t[p]['lies'] = lies;
    t[p]['escapes'] = (lies - (t[p]['caught'] ?? 0)).clamp(0, 99);
    t[p]['left'] = g.hands[p].length;
    t[p]['games'] = 1;
    if (g.winner == p) t[p]['wins'] = 1;
  }
  return t;
}

class BsNotes extends GameNotes {
  const BsNotes();

  @override
  Set<String> get highs => const {'worst'};

  @override
  List<String> notes(Traits t, {required int players}) {
    final plays = t['plays'] ?? 0, answers = t['answers'] ?? 0;
    if (plays < 3 && answers < 6) return const [];
    final calls = t['calls'] ?? 0, right = t['callsRight'] ?? 0, wrong = t['callsWrong'] ?? 0;
    final lies = t['lies'] ?? 0, caught = t['caught'] ?? 0, escapes = t['escapes'] ?? 0;
    final games = t['games'] ?? 1;
    return [
      if (calls >= 3 && right >= calls * 0.65) 'Calls are usually right',
      if (calls >= 3 && wrong >= calls * 0.65) 'Calls BS on honest plays',
      if (answers >= 6 && calls >= answers * 0.3) 'Calls BS a lot',
      if (answers >= 10 && calls <= answers * 0.05) 'Rarely calls BS',
      if (plays >= 3 && lies >= plays * 0.55) 'Lies a lot',
      if (plays >= 5 && lies <= plays * 0.15) 'Mostly honest',
      if (lies >= 3 && escapes >= lies * 0.8) 'Lies with a straight face',
      if (lies >= 2 && caught >= lies * 0.5) 'Gets caught lying',
      if (plays >= 4 && (t['bigPlays'] ?? 0) >= plays * 0.4) 'Puts down a lot at once',
      if (games >= 3 && (t['wins'] ?? 0) * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final plays = t['plays'] ?? 0;
    if (plays < 2) return const [];
    final calls = t['calls'] ?? 0, right = t['callsRight'] ?? 0, wrong = t['callsWrong'] ?? 0;
    final lies = t['lies'] ?? 0, caught = t['caught'] ?? 0, escapes = t['escapes'] ?? 0;
    final proven = t['proven'] ?? 0, provenCalled = t['provenCalled'] ?? 0;
    return [
      if (provenCalled > 0)
        const CoachTip(
          'Did the maths',
          'You called a claim your own hand proved was a lie. A sure thing: well spotted.',
          good: true,
        ),
      if (proven > provenCalled)
        CoachTip(
          'Count the cards',
          'There are only four of each rank. ${proven - provenCalled == 1 ? 'Once' : '${proven - provenCalled} times'} '
              'someone claimed more than could be out there, counting the ones in your hand, and you let it '
              'go. That\'s a sure call.',
        ),
      if (right >= 2 && right > wrong)
        CoachTip('Sharp eye', 'You caught $right lies.', good: true)
      else if (calls >= 2 && wrong > right)
        const CoachTip(
          'Pick your calls',
          'Most of your calls were on honest plays, and you took the pile. Call when the count can\'t work, '
              'on three or four cards claimed, or when someone\'s down to their last cards.',
        ),
      if (caught >= 2 && caught * 2 >= lies)
        const CoachTip(
          'Lie early',
          'Your lies got caught. Lie while the pile is small (getting caught costs little), lie with one '
              'card rather than three, and keep real cards for when the pile is big.',
        )
      else if (escapes >= 3)
        CoachTip('Straight face', '$escapes lies got past the table.', good: true),
      if ((t['bigCaught'] ?? 0) > 0 && caught < 2)
        const CoachTip(
          'Big pile, honest play',
          'You were caught lying on a big pile and picked it all up. When the pile is big, everyone\'s '
              'ready to call: play true cards there if you have them.',
        ),
      if (won && (t['games'] ?? 1) == 1)
        const CoachTip('Empty hand', 'Every card down and nobody caught the last one: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'calls',
      'Calls that were right',
      of: ['callsRight'],
      per: ['calls'],
      low: 0.5,
      least: 2,
      tooLow: Fix('Pick your calls', 'Only call on three cards or more, or when someone is nearly out.'),
    ),
    Measure(
      'caught',
      'Lies that got caught',
      of: ['caught'],
      per: ['lies'],
      high: 0.4,
      least: 2,
      tooHigh: Fix('Lie early', 'Tell your lies in the first few turns, one card at a time.'),
    ),
    Measure(
      'proven',
      'Sure lies you called',
      of: ['provenCalled'],
      per: ['proven'],
      low: 1,
      weight: 1.3,
      tooLow: Fix(
        'Count the cards',
        'Before each play goes by, add the cards claimed to the ones you hold. More than four? Call.',
      ),
    ),
    Measure(
      'often',
      'How often you call',
      of: ['calls'],
      per: ['answers'],
      low: 0.05,
      high: 0.3,
      least: 8,
      weight: 0.6,
      tooLow: Fix('Call now and then', 'Call at least once, while the pile is still small.'),
      tooHigh: Fix('Let a few go', 'Let one- and two-card plays pass unless your own hand says no.'),
    ),
    Measure(
      'lies',
      'Plays that were lies',
      of: ['lies'],
      per: ['plays'],
      low: 0.15,
      high: 0.55,
      least: 5,
      weight: 0.6,
      tooLow: Fix('Tell a small lie', 'Slip one extra card into an honest play while the pile is small.'),
      tooHigh: Fix('Mix in the truth', 'When you hold the rank that is asked for, play it straight.'),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.play('Play 2 games', 2),
      Tasks.total('Call BS on a lie', 'callsRight', 1),
      Tasks.total('Get 2 lies past the table', 'escapes', 2),
    ],
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Catch 4 lies', 'callsRight', 4),
      Tasks.total('Get 5 lies past the table', 'escapes', 5),
    ],
    [
      Tasks.winAt('Win against Normal bots or better', 1, 1),
      Tasks.inOne('Catch 2 lies in one game', 'callsRight', 2, times: 2),
      Tasks.games(
        'Make 3 calls or more in a game, at least half of them right',
        (g, t) => (t['calls'] ?? 0) >= 3 && (t['callsRight'] ?? 0) >= (t['callsWrong'] ?? 0),
      ),
    ],
    [
      Tasks.winAt('Win 3 games against Normal bots or better', 1, 3),
      Tasks.total('Catch 2 lies with 8 cards or more on the pile', 'bigCalls', 2),
      Tasks.inOne('Get 3 lies past the table in one game', 'escapes', 3),
    ],
    [
      Tasks.winsInARow('Win 2 games in a row', 2),
      Tasks.total('Stop 2 last plays with a right call', 'stopped', 2),
      Tasks.games('Win without being caught in a lie', (g, t) => g.youWon && (t['caught'] ?? 0) == 0),
    ],
    [
      Tasks.winAt('Win against Hard bots or better', 2, 1),
      Tasks.inOne('Catch 4 lies in one game', 'callsRight', 4),
      Tasks.total('Get 3 lies past on a pile of 8 cards or more', 'bigEscapes', 3),
    ],
    [
      Tasks.winAt('Win 3 games against Hard bots or better', 2, 3),
      Tasks.games(
        'Win after picking up 8 cards or more at once',
        (g, t) => g.youWon && (t['worst'] ?? 0) >= 8,
      ),
      Tasks.games(
        'Make 4 calls or more in a game, at most one of them wrong',
        (g, t) => (t['calls'] ?? 0) >= 4 && (t['callsWrong'] ?? 0) <= 1,
      ),
    ],
    [
      Tasks.winsInARow('Win 2 in a row against Hard bots or better', 2, level: 2),
      Tasks.inOne('Stop 2 last plays in one game', 'stopped', 2),
      Tasks.games(
        'Win against Hard bots or better, never caught lying',
        (g, t) => Tasks.beat(g, 2) && (t['caught'] ?? 0) == 0,
      ),
    ],
    [
      Tasks.winAt('Win 8 games against Hard bots or better', 2, 8),
      Tasks.inOne('Get 4 lies past the table in one game', 'escapes', 4),
      Tasks.games(
        'Beat Hard bots after picking up 15 cards at once',
        (g, t) => Tasks.beat(g, 2) && (t['worst'] ?? 0) >= 15,
      ),
    ],
    [
      Tasks.winsInARow('Win 3 in a row against Hard bots or better', 3, level: 2),
      Tasks.games(
        'Beat Hard bots with 4 right calls or more, at most one wrong',
        (g, t) => Tasks.beat(g, 2) && (t['callsRight'] ?? 0) >= 4 && (t['callsWrong'] ?? 0) <= 1,
      ),
      Tasks.games(
        'Beat three Hard bots or more, never caught lying',
        (g, t) => g.size >= 4 && Tasks.beat(g, 2) && (t['caught'] ?? 0) == 0,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.honest',
      'Clean hands',
      'Win a game of BS without telling a lie.',
      100,
      (g, _) => g.youWon && (g.you!.traits['lies'] ?? 0) == 0,
    ),
    GameFeat(
      '$gameId.eye',
      'Eagle eye',
      'Catch three lies in one game of BS.',
      75,
      (g, _) => (g.you!.traits['callsRight'] ?? 0) >= 3,
    ),
    GameFeat(
      '$gameId.poker',
      'Poker face',
      'Get away with five lies in one game of BS.',
      75,
      (g, _) => (g.you!.traits['escapes'] ?? 0) >= 5,
    ),
  ];
}
