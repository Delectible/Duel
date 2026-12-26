import 'package:duel_engine/liars/liars.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/recap.dart';

/// What each player did in a game of Liar's Dice. Every finished round's
/// cups come up, so it's all public by the end: 'rounds' played, 'bids'
/// ('bluffs': none of the face in their own cup; 'bold': more than they
/// could expect, by over one die), Liar 'calls' ('callsRight', and
/// 'riskyCalls' on a bid their own cup said was likely true), 'spotOns'
/// ('spotOnsRight'), times their bid was called ('calledOn') and came up
/// short ('caught'), dice 'lost' and 'gained'.
List<Traits> liarsTraits(LiarsGame g) {
  final n = g.players;
  final rules = g.rules;
  final t = [for (var p = 0; p < n; p++) <String, int>{}];
  void add(int p, String k, [int by = 1]) => t[p][k] = (t[p][k] ?? 0) + by;
  double chance(int face) => rules.onesWild && face != 1 ? 1 / 3 : 1 / 6;
  int mine(List<int> cup, int face) =>
      cup.where((d) => d == face || (rules.onesWild && d == 1 && face != 1)).length;
  final bids = <(int, LiarsBid)>[];
  for (final e in g.events) {
    switch (e) {
      case LiarsRolled():
        bids.clear();
      case LiarsBidMade(:final player, :final bid):
        bids.add((player, bid));
      case LiarsCalled(:final reveal):
        final cups = reveal.dice;
        final total = cups.fold(0, (s, c) => s + c.length);
        for (var p = 0; p < n; p++) {
          if (cups[p].isNotEmpty) add(p, 'rounds');
        }
        for (final (p, b) in bids) {
          add(p, 'bids');
          final have = mine(cups[p], b.face);
          if (have == 0) add(p, 'bluffs');
          if (b.count > have + (total - cups[p].length) * chance(b.face) + 1) add(p, 'bold');
        }
        final c = reveal.caller, b = reveal.bid;
        add(reveal.bidder, 'calledOn');
        if (reveal.call == LiarsCall.liar) {
          add(c, 'calls');
          if (!reveal.bidStood) {
            add(c, 'callsRight');
            add(reveal.bidder, 'caught');
          }
          final odds = LiarsGame.atLeast(
            b.count - mine(cups[c], b.face),
            total - cups[c].length,
            chance(b.face),
          );
          if (odds >= 0.6) add(c, 'riskyCalls');
        } else {
          add(c, 'spotOns');
          if (reveal.found == b.count) add(c, 'spotOnsRight');
        }
        if (reveal.loser != null) add(reveal.loser!, 'lost');
        if (reveal.gainer != null) add(reveal.gainer!, 'gained');
      case LiarsOut():
        break;
    }
  }
  for (var p = 0; p < n; p++) {
    t[p]['games'] = 1;
    if (g.winner == p) t[p]['wins'] = 1;
  }
  return t;
}

