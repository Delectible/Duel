import 'package:duel_engine/cards.dart';
import 'package:duel_engine/spades/spades.dart';

import '../../core/table/banter.dart';

/// What a trick just taken might get a word about: from the cards on the
/// table and the bids everyone heard ([tricks]: won so far, this one
/// included). You are seat 0; with four, 2 is your partner.
Moment? trickMoment(TrickWon t, {required List<int?> bids, required List<int> tricks}) {
  final four = bids.length == 4;
  // A Nil gone.
  if (bids[t.player] == 0 && tricks[t.player] == 1) {
    if (t.player != 0) {
      return (seat: t.player, lines: const ['So much for Nil.', 'That one was meant to lose.']);
    }
    if (four) return (seat: 2, lines: const ['It happens. On we go.', 'Worth a try.']);
    return null;
  }
  // Someone's Ace, trumped by the other side.
  final (leader, led) = t.cards.first;
  final won = t.cards.firstWhere((c) => c.$1 == t.player).$2;
  final theirs = t.player % 2 != leader % 2;
  if (leader != 0 && led.rank == 14 && led.suit != Suit.spades && won.suit == Suit.spades && theirs) {
    return (seat: leader, lines: const ['That was an Ace.', 'I was fond of that Ace.']);
  }
  return null;
}

/// Your side was fifty behind and now leads ([scored]: every hand so far).
Moment? handMoment(List<HandScored> scored, {required bool four}) {
  if (scored.length < 2) return null;
  int lead(HandScored h) {
    final mine = h.results.firstWhere((r) => r.team == 0).score;
    return mine - h.results.firstWhere((r) => r.team != 0).score;
  }

  final now = lead(scored.last), before = lead(scored[scored.length - 2]);
  final low = scored.map(lead).reduce((a, b) => a < b ? a : b);
  if (now <= 0 || before > 0 || low > -50) return null;
  return (
    seat: 1,
    lines: four
        ? const ['We were ahead a hand ago.', 'You two have been busy.']
        : const ['I was ahead a hand ago.', 'You were losing. I liked that.'],
  );
}
