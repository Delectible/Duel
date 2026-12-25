import 'package:duel_engine/poker/coach.dart';
import 'package:duel_engine/poker/reads.dart';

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

  /// Hold'em has its own achievements.
  @override
  bool get standard => false;
}
