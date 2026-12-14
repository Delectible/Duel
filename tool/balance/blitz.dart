// ignore_for_file: avoid_print
// Bot balance for Blitz. dart run tool/balance/blitz.dart [games] [wars]
import 'package:duel_engine/blitz/blitz.dart';
import 'package:duel_engine/blitz/blitz_bot.dart';

import 'common.dart';

void main(List<String> args) {
  final wars = args.contains('wars');
  runBalance('Blitz${wars ? ' (wars on)' : ' (wars off)'}', (levels, first, rng) {
    final g = Blitz(players: levels.length, rng: rng, wars: wars, first: first);
    final bots = [for (final d in levels) BlitzBot(difficulty: d, rng: rng)];
    while (!g.isOver) {
      g.apply(bots[g.turn].decide(g, g.turn));
    }
    final won = g.events.whereType<Won>().last;
    return (winners: [g.winner!], length: g.turns, stalled: won.stalled);
  }, maxPlayers: 6, games: gamesArg(args, 4000));
}
