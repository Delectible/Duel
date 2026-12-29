import 'package:flutter/material.dart';

import '../../features/friends/add_friend.dart';
import '../account/account.dart';
import '../avatars/faces.dart';
import '../theme/poke.dart';
import '../theme/sheet.dart';
import '../theme/toon.dart';
import 'coach_view.dart';
import 'mastery_view.dart';
import 'rating.dart';
import 'recap.dart';
import 'streak.dart';

export 'coach_view.dart' show ImproveTeaser, showTips;
export 'mastery_view.dart' show GameGains, MasteryTasks;

String _ordinal(int n) => switch (n) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${n}th',
};

/// The end of a game, under the result: everyone's place and score with a
/// note on how they played, your best of the game, what it did for your
/// mastery and rank, and what to work on next (into Improve your game). Writes the game down (once).
class RecapBoard extends StatelessWidget {
  const RecapBoard(this.recap, {super.key, this.teaser = true});

  final GameRecap recap;

  /// The way into Improve your game (off: the end card has it elsewhere).
  final bool teaser;

  @override
  Widget build(BuildContext context) {
    final r = recap;
    return RecordGame(
      r,
      child: Column(
        key: const Key('recap'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RunLine(r),
          StandingsHead(onTap: () => showLeaderboard(context, r.gameId, r.title, notes: r.notes)),
          for (final p in r.players)
            StandingRow(
              who: p.who,
              you: p.you,
              place: p.place,
              drawn: r.drawn,
              line: p.line,
              note: r.notesOn(p).firstOrNull,
              person: !p.bot,
            ),
          const SizedBox(height: 6),
          HighlightLine(r),
          GameGains(r),
          LearnedLine(r),
          if (teaser) ...[const SizedBox(height: 4), ImproveTeaser(r)],
        ],
      ),
    );
  }
}

/// "How it ended", and the way to the game's leaderboard.
class StandingsHead extends StatelessWidget {
  const StandingsHead({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text('How it ended', style: Toon.text(15, weight: FontWeight.w800)),
      ),
      Tappable(
        key: const Key('leaderboard'),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          child: Row(
            children: [
              Icon(Icons.leaderboard_rounded, size: 17, color: Toon.muted),
              const SizedBox(width: 4),
              Text(
                'Leaderboard',
                style: Toon.text(13.5, weight: FontWeight.w700, color: Toon.muted),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// One player's end: their place on a medal (gold, silver, bronze), face,
/// a word on their play, and their score. The winner's row stands out.
class StandingRow extends StatelessWidget {
  const StandingRow({
    super.key,
    required this.who,
    required this.you,
    required this.place,
    this.drawn = false,
    this.line = '',
    this.note,
    this.tag,
    this.quote = false,
    this.person = false,
  });

  final Persona who;
  final bool you, drawn;
  final int place;
  final String line;

  /// How they played (a [quote]: said about them, in italics).
  final String? note;
  final bool quote;

  /// Beside the name (a bot's style).
  final String? tag;

  /// Someone you can befriend.
  final bool person;

  static const _medals = [Toon.yellow, Color(0xFFD7DEE8), Color(0xFFD9A06B)];

  @override
  Widget build(BuildContext context) {
    final first = place == 1 && !drawn;
    // Large text: the score goes under the name, so both can be read.
    final under = MediaQuery.textScalerOf(context).scale(10) > 14;
    final score = Text(line, style: Toon.text(first ? 15 : 13.5, weight: FontWeight.w800));
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: first ? 7 : 5),
      decoration: BoxDecoration(
        color: first ? Toon.yellow.withValues(alpha: Toon.dark ? 0.2 : 0.35) : Toon.card,
        borderRadius: BorderRadius.circular(12),
        border: you ? Border.all(color: Toon.fg, width: 2) : null,
      ),
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 34),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: drawn || place > 3 ? null : _medals[place - 1],
              borderRadius: BorderRadius.circular(9),
              border: drawn || place > 3 ? null : Border.all(color: Toon.inkLight, width: 1.5),
            ),
            child: Text(
              drawn ? 'Draw' : _ordinal(place),
              style: Toon.text(
                13,
                weight: FontWeight.w800,
                color: drawn || place > 3 ? Toon.muted : Toon.inkLight,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Face(who, size: first ? 36 : 28),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        you ? 'You' : who.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Toon.text(first ? 16 : 14.5, weight: FontWeight.w800),
                      ),
                    ),
                    if (tag case final t?) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: Toon.paper,
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(color: Toon.line, width: 1.5),
                        ),
                        child: Text(t, style: Toon.text(11, weight: FontWeight.w700)),
                      ),
                    ],
                  ],
                ),
                if (line.isNotEmpty && under) score,
                if (note case final n?)
                  Text(
                    quote ? '“$n”' : n,
                    maxLines: quote ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(
                      12,
                      weight: FontWeight.w500,
                      color: Toon.muted,
                    ).copyWith(fontStyle: quote ? FontStyle.italic : null),
                  ),
              ],
            ),
          ),
          if (line.isNotEmpty && !under) ...[const SizedBox(width: 8), score],
          // Online: people you played with, one tap to be friends.
          if (!you && person) AddFriendButton(name: who.name, size: 20),
        ],
      ),
    );
  }
}

