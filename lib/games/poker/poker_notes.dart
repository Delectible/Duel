import 'package:duel_engine/poker/coach.dart';
import 'package:duel_engine/poker/reads.dart';

import '../../core/recap/coaching.dart';
import '../../core/recap/recap.dart';
import 'ui/table_stats.dart';

/// A player's reads as traits (counts; the sizing averages in tenths), so
/// the notebook can sum them over games.
/// [draw]: it was five-card draw (counted too: its notes say "swap", not
/// "flop").
Traits pokerTraits(PlayerReads r, {bool draw = false}) => {
  if (draw) 'draw': 1,
  'hands': r.hands,
  'vpip': r.vpip,
  'pfr': r.pfr,
  'threeBets': r.threeBets,
  'bets': r.bets,
  'raises': r.raises,
  'calls': r.calls,
  'checks': r.checks,
  'folds': r.folds,
  'cbetChances': r.cbetChances,
  'cbets': r.cbets,
  'facedBets': r.facedBets,
  'foldsToBet': r.foldsToBet,
  'showdowns': r.showdowns,
  'showdownsWon': r.showdownsWon,
  'aggressiveShowdowns': r.aggressiveShowdowns,
  'bluffsShown': r.bluffsShown,
  'bigBetsShown': r.bigBetsShown,
  'bigBetsStrong': r.bigBetsStrong,
  'smallBetsShown': r.smallBetsShown,
  'smallBetsStrong': r.smallBetsStrong,
  'allIns': r.allIns,
  'handsWon': r.handsWon,
  'opens': r.opens,
  'sizedBets': r.sizedBets,
  'openBlinds10': (r.openBlinds * 10).round(),
  'betShare10': (r.betShare * 10).round(),
  'limps': r.limps,
  'tilts': r.tilts,
  'games': 1,
};

/// Back from traits (one game's or many summed).
PlayerReads pokerReads(Traits t) {
  int n(String k) => t[k] ?? 0;
  return PlayerReads()
    ..hands = n('hands')
    ..vpip = n('vpip')
    ..pfr = n('pfr')
    ..threeBets = n('threeBets')
    ..bets = n('bets')
    ..raises = n('raises')
    ..calls = n('calls')
    ..checks = n('checks')
    ..folds = n('folds')
    ..cbetChances = n('cbetChances')
    ..cbets = n('cbets')
    ..facedBets = n('facedBets')
    ..foldsToBet = n('foldsToBet')
    ..showdowns = n('showdowns')
    ..showdownsWon = n('showdownsWon')
    ..aggressiveShowdowns = n('aggressiveShowdowns')
    ..bluffsShown = n('bluffsShown')
    ..bigBetsShown = n('bigBetsShown')
    ..bigBetsStrong = n('bigBetsStrong')
    ..smallBetsShown = n('smallBetsShown')
    ..smallBetsStrong = n('smallBetsStrong')
    ..allIns = n('allIns')
    ..handsWon = n('handsWon')
    ..opens = n('opens')
    ..sizedBets = n('sizedBets')
    ..openBlinds = n('openBlinds10') / 10
    ..betShare = n('betShare10') / 10
    ..limps = n('limps')
    ..tilts = n('tilts');
}

/// Hold'em's notes and tips are the table's own reads and coach.
class PokerNotes extends GameNotes {
  const PokerNotes();

  @override
  List<String> notes(Traits t, {required int players}) {
    if ((t['hands'] ?? 0) < 3) return const [];
    return readNotes(pokerReads(t), players: players, draw: (t['draw'] ?? 0) > 0);
  }

  @override
  List<CoachTip> tips(Traits you, {required int players, required bool won}) => [
    for (final t in coachTips(pokerReads(you), players: players, draw: (you['draw'] ?? 0) > 0))
      CoachTip(t.title, t.text, good: t.good),
  ];

  @override
  List<Measure> measures(Traits traits, {required int players}) {
    final draw = (traits['draw'] ?? 0) > 0;
    final (:tight, :loose) = goodHands(players);
    return [
      Measure(
        'vpip',
        'Hands you played',
        of: const ['vpip'],
        per: const ['hands'],
        low: tight,
        high: loose,
        least: 8,
        weight: 1.3,
        tooLow: const Fix(
          'Play a few more hands',
          'Once a round, when you act late, raise a hand you\'d usually fold.',
        ),
        tooHigh: const Fix(
          'Play fewer hands',
          'Before you put chips in, ask: would I raise this? If not, fold.',
        ),
      ),
      const Measure(
        'push',
        'Bets and raises, not calls',
        of: ['bets', 'raises'],
        per: ['bets', 'raises', 'calls'],
        low: goodPush,
        least: 8,
        tooLow: Fix(
          'Bet more, call less',
          'Next time you\'re about to call with a good hand, raise instead.',
        ),
      ),
      Measure(
        'size',
        'Your bets, against the pot',
        of: const ['betShare10'],
        per: const ['sizedBets'],
        scale: 0.1,
        low: goodBet.small,
        high: goodBet.big,
        top: 1.6,
        least: 3,
        weight: 0.9,
        tooLow: Fix(
          draw ? 'Bet bigger after the swap' : 'Bet bigger after the flop',
          'Tap ½ Pot or more every time you bet.',
        ),
        tooHigh: const Fix(
          'Easy on the huge bets',
          'Keep your bets at the pot or under, unless you\'re nearly out of chips.',
        ),
      ),
      Measure(
        'folds',
        'Folds when someone bets',
        of: const ['foldsToBet'],
        per: const ['facedBets'],
        low: goodFolds.seldom,
        high: goodFolds.often,
        least: 6,
        tooLow: const Fix('Let weak hands go', 'Facing a big bet with less than a pair, fold.'),
        tooHigh: const Fix('Don\'t fold to every bet', 'With any pair, call the first bet.'),
      ),
      const Measure(
        'showdowns',
        'Showdowns you won',
        of: ['showdownsWon'],
        per: ['showdowns'],
        low: 0.45,
        least: 4,
        weight: 0,
      ),
    ];
  }

  /// Hold'em has its own achievements.
  @override
  bool get standard => false;
}
