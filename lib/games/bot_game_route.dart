import 'package:flutter/material.dart';

import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/poker/cash.dart';

import '../core/account/account.dart';
import '../core/account/stake.dart';
import '../core/online/doing.dart';
import '../core/session/bot_game_save.dart';
import '../core/session/play_setup.dart';
import '../core/session/seats.dart';
import 'blackjack/ui/bj_lobby.dart';
import 'catalog.dart';
import 'poker/lounge/cash_lobby.dart';
import 'poker/ui/cash_screen.dart';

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
  // A local table: back in your seat (Blackjack through the floor, so
  // leaving shows how the session went).
  if (save['game'] == 'blackjack') {
    // A casino table by id, or the home table with its setup and chips.
    final home = (save['home'] as Map?)?.cast<String, Object?>();
    final known = home == null
        ? BjTable.byId('${save['table']}') != null
        : HomeSetup.fromJson(home) != null && save['chips'] is int;
    if (!known) return _drop(account);
    return DoingMark(
      doing: const DoingNow('bj', game: 'blackjack'),
      child: BjLobby(resume: save),
    );
  }
  if (save['game'] == 'cash') {
    final stake = CashStake.values.asNameMap()[save['stake']];
    final chips = account.cashTableChips;
    if (stake == null || chips == null) return _drop(account);
    // The chips you had after the last hand, at that stake's table as it
    // is now.
    final table = LocalCashTables.table(stake, DateTime.now().millisecondsSinceEpoch);
    return DoingMark(
      doing: DoingNow('cash', game: 'holdem', id: stake.name),
      child: CashScreen(table: table, buyIn: chips),
    );
  }
  final game = games.where((g) => g.id == save['game'] && g.open != null).firstOrNull;
  final data = (save['data'] as Map?)?.cast<String, Object?>();
  final bots = save['bots'], stake = save['stake'], opponents = save['opponents'];
  final difficulty = Difficulty.values.asNameMap()[save['difficulty']];
  if (game == null ||
      data == null ||
      bots is! int ||
      stake is! int ||
      opponents is! int ||
      difficulty == null) {
    return _drop(account);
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

/// A save that can't be picked up: dropped (cash chips go back).
Widget? _drop(Account account) {
  account.saveBotGame(null);
  if (account.cashTableChips case final chips?) account.cashOut(chips);
  return null;
}

/// Opens [savedBotGame] over home, if there is one.
void reopenBotGame(BuildContext context) {
  final screen = savedBotGame(AccountScope.read(context));
  if (screen == null) return;
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
}

/// Back into the game of [gameId] you kept for later.
void openKept(BuildContext context, String gameId) {
  final account = AccountScope.read(context);
  // Another one still open (the app closed on it, and it never came back
  // up): on the shelf with it first.
  if (account.botGame?['game'] case final String other when other != gameId) account.keepBotGame(other);
  if (account.takeUpKept(gameId)) reopenBotGame(context);
}

/// Where a kept game stands, for the button that opens it again: who
/// you're up against and what's riding on it.
String keptLine(Account account, Map<String, Object?> save) {
  final bots = save['bots'] as int? ?? 1, stake = save['stake'] as int? ?? 0;
  final level = Difficulty.values.asNameMap()[save['difficulty']]?.label;
  return '${bots == 1 ? '1 bot' : '$bots bots'}${level == null ? '' : ' · $level'}'
      '${stake > 0 ? ' · ${account.money(stake)} riding' : ''}';
}