/// Your best of the game ([Coaching.highlight]).
class HighlightLine extends StatelessWidget {
  const HighlightLine(this.recap, {super.key});

  final GameRecap recap;

  @override
  Widget build(BuildContext context) {
    AccountScope.maybeOf(context);
    final h = recap.coaching.highlight;
    if (h == null) return const SizedBox.shrink();
    return Padding(
      key: const Key('highlight'),
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.star_rounded, color: Toon.orange, size: 24),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your highlight: ${h.title}', style: Toon.text(14, weight: FontWeight.w800)),
                Text(
                  h.text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(12.5, weight: FontWeight.w500, color: Toon.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What the Extra Hard bots have noticed about you ([GameRecap.learned]).
class LearnedLine extends StatelessWidget {
  const LearnedLine(this.recap, {super.key});

  final GameRecap recap;

  @override
  Widget build(BuildContext context) {
    final text = recap.learned;
    if (text == null) return const SizedBox.shrink();
    return Padding(
      key: const Key('learned'),
      padding: const EdgeInsets.fromLTRB(9, 2, 6, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.visibility_rounded, size: 18, color: Toon.muted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'They\'ve noticed: ${text[0].toLowerCase()}${text.substring(1)}',
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// A game's leaderboard: your record, then everyone you've played, best
/// record against you first, with what's been noticed about their play.
Future<void> showLeaderboard(
  BuildContext context,
  String gameId,
  String title, {
  GameNotes? notes,
  Color color = Toon.yellow,
}) => showToonSheet<void>(
  context,
  builder: (context) => Leaderboard(gameId: gameId, title: title, notes: notes, color: color),
);

class Leaderboard extends StatelessWidget {
  const Leaderboard({
    super.key,
    required this.gameId,
    required this.title,
    this.notes,
    this.color = Toon.yellow,
  });

  final String gameId;
  final String title;

  /// The game's, on its mastery ring.
  final Color color;
  final GameNotes? notes;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final book = account.notebook;
    final mine = book.record(gameId);
    final stats = account.stats(gameId);
    // You among them: ranked by share of games won against each other.
    final met = book.met(gameId);
    double rate(int won, int played) => played == 0 ? 0 : won / played;
    final rows = <({Persona who, bool you, int won, int played, Acquaintance? a})>[
      (who: account.persona, you: true, won: mine.won, played: mine.played, a: null),
      for (final a in met) (who: a.who, you: false, won: a.theirs, played: a.games, a: a),
    ]..sort((x, y) => rate(y.won, y.played).compareTo(rate(x.won, x.played)));
    return ListView(
      key: const Key('leaderboard sheet'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(title, style: Toon.text(22, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Stat('Played', '${mine.played}'),
            _Stat('Won', mine.played == 0 ? '0' : '${mine.won} · ${(100 * mine.won / mine.played).round()}%'),
            _Stat('Streak', '${mine.streak}'),
            _Stat('Best streak', '${mine.best}'),
            _Stat('Net', account.money(stats.net)),
          ],
        ),
        const SizedBox(height: 16),
        if (account.hasRanks && rankedGames.containsKey(gameId)) ...[
          _RankCard(gameId: gameId, rating: mine.rating),
          const SizedBox(height: 14),
        ],
        if (notes?.mastery.isNotEmpty ?? false) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
            child: MasteryTasks(gameId: gameId, notes: notes, color: color),
          ),
          const SizedBox(height: 16),
        ],
        Text('Everyone you\'ve played', style: Toon.text(18, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (met.isEmpty)
          Text(
            'Everyone you play will show up here, with how they play.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          )
        else
          for (final (i, r) in rows.indexed) _BoardRow(rank: i + 1, row: r, notes: notes),
      ],
    );
  }
}

/// Your rank in a game, in words, with where it has been.
class _RankCard extends StatelessWidget {
  const _RankCard({required this.gameId, required this.rating});

  final String gameId;
  final Rating rating;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('rank card'),
    padding: const EdgeInsets.all(12),
    decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Rank', style: Toon.text(17, weight: FontWeight.w800)),
                  Text(
                    rating.placed
                        ? '${Ratings.words(gameId, rating.shown)} · best ${rating.best}'
                        : 'Shows after ${Ratings.placing} games (${rating.games} so far)',
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ],
              ),
            ),
            if (rating.placed) RankBadge(rating, change: rating.lastChange, size: 26),
          ],
        ),
        if (rating.placed && rating.past.length > 2) ...[const SizedBox(height: 8), RankLine(rating.past)],
      ],
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: Toon.box(Toon.card, radius: 12, shadow: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
        ),
        Text(value, style: Toon.text(16, weight: FontWeight.w800)),
      ],
    ),
  );
}

