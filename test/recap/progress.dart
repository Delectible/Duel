import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/debug/developer.dart';
import 'package:duel/core/recap/mastery.dart';
import 'package:duel/core/recap/rating.dart';
import 'package:duel/core/recap/recap.dart';
import 'package:duel/core/store/gameplay.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel_engine/difficulty.dart';

/// Someone who has played for a while: six games at different stages of
/// their mastery (one done, one just begun). [ranks]: bought too.
Account seasoned({bool ranks = false}) {
  final a = Account()
    ..setBalance(30000)
    ..name = 'Luca';
  if (ranks) {
    Developer.grantAll.value = true;
    a.buyGameplay(rankings);
    Developer.grantAll.value = false;
  }
  for (final (id, layer, done, played, won, net, games, value) in [
    ('spades', 3, [3, 1, 2], 41, 24, 1250, 41, 1184.0),
    ('hearts', 6, [1, 0, 2], 58, 21, -430, 58, 1262.0),
    ('gofish', 1, [1, 0, 2], 9, 5, 60, 9, 1090.0),
    ('crazy8', 10, [0, 0, 0], 212, 98, 12480, 212, 1395.0),
    ('blitz', 0, [1, 3, 0], 1, 0, 0, 1, 972.0),
    ('mahjong', 8, [2, 1, 1], 34, 12, 3310, 34, 1301.0),
  ]) {
    a.stats(id)
      ..played = played
      ..won = won
      ..net = net;
    a.notebook.record(id)
      ..played = played
      ..won = won
      ..mastery = Mastery(layer: layer, done: [...done])
      ..rating = Rating(
        value: value,
        games: games,
        best: value.round() + 20,
        past: [for (var i = 11; i >= 0; i--) value.round() - i * 9 + (i % 3) * 14],
      );
  }
  return a;
}

GameInfo gameOf(String id) => games.firstWhere((g) => g.id == id);

/// A won game of [id] against three bots, by its own notes.
GameRecap wonGame(String id, {Traits traits = const {}, bool won = true}) => GameRecap(
  gameId: id,
  title: gameOf(id).name,
  difficulty: Difficulty.hard,
  notes: gameOf(id).notes,
  players: [
    RecapPlayer(
      who: const Persona.you(),
      place: won ? 1 : 4,
      line: '12 pts',
      traits: traits,
      you: true,
      bot: false,
    ),
    for (final (i, n) in ['Bea', 'Gus', 'Mo'].indexed)
      RecapPlayer(who: Persona.bot(n, Look.cap), place: won ? i + 2 : i + 1, line: '${20 + i * 9} pts'),
  ],
);
