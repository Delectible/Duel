// ignore_for_file: avoid_print
// Bot balance for Sunk. dart run tool/balance/sunk.dart [games]
import 'package:duel_engine/sunk/sunk.dart';
import 'package:duel_engine/sunk/sunk_bot.dart';

import 'common.dart';

void main(List<String> args) {
  runBalance('Sunk', (levels, first, rng) {
    final n = levels.length;
    final g = SunkGame(players: n, sea: sunkDeck()..shuffle(rng), first: first)..reshuffle = (c) => c.shuffle(rng);
    final bots = [
      for (var p = 0; p < n; p++)
        SunkBot(me: p, difficulty: levels[p], style: SunkStyle.values[rng.nextInt(3)], rng: rng),
    ];
    var guard = 0;
    while (guard++ < 5000 && !g.isOver) {
      sunkPlay(g, bots[g.turn].decide(g));
    }
    if (!g.isOver) return (winners: <int>[], length: g.round, stalled: true);
    return (winners: g.winners, length: g.round, stalled: false);
  }, maxPlayers: 6, games: gamesArg(args, 4000));
}
