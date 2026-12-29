import 'dart:math';

import 'package:duel_engine/spades/spades.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/mastery.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Spades, hand by hand from the event
/// log (bids and tricks are all public): 'hands' played, 'bidHands'
/// (bids of 1 or more), tricks 'bid' and 'took' on them, 'exact' bids,
/// 'over' (overtricks: bags) and 'under' (tricks short), 'sets' (your side
/// missed the contract), Nils ('nils', 'nilsMade'), bag penalties
/// ('bagHits') and 'made' (your side made its contract). Also bids of five
/// or more made ('bigMade'), the other side's missed ones ('setThem'), a
/// partner's Nil made ('covered'), and the furthest behind on points
/// ('behind').
List<Traits> spadesTraits(Spades g) {
  final n = g.players;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  final bids = List<int?>.filled(n, null);
  final took = List.filled(n, 0);
  for (final e in g.events) {
    switch (e) {
      case BidMade(:final player, :final bid):
        bids[player] = bid;
      case TrickWon(:final player):
        took[player]++;
      case HandScored(:final results):
        for (var p = 0; p < n; p++) {
          final bid = bids[p];
          if (bid == null) continue;
          final team = results.firstWhere((r) => r.team == g.team(p));
          add(p, 'hands');
          if (team.bagPenalty < 0) add(p, 'bagHits');
          final other = results.firstWhere((r) => r.team != g.team(p));
          if (!other.made) add(p, 'setThem');
          final gap = other.score - team.score;
          if (gap > (t[p]['behind'] ?? 0)) t[p]['behind'] = gap;
          if (g.partner(p) case final q? when bids[q] == 0 && took[q] == 0) add(p, 'covered');
          if (bid == 0) {
            add(p, 'nils');
            if (took[p] == 0) add(p, 'nilsMade');
            continue;
          }
          add(p, 'bidHands');
          add(p, 'bid', bid);
          add(p, 'took', took[p]);
          if (took[p] == bid) add(p, 'exact');
          if (took[p] > bid) add(p, 'over', took[p] - bid);
          if (took[p] < bid) add(p, 'under', bid - took[p]);
          add(p, team.made ? 'made' : 'sets');
          if (bid >= 5 && took[p] >= bid && team.made) add(p, 'bigMade');
        }
        bids.fillRange(0, n, null);
        took.fillRange(0, n, 0);
      case Drew() || Played() || SpadesBroken() || GameWon():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['games'] = 1;
    t[p]['ahead'] = max(0, g.scores[g.team(p)] - g.scores[1 - g.team(p)]);
    if (g.winner != null && g.team(p) == g.winner) t[p]['wins'] = 1;
  }
  return t;
}

/// Every bid of yours made, Nils too.
bool _kept(Traits t) => (t['sets'] ?? 0) == 0 && (t['nils'] ?? 0) == (t['nilsMade'] ?? 0);

class SpadesNotes extends GameNotes {
  const SpadesNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final hands = t['hands'] ?? 0;
    if (hands < 2) return const [];
    final bidHands = t['bidHands'] ?? 0, nils = t['nils'] ?? 0, made = t['nilsMade'] ?? 0;
    final games = t['games'] ?? 1;
    final per = bidHands == 0 ? 0.0 : 1 / bidHands;
    return [
      if (nils >= 2 && made * 3 >= nils * 2) 'Makes their Nils',
      if (nils >= 2 && made * 3 < nils) 'Nils that fail',
      if (nils >= games && nils >= hands * 0.25) 'Bids Nil a lot',
      if (bidHands >= 2 && (t['under'] ?? 0) * per >= 0.6) 'Bids more than they take',
      if (bidHands >= 2 && (t['over'] ?? 0) * per >= 1.5) 'Underbids: takes a lot of bags',
      if (bidHands >= 3 && (t['exact'] ?? 0) * per >= 0.5) 'Bids it right on',
      if (bidHands >= 2 && (t['bid'] ?? 0) * per >= (players == 4 ? 4.5 : 6.5)) 'Bids high',
      if (games >= 3 && (t['wins'] ?? 0) * 2 >= games * 1.3) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final hands = t['hands'] ?? 0;
    if (hands < 1) return const [];
    final bidHands = t['bidHands'] ?? 0, over = t['over'] ?? 0, sets = t['sets'] ?? 0;
    final nils = t['nils'] ?? 0, made = t['nilsMade'] ?? 0, exact = t['exact'] ?? 0;
    return [
      if (made > 0)
        CoachTip('Nil made', 'You made ${made == 1 ? 'a Nil' : '$made Nils'}: 100 points each.', good: true),
      if (bidHands >= 2 && exact * 2 >= bidHands)
        const CoachTip(
          'Right on the bid',
          'Most hands you took just what you bid. That\'s Spades.',
          good: true,
        ),
      if (sets > 0)
        CoachTip(
          'Count sure tricks',
          '${players == 4 ? 'Your side' : 'You'} missed the bid $sets ${sets == 1 ? 'time' : 'times'}, which '
              'costs 10 a trick bid. Count Aces, '
              'Kings with another card of the suit, and spades past the third in a long spade suit; a Queen '
              'is only a maybe.',
        ),
      if (bidHands > 0 && over >= bidHands)
        CoachTip(
          'Mind the bags',
          'You took $over extra ${over == 1 ? 'trick' : 'tricks'}. Every 10 bags costs 100: bid one more on '
              'a strong hand, and once your bid\'s made, play low and let tricks go.',
        ),
      if (nils > made)
        const CoachTip(
          'Nil needs low cards',
          'A failed Nil costs 100. Bid it with no Aces or Kings, three spades at most (all low), and low '
              'cards in every suit. Throw your highest cards when you can\'t follow suit.',
        ),
      if (nils == 0 && hands >= 3 && players == 4)
        const CoachTip(
          'Try a Nil',
          'Holding low cards and few spades? Bid Nil: 100 points if you take no tricks, and your partner '
              'covers you by winning the tricks you mustn\'t.',
        ),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'exact',
      'Bids right on',
      of: ['exact'],
      per: ['bidHands'],
      low: 0.35,
      least: 2,
      weight: 0.7,
      tooLow: Fix(
        'Bid what you see',
        'Say your sure tricks out loud in your head, add one for every two maybes, and bid that.',
      ),
    ),
    Measure(
      'sets',
      'Bids missed',
      of: ['sets'],
      per: ['bidHands'],
      high: 0.25,
      least: 2,
      weight: 1.3,
      tooHigh: Fix('Count sure tricks', 'Bid one less than your first idea on a hand full of maybes.'),
    ),
    Measure(
      'bags',
      'Extra tricks a hand',
      of: ['over'],
      per: ['bidHands'],
      high: 0.9,
      top: 4,
      percent: false,
      least: 2,
      tooHigh: Fix('Mind the bags', 'Once your bid is made, play your lowest card every time you can.'),
    ),
    Measure(
      'nil',
      'Nils made',
      of: ['nilsMade'],
      per: ['nils'],
      low: 0.6,
      tooLow: Fix('Nil needs low cards', 'Bid Nil only with no Ace, no King and three low spades at most.'),
    ),
  ];

  @override
  List<List<MasteryTask>> get mastery => [
    [
      Tasks.win('Win a game', 1),
      Tasks.total('Make your bid in 3 hands', 'made', 3),
      Tasks.total('Take exactly the tricks you bid', 'exact', 1),
    ],
    [
      Tasks.play('Play 3 games', 3),
      Tasks.total('Make a bid of 5 or more', 'bigMade', 1),
      Tasks.total('Make the other side miss a bid', 'setThem', 1),
    ],
    [
      Tasks.winAt('Win 2 games against Normal bots or better', 1, 2),
      Tasks.total('Take exactly the tricks you bid in 6 hands', 'exact', 6),
      Tasks.games('Win a game without missing a bid', (g, t) => g.youWon && _kept(t)),
    ],
    [
      Tasks.winAt('Win 4 games against Normal bots or better', 1, 4),
      Tasks.total('Make a Nil', 'nilsMade', 1),
      Tasks.total('Make the other side miss 3 bids', 'setThem', 3),
    ],
    [
      Tasks.winsInARow('Win two games in a row against Normal bots or better', 2, level: 1),
      Tasks.inOne('Take exactly the tricks you bid three times in one game', 'exact', 3),
      Tasks.total('Make 4 bids of 5 or more', 'bigMade', 4),
    ],
    [
      Tasks.winAt('Win 3 games against Hard bots or better', 2, 3),
      Tasks.total('Make 2 Nils', 'nilsMade', 2),
      Tasks.games('Win a game after being 50 points behind', (g, t) => g.youWon && (t['behind'] ?? 0) >= 50),
    ],
    [
      Tasks.winAt('Win 5 games against Hard bots or better', 2, 5),
      Tasks.games(
        'Win by 100 points against Hard bots or better, twice',
        (g, t) => Tasks.beat(g, 2) && (t['ahead'] ?? 0) >= 100,
        n: 2,
      ),
      Tasks.games('Win a game with 2 bags or fewer', (g, t) => g.youWon && (t['over'] ?? 0) <= 2, n: 2),
    ],
    [
      Tasks.winsInARow('Win three games in a row against Hard bots or better', 3, level: 2),
      Tasks.total('Make 3 Nils', 'nilsMade', 3),
      Tasks.games(
        'Beat Hard bots or better without missing a bid, 5 times',
        (g, t) => Tasks.beat(g, 2) && _kept(t),
        n: 5,
      ),
    ],
    [
      Tasks.winAt('Win 10 games against Hard bots or better', 2, 10),
      Tasks.games(
        'Beat Hard bots or better after being 100 points behind',
        (g, t) => Tasks.beat(g, 2) && (t['behind'] ?? 0) >= 100,
      ),
      Tasks.games(
        'Beat Hard bots or better with 1 bag at most',
        (g, t) => Tasks.beat(g, 2) && (t['over'] ?? 0) <= 1,
      ),
    ],
    [
      Tasks.winsInARow('Win four games in a row against Hard bots or better', 4, level: 2),
      Tasks.games(
        'Make a Nil and win against Hard bots or better, 3 times',
        (g, t) => Tasks.beat(g, 2) && (t['nilsMade'] ?? 0) > 0,
        n: 3,
      ),
      Tasks.games(
        'Win by 250 points against Hard bots or better',
        (g, t) => Tasks.beat(g, 2) && (t['ahead'] ?? 0) >= 250,
      ),
    ],
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.nil',
      'Nothing doing',
      'Make a Nil bid: take no tricks at all.',
      75,
      (g, _) => (g.you!.traits['nilsMade'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.exact',
      'Spot on',
      'Win a game of Spades taking exactly what you bid every hand (three hands or more).',
      150,
      (g, _) {
        final t = g.you!.traits;
        final hands = t['bidHands'] ?? 0;
        return g.youWon && hands >= 3 && t['exact'] == hands;
      },
    ),
    GameFeat(
      '$gameId.unset',
      'Never set',
      'Win a game of Spades without missing a bid.',
      75,
      (g, _) =>
          g.youWon &&
          (g.you!.traits['sets'] ?? 0) == 0 &&
          (g.you!.traits['nils'] ?? 0) == (g.you!.traits['nilsMade'] ?? 0),
    ),
  ];
}
