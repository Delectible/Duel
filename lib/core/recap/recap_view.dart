import 'package:flutter/material.dart';

import '../../features/friends/add_friend.dart';
import '../account/account.dart';
import '../avatars/faces.dart';
import '../theme/sheet.dart';
import '../theme/toon.dart';
import 'recap.dart';
import 'streak.dart';

String _ordinal(int n) => switch (n) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${n}th',
};

/// The end of a game, under the result: everyone's place and line with a
/// note on how they played, feats earned, and buttons for Improve your
/// game and the game's leaderboard. Writes the game down (once).
class RecapBoard extends StatefulWidget {
  const RecapBoard(this.recap, {super.key});

  final GameRecap recap;

  @override
  State<RecapBoard> createState() => _RecapBoardState();
}

class _RecapBoardState extends State<RecapBoard> {
  List<GameFeat> _earned = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // After this frame: writing it down changes the account, which
    // rebuilds whoever's listening.
    final account = AccountScope.maybeRead(context);
    if (account == null) return;
    if (widget.recap.earned == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _earned = account.recordGame(widget.recap));
      });
    } else {
      _earned = widget.recap.earned!;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recap;
    final account = AccountScope.maybeOf(context);
    return Column(
      key: const Key('recap'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RunLine(r),
        for (final p in r.players) _Row(p, notes: r.notesOn(p), drawn: r.drawn),
        for (final f in _earned)
          Container(
            key: ValueKey('feat ${f.id}'),
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: Toon.box(Toon.yellow, radius: 12, shadow: 2),
            child: Row(
              children: [
                const Icon(Icons.emoji_events_rounded, color: Toon.inkLight, size: 20),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    f.title,
                    style: Toon.text(14, weight: FontWeight.w800, color: Toon.inkLight),
                  ),
                ),
                Text(
                  '+${account?.money(f.reward) ?? f.reward}',
                  style: Toon.text(14, weight: FontWeight.w800, color: Toon.inkLight),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ToonButton(
                key: const Key('improve'),
                color: Toon.card,
                radius: 12,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                onPressed: () => showTips(context, r),
                child: FittedBox(
                  child: Row(
                    children: [
                      const Icon(Icons.lightbulb_rounded, size: 18),
                      const SizedBox(width: 4),
                      Text('Improve your game', style: Toon.text(14, weight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ToonButton(
                key: const Key('leaderboard'),
                color: Toon.card,
                radius: 12,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                onPressed: () => showLeaderboard(context, r.gameId, r.title, notes: r.notes),
                child: FittedBox(
                  child: Row(
                    children: [
                      const Icon(Icons.leaderboard_rounded, size: 18),
                      const SizedBox(width: 4),
                      Text('Leaderboard', style: Toon.text(14, weight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.p, {required this.notes, this.drawn = false});

  final RecapPlayer p;
  final bool drawn;
  final List<String> notes;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 4),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: p.you ? Toon.yellow.withValues(alpha: 0.25) : Toon.card,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(drawn ? 'Draw' : _ordinal(p.place), style: Toon.text(14, weight: FontWeight.w800)),
        ),
        Face(p.who, size: 28),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.you ? 'You' : p.who.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Toon.text(14, weight: FontWeight.w700),
              ),
              if (notes.isNotEmpty)
                Text(
                  notes.first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(12, weight: FontWeight.w500, color: Toon.muted),
                ),
            ],
          ),
        ),
        if (p.line.isNotEmpty) ...[
          const SizedBox(width: 6),
          Text(p.line, style: Toon.text(13, weight: FontWeight.w700)),
        ],
        // Online: people you played with, one tap to be friends.
        if (!p.you && !p.bot) AddFriendButton(name: p.who.name, size: 20),
      ],
    ),
  );
}

Widget _tipCard(CoachTip t) => Container(
  margin: const EdgeInsets.only(bottom: 10),
  padding: const EdgeInsets.all(12),
  decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(
        t.good ? Icons.thumb_up_alt_rounded : Icons.lightbulb_rounded,
        color: t.good ? Toon.green : Toon.orange,
        size: 26,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.title, style: Toon.text(16, weight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(t.text, style: Toon.text(13.5, weight: FontWeight.w500)),
          ],
        ),
      ),
    ],
  ),
);

/// Improve your game: this game's tips, then what your games so far say.
Future<void> showTips(BuildContext context, GameRecap r) {
  final now = r.tips;
  final record = AccountScope.maybeRead(context)?.notebook.record(r.gameId) ?? PlayRecord();
  final me = r.you;
  final overall = me == null || r.notes == null || record.played < 3
      ? const <CoachTip>[]
      : r.notes!
            .tips(record.traits, players: r.size, won: record.won * 2 >= record.played)
            .where((t) => !now.any((n) => n.title == t.title))
            .toList();
  return showToonSheet<void>(
    context,
    height: 0.7,
    builder: (context) => ListView(
      key: const Key('tips'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text('Improve your game', style: Toon.text(22, weight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          now.isEmpty && overall.isEmpty
              ? 'Play a few more games and there\'ll be tips here.'
              : 'From this game.',
          style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
        ),
        const SizedBox(height: 12),
        for (final t in now) _tipCard(t),
        if (overall.isNotEmpty) ...[
          Text(
            'Over your ${record.played} games',
            style: Toon.text(15, weight: FontWeight.w800, color: Toon.muted),
          ),
          const SizedBox(height: 8),
          for (final t in overall) _tipCard(t),
        ],
      ],
    ),
  );
}

/// A game's leaderboard: your record, then everyone you've played, best
/// record against you first, with what's been noticed about their play.
Future<void> showLeaderboard(BuildContext context, String gameId, String title, {GameNotes? notes}) =>
    showToonSheet<void>(
      context,
      builder: (context) => Leaderboard(gameId: gameId, title: title, notes: notes),
    );

class Leaderboard extends StatelessWidget {
  const Leaderboard({super.key, required this.gameId, required this.title, this.notes});

  final String gameId;
  final String title;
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
        if (met.isEmpty)
          Text(
            'Everyone you play will show up here, with how they play.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          )
        else
          for (final (i, r) in rows.indexed) _BoardRow(rank: i + 1, row: r, notes: notes),
        if (featsFor(gameId, title, notes) case final feats when feats.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Feats', style: Toon.text(18, weight: FontWeight.w800)),
          const SizedBox(height: 6),
          for (final f in feats)
            Padding(
              key: ValueKey('feat ${f.id}'),
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(
                    book.feats.containsKey(f.id) ? Icons.emoji_events_rounded : Icons.lock_outline_rounded,
                    color: book.feats.containsKey(f.id) ? Toon.orange : Toon.muted,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.title, style: Toon.text(14, weight: FontWeight.w800)),
                        Text(
                          f.text,
                          style: Toon.text(12.5, weight: FontWeight.w500, color: Toon.muted),
                        ),
                      ],
                    ),
                  ),
                  Text('+${account.money(f.reward)}', style: Toon.text(13, weight: FontWeight.w700)),
                ],
              ),
            ),
        ],
      ],
    );
  }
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

/// An end card's insides: [main] (face, title, stake, buttons) with the
/// [recap] after the [split]-th child; on its side, the recap goes in a
/// column of its own on the right so the buttons stay on screen.
class EndCardBody extends StatelessWidget {
  const EndCardBody({super.key, required this.main, required this.split, this.recap});

  final List<Widget> main;
  final int split;
  final GameRecap? recap;

  /// The card's width: wider on its side with a recap beside.
  static double maxWidth(BuildContext context, {required bool recap}) {
    final s = MediaQuery.sizeOf(context);
    return recap && s.width > s.height ? 760 : 400;
  }

  @override
  Widget build(BuildContext context) {
    final r = recap;
    final s = MediaQuery.sizeOf(context);
    if (r == null) return Column(mainAxisSize: MainAxisSize.min, children: main);
    if (s.width <= s.height) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [...main.take(split), const SizedBox(height: 12), RecapBoard(r), ...main.skip(split)],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: main),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: s.height - 90),
            child: SingleChildScrollView(child: RecapBoard(r)),
          ),
        ),
      ],
    );
  }
}

/// Writes [recap] down once it's shown (for end cards that show their own
/// board, like Hold'em's).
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