class _BoardRow extends StatelessWidget {
  const _BoardRow({required this.rank, required this.row, required this.notes});

  final int rank;
  final ({Persona who, bool you, int won, int played, Acquaintance? a}) row;
  final GameNotes? notes;

  @override
  Widget build(BuildContext context) {
    final a = row.a;
    final said = a == null || notes == null ? const <String>[] : notes!.notes(a.traits, players: 4);
    return Container(
      key: ValueKey('board ${row.you ? 'you' : row.who.name}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: Toon.box(
        row.you ? Color.lerp(Toon.card, Toon.yellow, 0.35)! : Toon.card,
        radius: 14,
        shadow: 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 30,
            child: Text('$rank', style: Toon.text(16, weight: FontWeight.w800)),
          ),
          Face(row.who, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.you ? 'You' : '${row.who.name}${a != null && !a.bot ? ' (friend)' : ''}',
                  style: Toon.text(15, weight: FontWeight.w800),
                ),
                Text(
                  row.you
                      ? '${row.won} won of ${row.played}'
                      : 'Played ${a!.games} · you ${a.yours} – ${a.theirs} them',
                  style: Toon.text(12.5, weight: FontWeight.w600, color: Toon.muted),
                ),
                for (final n in said.take(3))
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('• $n', style: Toon.text(13, weight: FontWeight.w500)),
                  ),
              ],
            ),
          ),
          // A person in your party now: one tap to be friends.
          if (!row.you && a != null && !a.bot) AddFriendButton(name: row.who.name, size: 20),
        ],
      ),
    );
  }
}

/// An end card: the result on a coloured band ([face], [title],
/// [subtitle], [under]: the stake), then [board] (standings, highlight, what
/// to work on), with [buttons] always in reach at the bottom, however long
/// the rest. On its side the board goes in a column of its own on the right.
class EndCard extends StatelessWidget {
  const EndCard({
    super.key,
    required this.face,
    required this.title,
    required this.subtitle,
    required this.won,
    required this.buttons,
    this.under = const [],
    this.extra,
    this.board,
    this.teaser,
  });

  final Persona face;
  final String title, subtitle;
  final bool won;

  /// On the band, under the words.
  final List<Widget> under;

  /// Between the band and the board (BS: the awards).
  final Widget? extra;
  final Widget? board;

