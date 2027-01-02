import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'package:duel_engine/poker/tournament.dart';
import '../../../core/account/account.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/table/felts.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/slow_ticker.dart';
import '../../../core/theme/toon.dart';
import '../lounge/lounge_modes.dart';
import 'poker_controller.dart';
import 'table_view.dart';

/// A tournament on TV: the live board (every table, the standings, the
/// prizes, the blinds clock), a table to watch, the ticker of what happens
/// at the other tables, and the big moments (the seat draw, the final
/// table, the champion).

String _ordinal(int n) => switch (n % 100) {
  11 || 12 || 13 => '${n}th',
  _ => switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  },
};

/// "1:42" to the next level (null at the top one).
String? levelClock(Tournament t, int now) {
  final ms = t.msToNextLevelAt(now);
  if (ms == null) return null;
  final s = (ms / 1000).ceil();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Under the tournament's name: who's left, the blinds, when they go up.
/// On its side ([side]) the panel's narrow: two whole lines, never one
/// broken in the middle of the blinds.
String clockLine(Tournament t, int now, {required bool side}) {
  final (sb, bb) = t.blindsAtNow(now);
  final clock = levelClock(t, now);
  final blinds = 'Blinds ${chips(sb)} / ${chips(bb)}';
  if (side) return '${t.left} left${clock == null ? '' : ' · up in $clock'}\n$blinds';
  return '${t.left} left · $blinds${clock == null ? '' : ' · up in $clock'}';
}

TextStyle _text(double size, {FontWeight weight = FontWeight.w600, Color color = Lounge.cream}) =>
    TextStyle(fontFamily: 'Fredoka', fontSize: size, fontWeight: weight, color: color, height: 1.2);

/// What the ticker says about [e] (null: not worth a line). [me]: your
/// name (you're "You").
String? tickerLine(TourneyEvent e, {String? me}) {
  String who(String? n) => n == null ? 'Someone' : (n == me ? 'You' : n);
  final at = e.table == null ? '' : ' · Table ${e.table! + 1}';
  final you = e.who != null && e.who == me;
  return switch (e.kind) {
    'bust' =>
      '${who(e.who)} ${you ? 'are' : 'is'} out in ${_ordinal(e.place ?? 0)}'
          '${e.text != null ? ', ${e.text == me ? 'by you' : 'by ${e.text}'}' : ''}$at',
    'double' => '${who(e.who)} double${you ? '' : 's'} up to ${chips(e.amount ?? 0)}${_with(e.text)}$at',
    'pot' => '${who(e.who)} take${you ? '' : 's'} a ${chips(e.amount ?? 0)} pot${_with(e.text)}$at',
    'level' => 'Blinds up: ${e.text}',
    'break' => 'Table ${(e.table ?? 0) + 1} breaks up',
    'final' => 'The final table is set!',
    'bubble' => 'The bubble: the next one out wins nothing',
    'win' => '${who(e.who)} win${you ? '' : 's'} the tournament!',
    _ => null,
  };
}

String _with(String? hand) => hand == null ? '' : ' with ${hand[0].toLowerCase()}${hand.substring(1)}';

IconData _icon(String kind) => switch (kind) {
  'bust' => Icons.person_off_rounded,
  'double' => Icons.trending_up_rounded,
  'pot' => Icons.savings_rounded,
  'level' => Icons.timer_rounded,
  'break' => Icons.call_split_rounded,
  'final' => Icons.stars_rounded,
  'bubble' => Icons.bubble_chart_rounded,
  'win' => Icons.emoji_events_rounded,
  _ => Icons.circle,
};

/// The red LIVE button: opens the live board.
class LiveButton extends StatelessWidget {
  const LiveButton({super.key, required this.onPressed, this.label = 'LIVE'});

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) => ToonButton(
    key: const Key('live board'),
    color: Toon.red,
    radius: 10,
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    tooltip: 'Live: every table, the standings',
    onPressed: onPressed,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _LiveDot(size: 9, color: Colors.white),
        const SizedBox(width: 5),
        Text(
          label,
          style: Toon.text(13, weight: FontWeight.w800, color: Colors.white),
        ),
      ],
    ),
  );
}

/// A dot that glows on and off, as on a TV feed.
class _LiveDot extends StatefulWidget {
  const _LiveDot({this.size = 10, this.color = Lounge.ruby});

  final double size;
  final Color color;

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SlowTickerProviderStateMixin {
  @override
  int get loopFps => 12;

  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: FadeTransition(
      opacity: Tween(begin: 0.35, end: 1.0).animate(_pulse),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    ),
  );
}

/// Opens the live board over the table.
Future<void> openTourneyBoard(
  BuildContext context,
  TourneyFeed feed, {
  PokerController? table,
  double pace = 1,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    settings: const RouteSettings(name: _boardRoute),
    builder: (_) => TourneyBoardScreen(feed: feed, table: table, pace: pace),
  ),
);

const _boardRoute = 'tourney board', _watchRoute = 'tourney watch';

/// Back to your table, from the board or a table you're watching.
void backToYourTable(BuildContext context) =>
    Navigator.of(context).popUntil((r) => r.settings.name != _boardRoute && r.settings.name != _watchRoute);