class LiarsNotes extends GameNotes {
  const LiarsNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    final rounds = t['rounds'] ?? 0;
    if (rounds < 3) return const [];
    final bids = t['bids'] ?? 0, bluffs = t['bluffs'] ?? 0, bold = t['bold'] ?? 0;
    final calls = t['calls'] ?? 0, right = t['callsRight'] ?? 0;
    final calledOn = t['calledOn'] ?? 0, caught = t['caught'] ?? 0;
    final spots = t['spotOns'] ?? 0, games = t['games'] ?? 1;
    return [
      if (calls >= 3 && right >= calls * 0.7) 'Calls are usually right',
      if (calls >= 3 && right <= calls * 0.35) 'Calls Liar too soon',
      if (bids >= 4 && bluffs >= bids * 0.35) 'Bluffs often',
      if (bids >= 6 && bluffs <= bids * 0.1) 'Bids what they hold',
      if (bids >= 4 && bold >= bids * 0.35) 'Pushes the count high',
      if (calls + bids >= 5 && calls >= (calls + bids) * 0.4) 'Quick to call Liar',
      if (calledOn >= 3 && caught >= calledOn * 0.6) 'Gets caught bluffing',
      if (spots >= games && spots >= 2) 'Likes a Spot on',
      if (games >= 3 && (t['wins'] ?? 0) * players >= games * 2) 'Wins more than their share',
    ];
  }

  @override
  List<CoachTip> tips(Traits t, {required int players, required bool won}) {
    final rounds = t['rounds'] ?? 0;
    if (rounds < 2) return const [];
    final bids = t['bids'] ?? 0, bold = t['bold'] ?? 0, risky = t['riskyCalls'] ?? 0;
    final calls = t['calls'] ?? 0, right = t['callsRight'] ?? 0;
    final calledOn = t['calledOn'] ?? 0, caught = t['caught'] ?? 0;
    final spots = t['spotOns'] ?? 0, spotsRight = t['spotOnsRight'] ?? 0;
    return [
      if (right >= 2 && right * 3 >= calls * 2)
        CoachTip('Good calls', '$right of your $calls Liar calls were right.', good: true),
      if (spotsRight > 0)
        const CoachTip('Spot on!', 'You called a bid exactly right and won a die back.', good: true),
      if (bold > 0)
        const CoachTip(
          'Count the table',
          'Each die you can\'t see shows a given face about one time in three with ones wild (one in six '
              'without). With 12 hidden dice, expect about four, plus what\'s in your cup. Bids well past '
              'that are a gamble.',
        ),
      if (risky > 0)
        CoachTip(
          'Call less',
          '$risky ${risky == 1 ? 'time' : 'times'} you called Liar on a bid your own cup said was likely '
              'true. When the bid is near what you\'d expect, raise instead and make the next player decide.',
        ),
      if (calledOn >= 2 && caught * 2 >= calledOn && bids > 0)
        const CoachTip(
          'Bid on what you hold',
          'Your bids got caught. Raise the face you have most of: your own dice are the only ones you\'re '
              'sure of, and they make your bid likelier than it looks to the others.',
        ),
      if (spots > spotsRight && spots >= 2)
        const CoachTip(
          'Spot on is a long shot',
          'Exactly right is rarely better than one in four. Save Spot on for when the bid is just what '
              'you\'d expect and you\'re short of dice.',
        ),
      if (won && (t['games'] ?? 1) == 1)
        const CoachTip('Last cup', 'The last one with dice: a win.', good: true),
    ];
  }

  @override
  List<Measure> measures(Traits traits, {required int players}) => const [
    Measure(
      'calls',
      'Liar calls that were right',
      of: ['callsRight'],
      per: ['calls'],
      low: 0.5,
      least: 2,
      tooLow: Fix('Call less', 'Count your own cup first. If you hold two of the face, raise instead.'),
    ),
    Measure(
      'caught',
      'Bids that fell short',
      of: ['caught'],
      per: ['calledOn'],
      high: 0.5,
      least: 2,
      tooHigh: Fix('Bid on what you hold', 'Raise only the face you have most of.'),
    ),
    Measure(
      'bold',
      'Bids past the odds',
      of: ['bold'],
      per: ['bids'],
      high: 0.2,
      least: 4,
      tooHigh: Fix(
        'Count the table',
        'Take a third of the hidden dice, add your own, and don\'t bid past that.',
      ),
    ),
    Measure(
      'bluffs',
      'Bids with none in your cup',
      of: ['bluffs'],
      per: ['bids'],
      low: 0.05,
      high: 0.35,
      least: 5,
      weight: 0.6,
      tooLow: Fix('Slip in a bluff', 'Bid a face you don\'t have once, early, while the count is low.'),
      tooHigh: Fix('Bid on what you hold', 'Start from a face you have at least one of.'),
    ),
  ];

  @override
  List<GameFeat> feats(String gameId) => [
    GameFeat(
      '$gameId.spotOn',
      'Spot on',
      'Win a die back with a Spot on call.',
      75,
      (g, _) => (g.you!.traits['gained'] ?? 0) > 0,
    ),
    GameFeat(
      '$gameId.flawless',
      'Untouched',
      'Win a game of Liar\'s Dice without losing a die.',
      150,
      (g, _) => g.youWon && (g.you!.traits['lost'] ?? 0) == 0,
    ),
    GameFeat(
      '$gameId.detector',
      'Lie detector',
      'Call Liar right three times in one game.',
      75,
      (g, _) => (g.you!.traits['callsRight'] ?? 0) >= 3,
    ),
  ];
}
