// ignore_for_file: avoid_print
// Bot balance for Goofspiel. dart run tool/balance/goofspiel.dart [games]
import 'package:duel_engine/goofspiel/goofspiel.dart';
import 'package:duel_engine/goofspiel/gops_bot.dart';

import 'common.dart';

void main(List<String> args) {
  runBalance('Goofspiel', (levels, first, rng) {
    final n = levels.length;
    final g = Goofspiel(players: n, rng: rng);
    final bots = [for (var p = 0; p < n; p++) GopsBot(me: p, difficulty: levels[p], rng: rng)];
    var rounds = 0;
    while (!g.isOver) {
      // Everyone decides before anyone's bid is in (bids are secret).
      final bids = [for (final b in bots) b.decide(g)];
      for (var p = 0; p < n; p++) {
        g.bid(p, bids[p]);
      }
      rounds++;
    }
    return (winners: g.winners, length: rounds, stalled: false);
  }, maxPlayers: 3, games: gamesArg(args, 6000), hasFirst: false);
}
