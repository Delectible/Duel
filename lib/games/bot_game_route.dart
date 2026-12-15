import 'package:flutter/material.dart';

import 'package:duel_engine/difficulty.dart';

import '../core/account/account.dart';
import '../core/account/stake.dart';
import '../core/online/doing.dart';
import '../core/session/bot_game_save.dart';
import '../core/session/play_setup.dart';
import '../core/session/seats.dart';
import 'catalog.dart';

/// A bot game's screen as the preview opens it (Play!) and as launch
/// reopens it: the seat it holds, what you're doing, and its
/// [BotGameSlot] (saved after every move; [resume] picks a saved one up).
Widget botGameScreen(
  GameInfo game,
  PlaySetup setup,
  StakeTicket ticket,
  int? choice, {
  Map<String, Object?>? resume,
}) => DoingMark(
  doing: DoingNow('bot', game: game.id),
  child: SeatHolder(
    seat: HeldSeat(
      name: 'your ${game.name} game',
      cost: () => leaveCost(ticket.latest),
      leave: () async => ticket.latest.forfeit(),
    ),
    child: BotGameScope(
      slot: BotGameSlot(
        account: ticket.account,
        game: game.id,
        bots: setup.botCount,
        difficulty: setup.difficulty,
        choice: choice,
        resume: resume,
      ),
      child: game.open!(setup, ticket, choice),
    ),
  ),
);

/// Launch: the bot game left mid-way (the app closed, the page reloaded)
/// opens again where it was, its stake still riding. Null if there's none
/// (or it can't be read: then it's dropped).
Widget? savedBotGame(Account account) {
  final save = account.botGame;
  if (save == null) return null;
  final game = games.where((g) => g.id == save['game'] && g.open != null).firstOrNull;
  final data = (save['data'] as Map?)?.cast<String, Object?>();
  final bots = save['bots'], stake = save['stake'], opponents = save['opponents'];
  final difficulty = Difficulty.values.asNameMap()[save['difficulty']];
  if (game == null || data == null || bots is! int || stake is! int || opponents is! int || difficulty == null) {
    account.saveBotGame(null);
    return null;
  }
  final setup = PlaySetup()
    ..botCount = bots
    ..difficulty = difficulty;
  // The stake was taken when the game began: it isn't taken again.
  final ticket = StakeTicket(
    account: account,
    gameId: game.id,
    stake: stake,
    opponents: opponents,
    difficulty: difficulty,
  );
  return botGameScreen(game, setup, ticket, save['choice'] as int?, resume: data);
}

/// Opens [savedBotGame] over home, if there is one.
void reopenBotGame(BuildContext context) {
  final screen = savedBotGame(AccountScope.read(context));
  if (screen == null) return;
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
}