/// Your table needs you (your turn, your deal, a result to read).
bool needsYou(PokerController? c) =>
    c != null &&
    c.phase != TablePhase.finished &&
    (c.yourTurn || c.phase == TablePhase.shuffle || c.waitingForYou);

/// The live board: the blinds clock, players left, every table (tap one to
/// watch it), the chip leaderboard, the prizes and the latest news.
class TourneyBoardScreen extends StatefulWidget {
  const TourneyBoardScreen({super.key, required this.feed, this.table, this.pace = 1});

  final TourneyFeed feed;

  /// The table you're playing, if you're still in (it may need you).
  final PokerController? table;

  final double pace;

  @override
  State<TourneyBoardScreen> createState() => _TourneyBoardScreenState();
}

class _TourneyBoardScreenState extends State<TourneyBoardScreen> {
  var _all = false;

  void _watch(int table) {
    final me = widget.feed.me;
    // Your own table: back to it.
    if (me != null && me.live && me.table == table && widget.table != null) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: _watchRoute),
        builder: (_) =>
            WatchTableScreen(feed: widget.feed, table: table, yours: widget.table, pace: widget.pace),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeRead(context) ?? Account();
    return Scaffold(
      backgroundColor: Lounge.night,
      body: Zoom.game(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([widget.feed, ?widget.table]),
            builder: (context, _) {
              final feed = widget.feed;
              final t = feed.t;
              final me = feed.me;
              return LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth >= 720;
                  final side = gutter(box.maxWidth, 1000, min: 12);
                  final tables = _Tables(
                    feed: feed,
                    onWatch: _watch,
                    width: wide ? box.maxWidth * 0.55 : null,
                  );
                  final standings = _Standings(
                    feed: feed,
                    all: _all,
                    onAll: () => setState(() => _all = !_all),
                    money: account.money,
                  );
                  final prizes = _Prizes(feed: feed, money: account.money);
                  final news = _News(feed: feed);
                  return Column(
                    children: [
                      _BoardTop(feed: feed),
                      if (needsYou(widget.table) && (me?.live ?? false) && !feed.stopped)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          child: Pop(
                            child: ToonButton(
                              key: const Key('board your turn'),
                              color: Toon.yellow,
                              onPressed: () => backToYourTable(context),
                              child: Text(
                                widget.table!.yourTurn
                                    ? 'Your turn! Back to your table'
                                    : 'Back to your table',
                                style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
                              ),
                            ),
                          ),
                        ),
                      if (t.champion case final champ?) _ChampionBanner(feed: feed, champ: champ),
                      Expanded(
                        child: ListView(
                          key: const Key('tourney board'),
                          padding: EdgeInsets.fromLTRB(side, 4, side, 24),
                          children: wide
                              ? [
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Expanded(flex: 11, child: Column(children: [tables, news])),
                                      const SizedBox(width: 14),
                                      Expanded(flex: 9, child: Column(children: [prizes, standings])),
                                    ],
                                  ),
                                ]
                              : [tables, prizes, standings, news],
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The board's top: back, LIVE, the level and its clock, who's left.
class _BoardTop extends StatelessWidget {
  const _BoardTop({required this.feed});

  final TourneyFeed feed;

  @override
  Widget build(BuildContext context) {
    final t = feed.t;
    final (sb, bb) = t.blindsAtNow(feed.now);
    final clock = levelClock(t, feed.now);
    final next = t.nextBlindsAt(feed.now);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 8),
      child: Row(
        children: [
          IconButton(
            key: const Key('board back'),
            tooltip: 'Back',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded, color: Lounge.cream, size: 28),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (!feed.stopped)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: Lounge.ruby, borderRadius: BorderRadius.circular(6)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const _LiveDot(size: 8, color: Colors.white),
                            const SizedBox(width: 4),
                            Text(
                              'LIVE',
                              style: _text(12, weight: FontWeight.w800, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        feed.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _text(19, weight: FontWeight.w700, color: Lounge.lamp),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  feed.stopped
                      ? 'The host ended it · ${t.field} players'
                      : t.over
                      ? 'Finished · ${t.field} players'
                      : 'Level ${t.levelAt(feed.now) + 1} · ${chips(sb)} / ${chips(bb)}'
                            '${clock != null && next != null ? ' · ${chips(next.$1)} / ${chips(next.$2)} in $clock' : ''}',
                  key: const Key('board clock'),
                  maxLines: 2,
                  style: _text(13, weight: FontWeight.w500, color: Lounge.dim),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Who's left, big, as on the broadcast.
          Column(
            children: [
              Text(
                '${t.left}',
                key: const Key('board left'),
                style: _text(26, weight: FontWeight.w700, color: Lounge.gold),
              ),
              Text(
                'of ${t.field} left',
                style: _text(11, weight: FontWeight.w500, color: Lounge.dim),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Widget _section(String title, {required Widget child, Widget? trailing}) => Container(
  width: double.infinity,
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: Lounge.panel,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: Lounge.gold.withValues(alpha: 0.5), width: 2),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: _text(16, weight: FontWeight.w700, color: Lounge.lamp),
            ),
          ),
          ?trailing,
        ],
      ),
      const SizedBox(height: 8),
      child,
    ],
  ),
);

/// Every table still playing, as a little felt with its players round it.
class _Tables extends StatelessWidget {
  const _Tables({required this.feed, required this.onWatch, this.width});

  final TourneyFeed feed;
  final void Function(int table) onWatch;

  /// The space for them (null: the screen's).
  final double? width;

  @override
  Widget build(BuildContext context) {
    final t = feed.t;
    final live = t.liveTables;
    final me = feed.me;
    final avg = t.average;
    return _section(
      live.length == 1 ? 'The final table' : '${live.length} tables',
      trailing: Text(
        'Avg ${chips(avg)}',
        style: _text(13, weight: FontWeight.w500, color: Lounge.dim),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final across = live.length == 1 ? 1 : (box.maxWidth >= 520 ? 3 : 2);
          final w = (box.maxWidth - (across - 1) * 10) / across;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final n in live)
                SizedBox(
                  width: live.length == 1 ? min(box.maxWidth, 300) : w,
                  child: _TableCard(
                    feed: feed,
                    table: n,
                    yours: me != null && me.live && me.table == n,
                    onTap: () => onWatch(n),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({required this.feed, required this.table, required this.yours, required this.onTap});

  final TourneyFeed feed;
  final int table;
  final bool yours;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = feed.t;
    final tt = t.tables[table];
    final players = t.playersAt(table);
    final finalTable = t.liveTables.length == 1;
    final tag = yours
        ? 'You'
        : tt.breaking
        ? 'Breaking'
        : null;
    // Your table turned round so you're at the bottom.
    final turn = yours ? feed.me!.seat : 0;
    return GestureDetector(
      key: Key('watch table $table'),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        decoration: BoxDecoration(
          color: Lounge.night,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: yours || finalTable ? Lounge.gold : Lounge.dim.withValues(alpha: 0.3),
            width: 2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  finalTable ? 'Final table' : 'Table ${table + 1}',
                  style: _text(14, weight: FontWeight.w700, color: Lounge.lamp),
                ),
                const Spacer(),
                if (tag != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: yours ? Lounge.gold : Lounge.ruby,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      tag,
                      style: _text(11, weight: FontWeight.w700, color: Lounge.night),
                    ),
                  )
                else
                  Icon(Icons.visibility_rounded, size: 16, color: Lounge.dim),
              ],
            ),
            AspectRatio(
              aspectRatio: 1.2,
              child: LayoutBuilder(
                builder: (context, box) {
                  final w = box.maxWidth, h = box.maxHeight;
                  final face = (w * 0.13).clamp(16.0, 30.0);
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: w * 0.12,
                        right: w * 0.12,
                        top: h * 0.2,
                        bottom: h * 0.34,
                        child: Container(
                          decoration: BoxDecoration(
                            color: Lounge.felt,
                            borderRadius: BorderRadius.circular(h),
                            border: Border.all(color: Lounge.wood, width: 4),
                          ),
                        ),
                      ),
                      for (var s = 0; s < tournamentSeats; s++)
                        if (t.at(table, (s + turn) % tournamentSeats) case final e?)
                          Positioned(
                            left: _mini[s].dx * w - 30,
                            top: _mini[s].dy * h - face / 2 - 4,
                            width: 60,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    FaceRing(
                                      feed.persona(e),
                                      size: face,
                                      color: feed.meId == null
                                          ? (e.you ? Toon.yellow : null)
                                          : (e.id == feed.meId ? Toon.yellow : null),
                                    ),
                                    if (tt.button == e.seat)
                                      Positioned(
                                        right: -4,
                                        bottom: -2,
                                        child: Container(
                                          width: 12,
                                          height: 12,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            shape: BoxShape.circle,
                                            border: Border.all(color: Toon.inkLight, width: 1.5),
                                          ),
                                          child: Text(
                                            'D',
                                            style: _text(7, weight: FontWeight.w800, color: Toon.inkLight),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                Text(
                                  chips(e.stack),
                                  maxLines: 1,
                                  style: _text(10, weight: FontWeight.w700, color: Lounge.cream),
                                ),
                              ],
                            ),
                          ),
                    ],
                  );
                },
              ),
            ),
            Text(
              '${tt.hands == 0 ? 'Shuffling' : 'Hand ${tt.hands}'} · ${players.length} player${players.length == 1 ? '' : 's'}'
              '${yours ? '' : ' · watch'}',
              maxLines: 1,
              style: _text(11, weight: FontWeight.w500, color: Lounge.dim),
            ),
          ],
        ),
      ),
    );
  }
}

