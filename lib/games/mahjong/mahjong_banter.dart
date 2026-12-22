import 'dart:math';

import 'package:duel_engine/mahjong/mahjong.dart';

import '../../core/table/banter.dart';

/// What [e] might get a word about: discards, swaps and wins, all of which
/// happen face up. [scores]: as they stand after it. You are seat 0.
Moment? mahjongMoment(MjEvent e, {required List<int> scores}) => switch (e) {
  Exchanged(player: 0, :final seat) when seat != 0 => (
    seat: seat,
    lines: const ['I was using that.', 'That joker had a home.'],
  ),
  Discarded(player: 0, :final tile) when isJoker(tile) => (
    seat: 1,
    lines: const ['A joker. Just like that.'],
  ),
  Won(player: 0, :final result) => _youWon(result, scores),
  WallGame() => (seat: 2, lines: const ['All that, and nobody won.', 'The wall wins again.']),
  _ => null,
};

Moment _youWon(HandResult r, List<int> scores) {
  final before = [for (var p = 0; p < 4; p++) scores[p] - r.payments[p]];
  final top = before.skip(1).reduce(max);
  // From last to first in one hand.
  if (before.skip(1).every((s) => s > before[0]) && scores.skip(1).every((s) => s < scores[0])) {
    return (seat: before.indexOf(top, 1), lines: const ['You were last a minute ago.']);
  }
  final from = r.from;
  if (from != null && from != 0) {
    return (seat: from, lines: const ['That was my tile.', 'I had to throw something.']);
  }
  return (seat: 2, lines: const ['Straight off the wall. Naturally.']);
}
