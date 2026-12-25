import 'package:duel_engine/hearts/hearts.dart';

import '../../core/table/banter.dart';

/// What a trick just taken might get a word about, from the cards on the
/// table ([taken]: points this hand, this trick's included; [tricks] in a
/// hand). You are seat 0; bots don't gloat about each other.
Moment? trickMoment(TrickTaken t, {required List<int> taken, required int tricks}) {
  final me = t.player;
  // All 26: nobody saw a thing.
  if (t.number == tricks && taken[me] == Hearts.allPoints) {
    if (me != 0) return (seat: me, lines: const ['All of them, please.', 'Every last one. Thank you.']);
    return (seat: 1, lines: const ['We should have seen that.', 'All twenty-six? Rude.']);
  }
  final from = t.cards.where((c) => c.$2 == Hearts.queen).firstOrNull?.$1;
  if (from == null) return null;
  if (me != 0) {
    // Took her with their own card, or was handed her.
    return (
      seat: me,
      lines: from == me
          ? const ['I did that to myself.', 'That went well.']
          : const ['Ah. Her.', 'Lovely. Thank you.'],
    );
  }
  if (from == 0) return null;
  return (seat: from, lines: const ['She was getting heavy.', 'Yours now.', 'Look after her.']);
}