/// Seats round a little table (the bottom one first, clockwise).
const _mini = [
  Offset(0.5, 0.72),
  Offset(0.12, 0.6),
  Offset(0.12, 0.22),
  Offset(0.5, 0.1),
  Offset(0.88, 0.22),
  Offset(0.88, 0.6),
];

/// The chip counts: everyone still in by chips (a bar against the
/// leader), then those out by place.
class _Standings extends StatelessWidget {
  const _Standings({required this.feed, required this.all, required this.onAll, required this.money});

  final TourneyFeed feed;
  final bool all;
  final VoidCallback onAll;
  final String Function(int) money;

  @override
  Widget build(BuildContext context) {
    final t = feed.t;
    final order = t.standings;
    final top = order.isEmpty ? 1 : max(1, order.first.stack);
    final me = feed.me;
    final mine = me == null ? -1 : order.indexOf(me);
    const shown = 10;
    final rows = [
      for (var k = 0; k < order.length; k++)
        if (all || k < shown || k == mine) k,
    ];
    return _section(
      'Chip counts',
      trailing: order.length <= shown
          ? null
          : GestureDetector(
              key: const Key('standings all'),
              onTap: onAll,
              child: Text(
                all ? 'Top $shown' : 'All ${order.length}',
                style: _text(13, weight: FontWeight.w700, color: Lounge.sky),
              ),
            ),
      child: Column(
        children: [for (final k in rows) _standingRow(k, order[k], top: top, you: k == mine, money: money)],
      ),
    );
  }

