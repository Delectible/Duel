import 'package:duel_engine/goofspiel/goofspiel.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Goofspiel, from the finished rounds
/// (every bid is public once turned over): prizes taken and points, big
/// prizes (10+) won and lost, big cards (10+) spent on small prizes (4 or
/// less) or lost, wins by 4 or more over the next bid, bargains, ties,
/// bids of the prize's own value.
List<Traits> gopsTraits(Goofspiel g) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  for (final r in g.history) {
    final worth = r.worth;
    final top = r.bids.reduce((a, b) => a > b ? a : b);
    for (var p = 0; p < n; p++) {
      final bid = r.bids[p];
      final next = [
        for (var q = 0; q < n; q++)
          if (q != p) r.bids[q],
      ].reduce((a, b) => a > b ? a : b);
      final mine = r.winner == p;
      add(p, 'rounds');
      if (mine) {
        add(p, 'took');
        if (bid - next >= 4) add(p, 'overpaid');
        if (bid <= worth - 4) add(p, 'cheap');
        if (worth >= 10 && bid <= 5) add(p, 'steal');
      }
      if (worth >= 10) add(p, mine ? 'bigWon' : (r.winner != null ? 'bigLost' : 'bigTied'));
      if (worth >= 10 && bid <= 3 && !mine) add(p, 'conceded');
      if (worth <= 4 && bid >= 10) add(p, 'smallSpent');
      if (bid >= 10 && !mine) add(p, 'wasted');
      if (r.winner == null && bid == top) add(p, 'ties');
      if (r.prizes.length == 1 && (bid - worth).abs() <= 1) add(p, 'matched');
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['points'] = g.scores[p];
    t[p]['royals'] = g.won[p].where((v) => v >= 11).length;
    t[p]['games'] = 1;
    if (g.isOver && g.winners.length == 1 && g.winners.single == p) t[p]['wins'] = 1;
  }
  return t;
}

class GopsNotes extends GameNotes {
  const GopsNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final rounds = t['rounds'] ?? 0;
    if (rounds < 4) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    return [
      if (v('bigWon') >= 2 && v('bigWon') >= v('bigLost') * 2) 'Takes the big prizes',
      if (v('smallSpent') >= games * 2) 'Spends big cards on small prizes',
      if (v('overpaid') >= rounds * 0.25) 'Overpays to win',
      if (v('matched') >= rounds * 0.5) 'Bids the prize\'s value',
      if (v('conceded') >= games * 2) 'Throws low cards at big prizes',
      if (v('cheap') >= games * 2) 'Picks up bargains',
      if (v('ties') >= rounds * 0.4) 'Ties a lot',
      if (games >= 3 && v('wins') * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final rounds = t['rounds'] ?? 0;
    if (rounds < 4) return const [];
    final games = t['games'] ?? 1;
    int v(String k) => t[k] ?? 0;
    return [
      if (v('smallSpent') > 0)
        const CoachTip(
          'Don\'t overpay for small prizes',
          'You spent a 10 or higher on a prize worth 4 or less. Let small prizes go with a low card and keep '
              'big cards for big prizes.',
        ),
      if (v('bigLost') >= 2 && v('bigLost') > v('bigWon'))
        const CoachTip(
          'High cards for high prizes',
          'Big prizes went to others. Save your Kings and Queens for prizes of 10 or more: that\'s where the '
              'points are.',
        ),
      if (v('wasted') >= 3)
        const CoachTip(
          'Watch what\'s been spent',
          'Some of your high cards lost. Before you bid big, check the others\' highest cards left: a Queen '
              'can\'t beat a King still in someone\'s hand.',
        ),
      if (v('overpaid') >= 3)
        const CoachTip(
          'Pay just enough',
          'You won prizes by 4 or more over the next bid. If their best card left is a 9, a 10 is enough; '
              'save the King.',
        ),
      if (rounds >= games * 6 && v('matched') >= rounds * 0.6)
        const CoachTip(
          'Be harder to read',
          'You nearly always bid the prize\'s own value, and that\'s easy to read. Now and then let a middle '
              'prize go with a low card.',
        ),
      if (v('ties') >= 4)
        const CoachTip(
          'Mind the ties',
          'A tie wins nothing: the prize rolls over. When you expect someone to bid a card, go one higher.',
        ),
      if (v('cheap') > 0)
        const CoachTip('Bargains', 'You took a prize for well under its worth. Nicely done.', good: true),
      if (v('bigWon') >= 2 && v('bigWon') >= v('bigLost'))
        const CoachTip('Big prizes', 'You took the prizes that count.', good: true),
      if (won && games == 1) const CoachTip('Most points', 'You took the most points: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => [
    Measure(
      'big',
      'Big prizes you took',
      of: ['bigWon'],
      per: ['bigWon', 'bigLost', 'bigTied'],
      low: players > 2 ? 0.25 : 0.5,
      least: 3,
      tooLow: const Fix(
        'High cards for high prizes',
        'Keep your King and Queen until a prize of 10 or more turns up.',
      ),
    ),
    const Measure(
      'small',
      'Big cards spent on small prizes',
      of: ['smallSpent'],
      per: ['games'],
      high: 0,
      top: 4,
      percent: false,
      weight: 1.2,
      tooHigh: Fix('Don\'t overpay for small prizes', 'Bid 6 or less on any prize worth 4 or less.'),
    ),
    const Measure(
      'over',
      'Prizes you overpaid for',
      of: ['overpaid'],
      per: ['took'],
      high: 0.35,
      least: 3,
      weight: 0.8,
      tooHigh: Fix(
        'Pay just enough',
        'Check the best card the others have left, and go one higher, no more.',
      ),
    ),
    const Measure(
      'match',
      'Bids at the prize\'s own value',
      of: ['matched'],
      per: ['rounds'],
      high: 0.5,
      least: 6,
      weight: 0.6,
      tooHigh: Fix('Be harder to read', 'Give up one middle prize with your lowest card.'),
    ),
    const Measure(
      'ties',
      'Rounds you tied',
      of: ['ties'],
      per: ['rounds'],
      high: 0.25,
      least: 6,
      weight: 0.5,
      tooHigh: Fix('Mind the ties', 'When you expect a card, bid one above it.'),
    ),
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.royal',
      'Royal haul',
      'Take the Jack, Queen and King prizes in one game of Goofspiel.',
      100,
      (g, _) => (g.you!.traits['royals'] ?? 0) >= 3,
    ),
    GameFeat(
      '$gameId.steal',
      'Bargain hunter',
      'Take a prize worth 10 or more with a bid of 5 or less.',
      75,
      (g, _) => (g.you!.traits['steal'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.half',
      'Lion\'s share',
      'Take more than half the points (46 or more) in one game.',
      100,
      (g, _) => (g.you!.traits['points'] ?? 0) >= 46,
    ),
  ];
}
