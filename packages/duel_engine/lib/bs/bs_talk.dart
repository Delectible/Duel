import 'dart:math';

import '../difficulty.dart';
import 'bs_bot.dart';

/// What bots say as their cards go down ({claim}: "Two 7s"). Online the
/// referee picks the line (it knows whether the bot lied) and sends its
/// index, so every phone shows the same words.
const bsClaimLines = [
  // Calm: anyone.
  '{claim}.',
  '{claim}, thanks.',
  '{claim}. Next!',
  '{claim}, as it happens.',
  // Protesting a bit much: liars more, Easy liars most (a tell).
  '{claim}. Honest!',
  '{claim}… definitely.',
  '{claim}. Why would I lie?',
  '{claim}! Totally!',
  'Erm… {claim}.',
  '{claim}. Don\'t look at me like that.',
  // Daring you (bold bots, true or not).
  '{claim}. Go on, call it.',
  '{claim}. I dare you.',
  // Their last cards.
  '{claim}. That\'s my last!',
  '{claim}… and I\'m out?',
];

const _calm = [0, 1, 2, 3], _protest = [4, 5, 6, 7, 8, 9], _dare = [10, 11], _last = [12, 13];

/// The line [bot] says with a play: [lied] (it knows), [last] (its hand is
/// now empty).
int bsClaimLine(BsBot bot, {required bool lied, required bool last, required Random rng}) {
  int pick(List<int> lines) => lines[rng.nextInt(lines.length)];
  if (last && rng.nextDouble() < 0.7) return pick(_last);
  final protest = lied
      ? switch (bot.difficulty) {
          Difficulty.easy => 0.5,
          Difficulty.normal => 0.22,
          Difficulty.hard || Difficulty.extraHard => 0.1,
        }
      : (bot.difficulty.sharp ? 0.1 : 0.12);
  final roll = rng.nextDouble();
  if (roll < protest) return pick(_protest);
  if (bot.style == BsStyle.bold && roll < protest + 0.15) return pick(_dare);
  // Mostly just the claim.
  return rng.nextDouble() < 0.6 ? 0 : pick(_calm);
}

/// The words of line [i] for [claim].
String bsSay(int? i, String claim) =>
    (i != null && i >= 0 && i < bsClaimLines.length ? bsClaimLines[i] : '{claim}.').replaceAll(
      '{claim}',
      claim,
    );