  Widget _standingRow(
    int k,
    Entrant e, {
    required int top,
    required bool you,
    required String Function(int) money,
  }) {
    final t = feed.t;
    final out = !e.live;
    final prize = out && feed.prizes ? t.prizeFor(feed.pool, e.place ?? 99) : 0;
    return Padding(
      key: Key('standing $k'),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Opacity(
        opacity: out ? 0.55 : 1,
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Text(
                out ? _ordinal(e.place ?? 0) : '${k + 1}',
                style: _text(13, weight: FontWeight.w700, color: k == 0 && !out ? Lounge.gold : Lounge.dim),
              ),
            ),
            Face(feed.persona(e), size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          you && e.name != 'You' ? '${e.name} (you)' : e.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _text(
                            14,
                            weight: you ? FontWeight.w800 : FontWeight.w600,
                            color: you ? Lounge.lamp : Lounge.cream,
                          ),
                        ),
                      ),
                      if (!out && t.liveTables.length > 1) ...[
                        const SizedBox(width: 6),
                        Text(
                          'T${e.table + 1}',
                          style: _text(11, weight: FontWeight.w600, color: Lounge.dim),
                        ),
                      ],
                      if (e.person && e.away && !out) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.bedtime_rounded, size: 13, color: Lounge.dim),
                      ],
                    ],
                  ),
                  if (!out)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: e.stack / top,
                          minHeight: 5,
                          backgroundColor: Lounge.night,
                          color: k == 0 ? Lounge.gold : Lounge.sky,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              out ? (prize > 0 ? money(prize) : 'Out') : chips(e.stack),
              style: _text(14, weight: FontWeight.w700, color: out && prize > 0 ? Lounge.gold : Lounge.cream),
            ),
          ],
        ),
      ),
    );
  }
}

/// The prize places: what each pays, who's taken it, the bubble.
class _Prizes extends StatelessWidget {
  const _Prizes({required this.feed, required this.money});

  final TourneyFeed feed;
  final String Function(int) money;

