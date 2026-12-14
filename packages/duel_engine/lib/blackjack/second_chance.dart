import 'dart:math';

import 'bj_bot.dart';
import 'blackjack.dart';

/// Losses in a row before the house's hidden second chance.
const secondChanceAfter = 4;

/// How often the second chance comes, once due.
const secondChanceOdds = 0.5;

/// The house's hidden kindness, so a cold run doesn't drag on: after
/// [streak] losses in a row (at least [secondChanceAfter]), with
/// [secondChanceOdds], a deal that would lose [seat]'s hand played by the
/// book is passed over: its cards are burnt and the round comes from
/// further down the shoe. Returns how many cards to burn (0: deal as it
/// comes). [trial] is a shoe in the same place as the real one, to try
/// the deal out on (it's played through).
int secondChanceBurn({
  required Shoe trial,
  required List<int?> bets,
  required BjRules rules,
  required int seat,
  required int streak,
  required Random rng,
}) {
  if (streak < secondChanceAfter || rng.nextDouble() >= secondChanceOdds) return 0;
  if (seat >= bets.length || (bets[seat] ?? 0) <= 0) return 0;
  final before = trial.left;
  final r = BjRound(shoe: trial, bets: bets, rules: rules);
  if (r.insuring) r.insure({});
  while (r.playing) {
    r.act(basicStrategy(r.current, r.upCard, r.moves()));
  }
  final drawn = before - trial.left;
  return r.net(seat) < 0 && drawn > 0 ? drawn : 0;
}
