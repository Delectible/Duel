import 'dart:math';

import 'package:flutter/widgets.dart';

import 'package:duel_engine/difficulty.dart';

import '../account/account.dart';
import '../account/stake.dart';
import '../avatars/faces.dart';

/// A bot game's controller that can be picked up again after the app
/// closes: [snapshot] is everything needed to rebuild the table where it
/// is (most games: the engine's seed and every move so far, replayed
/// through the same engine; the controller takes it back as `saved`).
abstract interface class Resumable implements Listenable {
  /// Changes whenever there's something new worth saving (a move).
  int get saveMark;

  /// The game so far, or null when there's nothing to keep (it's over).
  Map<String, Object?>? snapshot();
}

/// The engine's own seed for a new game (deals and shuffles come from it
/// alone, so replaying the moves deals the same cards). A literal bound:
/// shifts are 32-bit on the web.
int newSeed(Random rng) => rng.nextInt(0x7fffffff);

/// A player at the table, as a save keeps them.
Map<String, Object?> personaToJson(Persona p) => {
  'name': p.name,
  'look': p.look.name,
  'face': p.avatar.toJson(),
};

Persona personaFromJson(Object? j) {
  final e = (j! as Map).cast<String, Object?>();
  return Persona(
    name: '${e['name']}',
    look: Look.values.asNameMap()[e['look']] ?? Look.cap,
    avatar: Avatar.fromJson((e['face']! as Map).cast<String, dynamic>()),
  );
}

/// The players at the table, as a save keeps them.
List<Map<String, Object?>> personasToJson(List<Persona> personas) => [
  for (final p in personas) personaToJson(p),
];

/// [personasToJson] read back; seat 0 is always [you] (this device's face).
List<Persona> personasFromJson(Object? j, Persona you) => [
  for (final (i, e) in ((j as List?) ?? const []).indexed) i == 0 ? you : personaFromJson(e),
];

/// The moves of a saved game ([Resumable.snapshot]'s `moves`).
List<Map<String, Object?>> movesOf(Map<String, Object?> saved) => [
  for (final m in (saved['moves'] as List?) ?? const []) (m as Map).cast<String, Object?>(),
];

/// One bot game's place in [Account.botGame]: the game, how it was set up
/// (bots, difficulty, the preview's choice), its stake and the game so far.
/// The screen takes the saved game once ([take]) and [follow]s its
/// controller, saving after every move until the stake is settled.
class BotGameSlot {
  BotGameSlot({
    required this.account,
    required this.game,
    required this.bots,
    required this.difficulty,
    this.choice,
    this._resume,
  });

  final Account account;
  final String game;
  final int bots;
  final Difficulty difficulty;
  final int? choice;

  /// The saved game to pick up (named `resume`).
  Map<String, Object?>? _resume;

  /// The game to pick up again (once: Play again starts fresh).
  Map<String, Object?>? take() {
    final r = _resume;
    _resume = null;
    return r;
  }

  Resumable? _c;
  StakeTicket Function()? _ticket;
  int? _mark;

  /// Saves [c]'s game after every move while [ticket]'s stake is open.
  void follow(Resumable c, StakeTicket Function() ticket) {
    _c?.removeListener(_changed);
    _c = c..addListener(_changed);
    _ticket = ticket;
    _mark = null;
  }

  void _changed() {
    final c = _c, ticket = _ticket?.call();
    if (c == null || ticket == null || ticket.settled) return;
    if (c.saveMark == _mark) return;
    _mark = c.saveMark;
    final data = c.snapshot();
    if (data != null) keep(ticket, data);
  }

  /// Saves the game as it stands now ([data]), unless [ticket] is settled.
  /// ([follow] does this after every move; a game that saves at its own
  /// moments, like Hold'em between hands, calls it itself.)
  void keep(StakeTicket ticket, Map<String, Object?> data) {
    if (ticket.settled) return;
    account.moved();
    account.saveBotGame({
      'game': game,
      'bots': bots,
      'difficulty': difficulty.name,
      'choice': ?choice,
      'stake': ticket.stake,
      'opponents': ticket.opponents,
      'data': data,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// The screen's gone.
  void stop() {
    _c?.removeListener(_changed);
    _c = null;
  }

  /// The slot of the screen being built in [context] (null: not a bot game
  /// from the preview, e.g. a test building the screen by itself).
  static BotGameSlot? of(BuildContext context) => context.getInheritedWidgetOfExactType<BotGameScope>()?.slot;
}

/// Puts a [BotGameSlot] above a bot game's screen.
class BotGameScope extends InheritedWidget {
  const BotGameScope({super.key, required this.slot, required super.child});

  final BotGameSlot slot;

  @override
  bool updateShouldNotify(BotGameScope oldWidget) => slot != oldWidget.slot;
}
