import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';

import '../../features/friends/add_friend.dart';
import '../account/account.dart';
import '../avatars/faces.dart';
import '../theme/desktop.dart';
import '../theme/sheet.dart';
import '../theme/toon.dart';
import 'mastery_view.dart';
import 'rating.dart';
import 'recap.dart';

/// The game a face is tapped in.
class TableInfo {
  const TableInfo({
    required this.gameId,
    required this.title,
    required this.notes,
    this.difficulty,
    this.color = Toon.yellow,
  });

  final String gameId, title;
  final GameNotes? notes;

  /// The bots' level (null: nobody here is a bot of yours).
  final Difficulty? difficulty;
  final Color color;
}

/// A face at a table: a tap says who it is ([showPlayerCard]). [child] is
/// the seat as it was; its look doesn't change.
class PlayerTap extends StatelessWidget {
  const PlayerTap({
    super.key,
    required this.table,
    required this.who,
    required this.child,
    this.you = false,
    this.bot = true,
    this.level,
    this.on = true,
    this.behavior = HitTestBehavior.opaque,
  });

  final TableInfo table;
  final Persona who;
  final bool you, bot;

  /// This bot's own level, where they differ.
  final Difficulty? level;

  /// Off while a tap on this seat means something else (choosing them).
  final bool on;

  /// [HitTestBehavior.deferToChild]: only what's drawn, for a seat with
  /// something to tap showing between its parts.
  final HitTestBehavior behavior;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    button: on ? true : null,
    label: !on
        ? null
        : you
        ? 'You'
        : 'About ${who.name}',
    // (Not `.clickable`: that lets a tap through to what's around it.)
    child: MouseRegion(
      cursor: on ? SystemMouseCursors.click : MouseCursor.defer,
      hitTestBehavior: behavior,
      child: GestureDetector(
        behavior: behavior,
        onTap: on
            ? () => showPlayerCard(context, table: table, who: who, you: you, bot: bot, level: level)
            : null,
        child: child,
      ),
    ),
  );
}

/// Who's at the table: their face, their rank (once ranks are yours), how
/// it stands between you and how they play. On yourself: your tasks.
Future<void> showPlayerCard(
  BuildContext context, {
  required TableInfo table,
  required Persona who,
  bool you = false,
  bool bot = true,
  Difficulty? level,
}) => showToonSheet<void>(
  context,
  fit: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: PlayerCard(table: table, who: who, you: you, bot: bot, level: level),
    ),
  ),
);

class PlayerCard extends StatelessWidget {
  const PlayerCard({
    super.key,
    required this.table,
    required this.who,
    this.you = false,
    this.bot = true,
    this.level,
  });

  final TableInfo table;
  final Persona who;
  final bool you, bot;
  final Difficulty? level;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final book = account.notebook, id = table.gameId;
    final mine = book.record(id);
    final d = level ?? table.difficulty;
    final met = you ? null : book.met(id).where((a) => a.who.name == who.name && a.bot == bot).firstOrNull;
    // Extra Hard: what you've noticed about them stays in your head.
    final blind = !you && bot && d == Difficulty.extraHard;
    final notes = table.notes;
    final said = blind || notes == null
        ? const <String>[]
        : notes.notes(you ? mine.traits : met?.traits ?? const {}, players: 4);
    return Column(
      key: const Key('player card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Face(who, size: 60),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    you ? account.name : who.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(23, weight: FontWeight.w800),
                  ),
                  Text(
                    you
                        ? '${mine.won} won of ${mine.played} at ${table.title}'
                        : met == null
                        ? '${bot ? '${d == null ? 'A' : d.label} bot' : 'Playing online'} · your first game together'
                        : '${bot ? '${d == null ? 'A' : d.label} bot · you' : 'You'} ${met.yours} – ${met.theirs} them, '
                              '${met.games} played',
                    style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ],
              ),
            ),
            if (!you && !bot) AddFriendButton(name: who.name, size: 24),
          ],
        ),
        if (account.hasRanks && rankedGames.containsKey(id)) ...[
          const SizedBox(height: 12),
          RankPanel(gameId: id, who: who, rating: you ? mine.rating : null, bot: bot, level: d),
        ],
        if (you && notes != null && notes.mastery.isNotEmpty) ...[
          const SizedBox(height: 14),
          MasteryTasks(gameId: id, notes: notes, color: table.color),
        ],
        if (blind) ...[
          const SizedBox(height: 14),
          const NoHelpNote('At Extra Hard you keep your own notes on people.'),
        ] else if (said.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(you ? 'How you play' : 'How they play', style: Toon.text(16, weight: FontWeight.w800)),
          for (final n in said.take(4))
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('• $n', style: Toon.text(14, weight: FontWeight.w500)),
            ),
        ],
      ],
    );
  }
}

/// Someone's rank in a game, as the player card shows it (poker's read card
/// too).
class RankPanel extends StatelessWidget {
  const RankPanel({
    super.key,
    required this.gameId,
    required this.who,
    required this.rating,
    required this.bot,
    required this.level,
  });

  final String gameId;
  final Persona who;

  /// Yours; null for someone else.
  final Rating? rating;
  final bool bot;
  final Difficulty? level;

  @override
  Widget build(BuildContext context) {
    final r = rating;
    final theirs = r != null
        ? null
        : bot
        ? Ratings.bot(gameId, level ?? Difficulty.normal)
        : who.avatar.ranks[gameId];
    final number = r != null ? (r.placed ? r.shown : null) : theirs;
    return Container(
      key: const Key('player rank'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
      child: Row(
        children: [
          const Icon(Icons.trending_up_rounded, color: Toon.teal, size: 26),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Rank', style: Toon.text(14, weight: FontWeight.w800)),
                Text(
                  number != null
                      ? Ratings.words(gameId, number)
                      : r != null
                      ? 'Shows after ${Ratings.placing} games (${r.games} so far)'
                      : 'Not shown',
                  style: Toon.text(12.5, weight: FontWeight.w500, color: Toon.muted),
                ),
              ],
            ),
          ),
          TextCap(
            max: 1.4,
            child: Text(number == null ? '–' : '$number', style: Toon.text(24, weight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

/// The quiet line where help would have been: odds, reads and advice are
/// off at Extra Hard.
class NoHelpNote extends StatelessWidget {
  const NoHelpNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    key: const Key('no help note'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.visibility_off_rounded, size: 17, color: Toon.muted),
      const SizedBox(width: 7),
      Flexible(
        child: Text(
          text,
          style: Toon.text(13.5, weight: FontWeight.w500, color: Toon.muted),
        ),
      ),
    ],
  );
}