  /// Improve your game, when the card is [wide]: on the left, always in
  /// view (upright the board ends with it).
  final Widget? teaser;
  final Widget buttons;

  /// Two columns: on its side.
  static bool wide(BuildContext context) {
    final s = MediaQuery.sizeOf(context);
    return s.width > s.height;
  }

  /// The widest it gets: wider on its side with a board beside.
  static double maxWidth(BuildContext context, {required bool board}) => board && wide(context) ? 820 : 420;

  @override
  Widget build(BuildContext context) {
    final s = MediaQuery.sizeOf(context);
    final wide = EndCard.wide(context) && board != null;
    final low = s.height < 700;
    final bg = won ? Toon.yellow : Toon.card;
    final fg = won ? Toon.inkLight : Toon.fg;
    final band = Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          bottom: BorderSide(color: Toon.ink, width: Toon.outline),
        ),
      ),
      padding: EdgeInsets.fromLTRB(16, low ? 10 : 14, 16, low ? 10 : 12),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: fg),
        child: Column(
          children: [
            Row(
              children: [
                Poke.child(child: Face(face, size: low ? 56 : 68)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        key: const Key('over title'),
                        style: Toon.text(26, weight: FontWeight.w800, color: fg).copyWith(height: 1.05),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: Toon.text(14.5, weight: FontWeight.w600, color: fg),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            ...under,
          ],
        ),
      ),
    );
    const side = EdgeInsets.fromLTRB(14, 12, 14, 12);
    final foot = Padding(padding: const EdgeInsets.fromLTRB(14, 10, 14, 14), child: buttons);

    Widget scroll(Widget child, {EdgeInsets padding = side}) => Flexible(
      child: SingleChildScrollView(padding: padding, child: child),
    );
    final line = Container(height: 2, color: Toon.line);
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: Toon.box(Toon.paper),
      // Inside the outline, so the band's corners don't cover it.
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Toon.radius - Toon.outline),
        child: wide
            ? Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: SingleChildScrollView(
                            child: Column(
                              children: [
                                band,
                                if (extra case final e?) Padding(padding: side.copyWith(bottom: 0), child: e),
                                if (teaser case final t?)
                                  Padding(padding: side.copyWith(bottom: 0), child: t),
                              ],
                            ),
                          ),
                        ),
                        foot,
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(padding: side, child: board),
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  band,
                  if (extra != null || board != null) ...[
                    scroll(
                      Column(
                        children: [
                          ?extra,
                          if (extra != null && board != null) const SizedBox(height: 12),
                          ?board,
                        ],
                      ),
                    ),
                    line,
                  ],
                  foot,
                ],
              ),
      ),
    );
  }
}

/// An end card's two buttons: on again (the one to press), and the quiet
/// way out. [again] null: only the way out.
class EndButtons extends StatelessWidget {
  const EndButtons({
    super.key,
    required this.onLeave,
    required this.leaveLabel,
    required this.onAgain,
    this.again,
  });

  final VoidCallback onLeave;
  final String leaveLabel;

  /// Null greys it out (online: waiting for the others).
  final VoidCallback? onAgain;
  final String? again;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        flex: 2,
        child: ToonButton(
          key: const Key('over leave'),
          color: Toon.card,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
          onPressed: onLeave,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(leaveLabel, maxLines: 1, style: Toon.text(15)),
          ),
        ),
      ),
      if (again case final label?) ...[
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: ToonButton(
            key: const Key('again'),
            color: Toon.green,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            onPressed: onAgain,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1, style: Toon.text(19, weight: FontWeight.w800)),
            ),
          ),
        ),
      ],
    ],
  );
}

/// Writes [recap] down once it's shown.
class RecordGame extends StatefulWidget {
  const RecordGame(this.recap, {super.key, required this.child});

  final GameRecap? recap;
  final Widget child;

  @override
  State<RecordGame> createState() => _RecordGameState();
}

class _RecordGameState extends State<RecordGame> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = widget.recap, account = AccountScope.maybeRead(context);
    if (r == null || account == null || r.earned != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) account.recordGame(r);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