  @override
  Widget build(BuildContext context) {
    final t = feed.t;
    final paid = t.shares.length;
    final bubble = t.left == paid + 1;
    final itm = t.left <= paid;
    return _section(
      feed.prizes ? 'Prizes · pool ${money(feed.pool)}' : 'Places (for fun)',
      trailing: t.over || feed.stopped
          ? null
          : bubble || itm
          ? Container(
              key: const Key('bubble'),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: bubble ? Lounge.ruby : Toon.green,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                bubble ? 'On the bubble' : 'In the money',
                style: _text(12, weight: FontWeight.w700, color: Lounge.night),
              ),
            )
          : Text(
              'Top $paid paid',
              style: _text(13, weight: FontWeight.w500, color: Lounge.dim),
            ),
      child: Column(
        children: [
          for (var p = 1; p <= paid; p++)
            () {
              final who = t.entrants.where((e) => e.place == p).firstOrNull;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      Icons.emoji_events_rounded,
                      size: 18,
                      color: switch (p) {
                        1 => Lounge.gold,
                        2 => Lounge.silver,
                        3 => Lounge.bronze,
                        _ => Lounge.dim,
                      },
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 36,
                      child: Text(_ordinal(p), style: _text(14, weight: FontWeight.w700)),
                    ),
                    Expanded(
                      child: Text(
                        who == null ? '' : who.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _text(14, weight: FontWeight.w600, color: Lounge.lamp),
                      ),
                    ),
                    Text(
                      feed.prizes ? money(t.prizeFor(feed.pool, p)) : '${(t.shares[p - 1] * 100).round()}%',
                      style: _text(14, weight: FontWeight.w700, color: Lounge.gold),
                    ),
                  ],
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// The latest from every table, newest first.
class _News extends StatelessWidget {
  const _News({required this.feed});

  final TourneyFeed feed;

  @override
  Widget build(BuildContext context) {
    final me = feed.me?.name;
    final lines = [
      for (final e in feed.t.events.reversed)
        if (tickerLine(e, me: me) case final l?) (e: e, line: l),
    ].take(8).toList();
    return _section(
      'Latest',
      child: lines.isEmpty
          ? Text(
              'Shuffle up and deal!',
              style: _text(13, weight: FontWeight.w500, color: Lounge.dim),
            )
          : Column(
              children: [
                for (final x in lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _icon(x.e.kind),
                          size: 16,
                          color: x.e.kind == 'bust' ? Lounge.ruby : Lounge.gold,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(x.line, style: _text(13, weight: FontWeight.w500)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

/// It's over: the champion, with their prize.
class _ChampionBanner extends StatelessWidget {
  const _ChampionBanner({required this.feed, required this.champ});

  final TourneyFeed feed;
  final Entrant champ;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeRead(context) ?? Account();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Pop(
            child: Container(
              key: const Key('champion'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Lounge.gold,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Lounge.lamp, width: 2),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FaceRing(feed.persona(champ), size: 40, color: Toon.yellow),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CHAMPION',
                          style: _text(12, weight: FontWeight.w800, color: Lounge.night),
                        ),
                        Text(
                          champ.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _text(20, weight: FontWeight.w700, color: Lounge.night),
                        ),
                        if (feed.prizes)
                          Text(
                            'Wins ${account.money(feed.t.prizeFor(feed.pool, 1))}',
                            style: _text(13, weight: FontWeight.w600, color: Lounge.night),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const IgnorePointer(child: RepaintBoundary(child: SuitConfetti())),
        ],
      ),
    );
  }
}

// --- Watching a table -------------------------------------------------------------

/// A table of the tournament, live: its hands as they're played, everyone's
/// cards up once you're out (the hole cam).
class WatchTableScreen extends StatefulWidget {
  const WatchTableScreen({super.key, required this.feed, required this.table, this.yours, this.pace = 1});

  final TourneyFeed feed;
  final int table;

  /// The table you're playing, if you're still in.
  final PokerController? yours;

  final double pace;

  @override
  State<WatchTableScreen> createState() => _WatchTableScreenState();
}

class _WatchTableScreenState extends State<WatchTableScreen> {
  late int _table = widget.table;
  late LiveTableController _c = _open(_table);

  LiveTableController _open(int table) =>
      LiveTableController.watch(widget.feed, table, pace: widget.pace)..start();

  void _switch(int table) {
    if (table == _table) return;
    final me = widget.feed.me;
    if (me != null && me.live && me.table == table && widget.yours != null) return backToYourTable(context);
    setState(() {
      _c.dispose();
      _table = table;
      _c = _open(table);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Zoom.game(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([_c, widget.feed, ?widget.yours]),
            builder: (context, _) {
              final feed = widget.feed;
              final t = feed.t;
              final live = t.liveTables;
              return Stack(
                children: [
                  GameLayout(
                    top: _WatchTop(c: _c, feed: feed),
                    commentary: needsYou(widget.yours) && (feed.me?.live ?? false)
                        // Your table needs you: back to it.
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                            child: Pop(
                              child: ToonButton(
                                key: const Key('watch your turn'),
                                color: Toon.yellow,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                onPressed: () => backToYourTable(context),
                                child: Text(
                                  widget.yours!.yourTurn
                                      ? 'Your turn! Back to your table'
                                      : 'Back to your table',
                                  style: Toon.text(15, weight: FontWeight.w700, color: Toon.inkLight),
                                ),
                              ),
                            ),
                          )
                        : _WatchNote(feed: feed),
                    table: TableView(c: _c, felt: _c.isDraw ? Felt.draw : Felt.green),
                    controls: _WatchBar(
                      tables: live,
                      table: _table,
                      onTable: _switch,
                      yours: feed.me?.live ?? false ? feed.me!.table : null,
                    ),
                    panelExtra: TourneyNews(feed: feed),
                  ),
                  if (_c.gone)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Toon.ink.withValues(alpha: 0.5),
                        child: Center(
                          child: Pop(
                            child: ToonBox(
                              key: const Key('table gone'),
                              color: Toon.paper,
                              padding: const EdgeInsets.all(18),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Table ${_table + 1} has broken up',
                                    style: Toon.text(20, weight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Its players moved to the other tables.',
                                    style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                                  ),
                                  const SizedBox(height: 12),
                                  ToonButton(
                                    key: const Key('intro ok'),
                                    color: Toon.green,
                                    onPressed: () {
                                      final next = live
                                          .where((x) => x != feed.me?.table || !(feed.me?.live ?? false))
                                          .firstOrNull;
                                      if (next != null) {
                                        _switch(next);
                                      } else {
                                        Navigator.of(context).pop();
                                      }
                                    },
                                    child: const Text('Watch another table'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _WatchTop extends StatelessWidget {
  const _WatchTop({required this.c, required this.feed});

  final LiveTableController c;
  final TourneyFeed feed;

  @override
  Widget build(BuildContext context) {
    final t = feed.t;
    final (sb, bb) = c.game.blinds;
    final finalTable = t.liveTables.length == 1;
    final side = SidePanel.of(context);
    // On its side the panel is narrow: the hole cam goes under the title,
    // which keeps the room it needs ("Final table").
    final cam = feed.holeCam
        ? Tooltip(
            message: "You're out: every hand's cards are up",
            child: Container(
              key: const Key('hole cam'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: Toon.box(Toon.purple, radius: 10, shadow: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CamIcon(size: 16, color: Colors.white),
                  const SizedBox(width: 4),
                  Text(
                    'Hole cam',
                    style: Toon.text(12, weight: FontWeight.w700, color: Colors.white),
                  ),
                ],
              ),
            ),
          )
        : null;
    return Padding(
      padding: side ? const EdgeInsets.fromLTRB(12, 4, 12, 2) : const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          ToonButton(
            key: const Key('watch back'),
            color: Toon.card,
            padding: const EdgeInsets.all(8),
            tooltip: 'Back to the board',
            onPressed: () => Navigator.of(context).pop(),
            child: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: Toon.box(Toon.red, radius: 7, shadow: 0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const _LiveDot(size: 7, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            'LIVE',
                            style: Toon.text(11, weight: FontWeight.w800, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        finalTable ? 'Final table' : c.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Toon.text(18, weight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                Text(
                  '${t.left} left · Blinds ${chips(sb)} / ${chips(bb)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                ),
                if (side && cam != null) Padding(padding: const EdgeInsets.only(top: 4), child: cam),
              ],
            ),
          ),
          if (!side && cam != null) ...[const SizedBox(width: 8), cam],
        ],
      ),
    );
  }
}

/// A film camera, drawn (not a font's glyph: the hole cam's badge never
/// shows up blank, whatever the browser does with icon fonts).
class CamIcon extends StatelessWidget {
  const CamIcon({super.key, this.size = 16, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const Key('cam icon'),
    width: size,
    height: size,
    child: CustomPaint(painter: _CamPainter(color)),
  );
}

class _CamPainter extends CustomPainter {
  const _CamPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()..color = color;
    // The body, and the lens's cone off its right side.
    canvas.drawRRect(
      RRect.fromLTRBR(w * 0.06, h * 0.25, w * 0.68, h * 0.75, Radius.circular(w * 0.1)),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.66, h * 0.5)
        ..lineTo(w * 0.96, h * 0.28)
        ..lineTo(w * 0.96, h * 0.72)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CamPainter old) => old.color != color;
}

/// Under the watched table's top: what you can see, then the ticker.
class _WatchNote extends StatelessWidget {
  const _WatchNote({required this.feed});

  final TourneyFeed feed;

  @override
  Widget build(BuildContext context) {
    final note = Text(
      feed.holeCam
          ? 'Hole cam: every hand face up, with its chances.'
          : feed.watcher
          ? 'Watching: cards stay down until they\'re shown. You\'re in the next game.'
          : 'Watching: cards stay down until they\'re shown (you\'re still in).',
      maxLines: 2,
      style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
      // On its side the panel's news desk has the news.
      child: SidePanel.of(context) ? note : TourneyTicker(feed: feed, child: note),
    );
  }
}

/// Under the watched table: the other tables, and back to yours.
class _WatchBar extends StatelessWidget {
  const _WatchBar({required this.tables, required this.table, required this.onTable, this.yours});

  final List<int> tables;
  final int table;
  final void Function(int) onTable;

  /// Your table, if you're still in.
  final int? yours;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
    child: Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final n in tables)
          ToonButton(
            key: Key('switch table $n'),
            color: n == table ? Toon.yellow : Toon.card,
            radius: 12,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            onPressed: n == table ? null : () => onTable(n),
            child: Text(
              n == yours ? 'Your table' : (tables.length == 1 ? 'Final table' : 'Table ${n + 1}'),
              style: Toon.text(
                14,
                weight: FontWeight.w700,
                color: Toon.on(n == table ? Toon.yellow : Toon.card),
              ),
            ),
          ),
      ],
    ),
  );
}

// --- The ticker ------------------------------------------------------------------

/// The lower third: news from the other tables, a line at a time, over
/// [child] (the strip's usual contents) while it shows.
class TourneyTicker extends StatefulWidget {
  const TourneyTicker({super.key, required this.feed, required this.child, this.skip, this.pace = 1});

  final TourneyFeed feed;
  final Widget child;

  /// Events not worth a line here (your own table's, which you saw).
  final bool Function(TourneyEvent e)? skip;

  final double pace;

  @override
  State<TourneyTicker> createState() => _TourneyTickerState();
}

class _TourneyTickerState extends State<TourneyTicker> {
  late int _seen = widget.feed.t.events.lastOrNull?.n ?? 0;
  final _queue = <({TourneyEvent e, String line})>[];
  ({TourneyEvent e, String line})? _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.feed.addListener(_heard);
  }

  @override
  void didUpdateWidget(TourneyTicker old) {
    super.didUpdateWidget(old);
    if (old.feed != widget.feed) {
      old.feed.removeListener(_heard);
      widget.feed.addListener(_heard);
      _seen = widget.feed.t.events.lastOrNull?.n ?? 0;
    }
  }

  void _heard() {
    final events = widget.feed.t.events;
    final last = events.lastOrNull?.n ?? 0;
    if (last <= _seen) return;
    final me = widget.feed.me?.name;
    for (final e in events.where((e) => e.n > _seen)) {
      if (widget.skip?.call(e) ?? false) continue;
      final line = tickerLine(e, me: me);
      if (line != null) _queue.add((e: e, line: line));
    }
    _seen = last;
    // Never far behind: the news, not a backlog.
    if (_queue.length > 3) _queue.removeRange(0, _queue.length - 3);
    if (_now == null) _next();
  }

  void _next() {
    _timer?.cancel();
    if (!mounted) return;
    setState(() => _now = _queue.isEmpty ? null : _queue.removeAt(0));
    if (_now != null) {
      _timer = Timer(Duration(milliseconds: (4500 * max(widget.pace, 0.05)).round()), _next);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.feed.removeListener(_heard);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    return AnimatedSwitcher(
      duration: Motion.of(const Duration(milliseconds: 250)),
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0.15, 0), end: Offset.zero).animate(a),
          child: child,
        ),
      ),
      child: now == null
          ? KeyedSubtree(key: const ValueKey('ticker idle'), child: widget.child)
          : Container(
              key: ValueKey('ticker ${now.e.n}'),
              height: 30,
              decoration: Toon.box(Lounge.navy, radius: 10, shadow: 2),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Lounge.ruby,
                      borderRadius: BorderRadius.horizontal(left: Radius.circular(8)),
                    ),
                    child: Icon(_icon(now.e.kind), size: 16, color: Colors.white),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      now.line,
                      key: const Key('ticker'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(13, weight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
    );
  }
}

// --- The news desk ------------------------------------------------------------------

/// On its side (a phone turned, a desktop): the news from every table in
/// the side panel's spare room, as a broadcast's running order: newest on
/// top, each line sliding in as it comes, older ones fading away. The same
/// lines and look as the ticker upright.
class TourneyNews extends StatelessWidget {
  const TourneyNews({super.key, required this.feed});

  final TourneyFeed feed;

  /// Lines fade out over this long (tournament time), and go.
  static const fadeMs = 4 * 60 * 1000;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Not enough room for a line: nothing (the controls come first).
      if (box.maxHeight < 40 || box.maxWidth < 180) return const SizedBox.shrink();
      // Room for one: the latest, as the ticker has it upright.
      if (box.maxHeight < 110) {
        return RepaintBoundary(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
            child: ListenableBuilder(listenable: feed, builder: (context, _) => _latest()),
          ),
        );
      }
      return SizedBox(
        width: box.maxWidth,
        height: box.maxHeight,
        child: Align(
          alignment: Alignment.topCenter,
          child: RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: ListenableBuilder(listenable: feed, builder: (context, _) => _desk(box.maxHeight - 10)),
            ),
          ),
        ),
      );
    },
  );

  Widget _latest() {
    final now = feed.now;
    final me = feed.me?.name;
    final x = [
      for (final e in feed.t.events.reversed)
        if (now - e.t < fadeMs)
          if (tickerLine(e, me: me) case final l?) (e: e, line: l),
    ].firstOrNull;
    return AnimatedSwitcher(
      duration: Motion.of(const Duration(milliseconds: 300)),
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, -0.3), end: Offset.zero).animate(a),
          child: child,
        ),
      ),
      child: x == null
          ? const SizedBox.shrink()
          : AnimatedOpacity(
              key: ValueKey('news ${x.e.n}'),
              opacity: (1 - (now - x.e.t) / fadeMs).clamp(0.3, 1.0),
              duration: const Duration(milliseconds: 900),
              child: Container(
                key: const Key('news desk'),
                height: 30,
                decoration: Toon.box(Lounge.navy, radius: 10, shadow: 2),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: Lounge.ruby,
                        borderRadius: BorderRadius.horizontal(left: Radius.circular(8)),
                      ),
                      child: Icon(_icon(x.e.kind), size: 16, color: Colors.white),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        x.line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _text(13, weight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _desk(double height) {
    final now = feed.now;
    final me = feed.me?.name;
    final lines = [
      for (final e in feed.t.events.reversed)
        if (now - e.t < fadeMs)
          if (tickerLine(e, me: me) case final l?) (e: e, line: l),
    ].take(12).toList();
    return Container(
      key: const Key('news desk'),
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: height),
      decoration: Toon.box(Lounge.navy, radius: 14, shadow: 3),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 10, 5),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: Lounge.ruby, borderRadius: BorderRadius.circular(6)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const _LiveDot(size: 7, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(
                        'LIVE',
                        style: _text(11, weight: FontWeight.w800, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'FROM THE FLOOR',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _text(11, weight: FontWeight.w700, color: Lounge.gold).copyWith(letterSpacing: 2),
                  ),
                ),
                Text(
                  '${feed.t.left} left',
                  style: _text(11, weight: FontWeight.w600, color: Lounge.dim),
                ),
              ],
            ),
          ),
          Flexible(
            child: lines.isEmpty
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
                    child: Text(
                      'News from every table comes in here.',
                      style: _text(12, weight: FontWeight.w500, color: Lounge.dim),
                    ),
                  )
                : ClipRect(
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
                      child: Column(
                        children: [
                          for (final (k, x) in lines.indexed)
                            _NewsLine(
                              key: ValueKey('news ${x.e.n}'),
                              e: x.e,
                              line: x.line,
                              ago: now - x.e.t,
                              // Older and further down: dimmer.
                              fade: min(1 - (now - x.e.t) / fadeMs, 1 - k * 0.09).clamp(0.15, 1.0),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One line on the news desk: slides in when it's new, fades with age.
class _NewsLine extends StatelessWidget {
  const _NewsLine({super.key, required this.e, required this.line, required this.ago, required this.fade});

  final TourneyEvent e;
  final String line;
  final int ago;
  final double fade;

  @override
  Widget build(BuildContext context) {
    final big = e.kind == 'final' || e.kind == 'win' || e.kind == 'bubble';
    final when = ago < 60000 ? 'just now' : '${ago ~/ 60000} min ago';
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, -12 * (1 - t)), child: child),
      ),
      child: AnimatedOpacity(
        opacity: fade,
        duration: Motion.of(const Duration(milliseconds: 900)),
        child: Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(0, 0, 8, 0),
          decoration: BoxDecoration(
            color: big ? Lounge.panel : Lounge.night,
            borderRadius: BorderRadius.circular(9),
            border: big ? Border.all(color: Lounge.gold, width: 1.5) : null,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: e.kind == 'bust' ? Lounge.ruby : Lounge.panel,
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
                  ),
                  child: Icon(_icon(e.kind), size: 15, color: e.kind == 'bust' ? Colors.white : Lounge.gold),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: _text(12.5)),
                        Text(
                          when,
                          style: _text(10.5, weight: FontWeight.w500, color: Lounge.dim),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --- The big moments ---------------------------------------------------------------

/// The seat draw, as a tournament starts: where you drew, and who's at
/// your table. Shuffle up and deal (or it goes by itself).
class SeatDraw extends StatefulWidget {
  const SeatDraw({super.key, required this.feed, required this.onDone, this.pace = 1, this.showMs});

  final TourneyFeed feed;
  final VoidCallback onDone;
  final double pace;

  /// How long it shows (online: until the cards go out); default 5
  /// seconds at the table's pace.
  final int? showMs;

  @override
  State<SeatDraw> createState() => _SeatDrawState();
}

class _SeatDrawState extends State<SeatDraw> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(
      Duration(milliseconds: widget.showMs ?? (5000 * max(widget.pace, 0.3)).round()),
      widget.onDone,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.feed.t;
    final me = widget.feed.me;
    final mates = me == null
        ? <Entrant>[]
        : (t.playersAt(me.table)..sort((a, b) => a.seat.compareTo(b.seat)));
    return GestureDetector(
      onTap: widget.onDone,
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.6),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Pop(
              child: Container(
                key: const Key('seat draw'),
                constraints: const BoxConstraints(maxWidth: 380),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Lounge.panel,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Lounge.gold, width: 2.5),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'THE DRAW',
                      style: _text(
                        14,
                        weight: FontWeight.w800,
                        color: Lounge.gold,
                      ).copyWith(letterSpacing: 3),
                    ),
                    Text(
                      '${t.field} players · ${t.tables.length} tables',
                      style: _text(13, weight: FontWeight.w500, color: Lounge.dim),
                    ),
                    const SizedBox(height: 12),
                    if (me != null)
                      FlipIn(
                        delay: 250,
                        child: Text(
                          'Table ${me.table + 1} · Seat ${me.seat + 1}',
                          key: const Key('your draw'),
                          style: _text(26, weight: FontWeight.w700, color: Lounge.lamp),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (k, e) in mates.indexed)
                          DealIn(
                            delay: 300 + k * 100,
                            from: const Offset(0, 40),
                            child: SizedBox(
                              width: 64,
                              child: Column(
                                children: [
                                  FaceRing(
                                    widget.feed.persona(e),
                                    size: 36,
                                    color: identical(e, me) ? Toon.yellow : null,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    identical(e, me) ? 'You' : e.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: _text(11, weight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ToonButton(
                      key: const Key('intro ok'),
                      color: Toon.green,
                      onPressed: widget.onDone,
                      child: Text(
                        'Shuffle up and deal!',
                        style: Toon.text(17, weight: FontWeight.w700, color: Toon.inkLight),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The final table's first hand: a banner across the felt with who made
/// it, their chips, and what's paid. Goes by itself; taps go through.
class FinalTableBanner extends StatefulWidget {
  const FinalTableBanner({super.key, required this.feed, this.pace = 1});

  final TourneyFeed feed;
  final double pace;

  @override
  State<FinalTableBanner> createState() => _FinalTableBannerState();
}

class _FinalTableBannerState extends State<FinalTableBanner> {
  var _up = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration(milliseconds: (4000 * max(widget.pace, 0.02)).round()), () {
      if (mounted) setState(() => _up = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.feed.t;
    final players = t.standings.where((e) => e.live).toList();
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _up ? 1 : 0,
        duration: Motion.of(const Duration(milliseconds: 400)),
        child: Align(
          alignment: const Alignment(0, -0.25),
          child: _up
              ? DealIn(
                  from: const Offset(-200, 0),
                  child: Container(
                    key: const Key('final table'),
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                    decoration: BoxDecoration(
                      color: Lounge.navy.withValues(alpha: 0.94),
                      border: const Border.symmetric(horizontal: BorderSide(color: Lounge.gold, width: 3)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'FINAL TABLE',
                          style: _text(
                            24,
                            weight: FontWeight.w800,
                            color: Lounge.gold,
                          ).copyWith(letterSpacing: 4),
                        ),
                        Text(
                          '${players.length} left of ${t.field} · top ${t.shares.length} paid',
                          style: _text(13, weight: FontWeight.w500, color: Lounge.dim),
                        ),
                        const SizedBox(height: 8),
                        FittedBox(
                          child: Row(
                            children: [
                              for (final (k, e) in players.indexed)
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 5),
                                  child: Pop(
                                    child: Column(
                                      children: [
                                        FaceRing(
                                          widget.feed.persona(e),
                                          size: 34,
                                          color: k == 0 ? Toon.yellow : null,
                                        ),
                                        Text(
                                          chips(e.stack),
                                          style: _text(12, weight: FontWeight.w700, color: Lounge.cream),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ),
    );
  }
}
