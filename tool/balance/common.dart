// ignore_for_file: avoid_print
// Shared bits for the bot balance harnesses in tool/balance/.
import 'dart:math';

import 'package:duel_engine/difficulty.dart';

/// One finished game: who won (ties share the win), how long it ran, and
/// whether it was cut short (stalled / stuck).
typedef Outcome = ({List<int> winners, int length, bool stalled});

/// Plays one game with [levels] per seat, seat [first] starting.
typedef PlayFn = Outcome Function(List<Difficulty> levels, int first, Random rng);

const _e = Difficulty.easy, _n = Difficulty.normal, _h = Difficulty.hard;

String _l(Difficulty d) => d.name[0].toUpperCase();

/// Seat 0's share of wins (ties split), plus draw rate, avg length, stalls.
({double win, double draws, double length, int stalled}) measure(
  PlayFn play,
  List<Difficulty> Function(int i) levels,
  int Function(int i, int n) first,
  int n,
  int games,
  Random rng, {
  int seat = 0,
}) {
  var win = 0.0, draws = 0, len = 0, stalled = 0;
  for (var i = 0; i < games; i++) {
    final o = play(levels(i), first(i, n), rng);
    if (o.winners.contains(seat)) win += 1 / o.winners.length;
    if (o.winners.length > 1) draws++;
    len += o.length;
    if (o.stalled) stalled++;
  }
  return (win: win / games, draws: draws / games, length: len / games, stalled: stalled);
}

String _pct(double x) => '${(100 * x).toStringAsFixed(1)}%';

/// Runs the standard balance tables for one game.
void runBalance(String name, PlayFn play, {required int maxPlayers, required int games, bool hasFirst = true}) {
  final rng = Random(2026);
  final counts = {2, maxPlayers}.toList();
  int randomFirst(int i, int n) => rng.nextInt(n);
  print('== $name  ($games games per row; 95% CI about ±${(100 * 1.96 * sqrt(0.25 / games)).toStringAsFixed(1)}%)');
  String row(String label, int n, ({double win, double draws, double length, int stalled}) r) =>
      '  ${label.padRight(22)} n=$n  win ${_pct(r.win).padLeft(6)}  fair ${_pct(1 / n).padLeft(6)}  '
      'x${(r.win * n).toStringAsFixed(2)}  draws ${_pct(r.draws)}  len ${r.length.toStringAsFixed(1)}'
      '${r.stalled > 0 ? '  stalled ${r.stalled}' : ''}';
  print('-- 1/2. seat 0 (stand-in) vs all opponents at a level, random starter');
  for (final me in [_n, _e]) {
    for (final opp in me == _n ? [_e, _n, _h] : [_e, _n]) {
      for (final n in counts) {
        final r = measure(play, (_) => [me, for (var p = 1; p < n; p++) opp], randomFirst, n, games, rng);
        print(row('${_l(me)} vs ${_l(opp)}x${n - 1}', n, r));
      }
    }
  }
  print('-- 3. head to head, 2 players, starter alternates (win = first-named)');
  for (final (a, b) in [(_e, _n), (_n, _h), (_e, _h)]) {
    final r = measure(play, (_) => [a, b], (i, _) => i % 2, 2, games, rng);
    print(row('${_l(a)} vs ${_l(b)}', 2, r));
  }
  print('-- 4. seat / first-move advantage, all Normal (win = the starting seat)');
  for (final n in counts) {
    final r = measure(play, (_) => List.filled(n, _n), (_, _) => 0, n, games, rng);
    print(row(hasFirst ? 'starter, all N' : 'seat 0, all N (no starter)', n, r));
  }
  if (maxPlayers > 2) {
    // The last seat to act (right of the starter).
    final n = maxPlayers;
    final r = measure(play, (_) => List.filled(n, _n), (_, _) => 0, n, games, rng, seat: n - 1);
    print(row('last seat, all N', n, r));
  }
}

int gamesArg(List<String> args, int fallback) =>
    args.where((a) => int.tryParse(a) != null).map(int.parse).firstOrNull ?? fallback;
