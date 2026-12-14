// ignore_for_file: avoid_print
// Bot balance for BS. dart run tool/balance/bs.dart [games]
import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';

import 'common.dart';

void main(List<String> args) {
  runBalance('BS', (levels, first, rng) {
    final n = levels.length;
    final g = BsGame.deal(n, BsGame.shuffled(rng), first: first);
    final bots = [
      for (var p = 0; p < n; p++) BsBot(me: p, difficulty: levels[p], style: BsStyle.values[rng.nextInt(3)], rng: rng),
    ];
    var guard = 0;
    while (!g.isOver && guard++ < 3000) {
      if (g.phase == BsPhase.play) {
        g.play(g.turn, bots[g.turn].play(g));
      } else {
        // Same answer loop as tool/bs/simulate.dart.
        for (final p in g.waitingOn) {
          final yes = bots[p].call(g);
          if (g.phase != BsPhase.answer) break;
          g.answer(p, call: yes);
          if (g.phase != BsPhase.answer) break;
        }
      }
    }
    if (!g.isOver) return (winners: <int>[], length: g.plays, stalled: true);
    return (winners: [g.winner!], length: g.plays, stalled: false);
  }, maxPlayers: 6, games: gamesArg(args, 3000));
}
