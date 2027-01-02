import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:duel_engine/poker/tournament.dart';
import '../../../core/online/online_link.dart';
import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/party.dart';
import '../../../core/online/reconnecting.dart';
import '../../../core/recap/recap_view.dart';
import '../../../core/session/away.dart';
import '../../../core/session/screen_awake.dart';
import '../../../core/table/away_note.dart';
import '../../../core/table/felts.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/poker_room.dart';
import '../../../core/theme/toon.dart';
import '../../../features/party/lobby.dart';
import '../../../features/party/party_call.dart';
import '../../../features/settings/sound_controls.dart';
import '../../catalog.dart';
import '../lounge/lounge_modes.dart';
import '../lounge/lounge_room.dart';
import '../lounge/poker_switch.dart';
import 'action_bar.dart';
import 'poker_controller.dart';
import 'poker_guide.dart';
import 'table_stats.dart';
import 'table_view.dart';
import 'tourney_live.dart';

/// The poker tournament with your party, online: everyone in the party
/// (and its bots) in a field of 12, 18 or 27 filled with bots, every table
/// playing at once on the referee's clock. You play your own table here;
/// the LIVE board shows every table, and once you're out you can watch any
/// of them with the hole cam. Leaving (or your phone going quiet) sits you
/// out: your chips are blinded away until you're back, as in a real
/// tournament, and you can still finish in the money.

/// "1st", "2nd", "11th", "23rd".
String ordinal(int n) => switch (n % 100) {
  11 || 12 || 13 => '${n}th',
  _ => switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  },
};

/// The tournament in a party match's public state.
Tournament? tourneyOf(Doc? m) {
  final j = ((m?['state'] as Map?)?['t'] as Map?)?.cast<String, Object?>();
  return j == null ? null : Tournament.fromJson(j);
}

/// Where you went out of the party's tournament [m] (null: still in it,
/// or not in it).
int? outOf(Doc? m, String? uid) {
  final e = uid == null ? null : tourneyOf(m)?.byId(uid);
  return e == null || e.live ? null : (e.place ?? 0);
}

/// Follows the party's tournament: the feed every screen reads (the board,
/// the tables), the referee's clock, your cards and the hole cam, and
/// claims whatever is due (the referee has no clock of its own: every
/// phone in the tournament asks once something's due, the first to ask
/// moves it on).
class TourneyLink {
  TourneyLink(this.party, {required Persona you, this.onReset})
    : matchId = party.match!['id']! as String,
      _last = party.match {
    final m = party.match!;
    final t = tourneyOf(m)!;
    final stake = m['stake'] as int? ?? 0;
    feed = TourneyFeed(
      t,
      you: you,
      title: 'Party tournament',
      pool: stake * t.field,
      meId: party.uid,
      prizes: stake > 0,
    )..clock = serverNow;
    _heard(m);
    party.addListener(_changed);
    _tick = awakeTimer(const Duration(seconds: 1), (_) => _second());
    _changed();
  }

  final PartyService party;
  final String matchId;

  /// Something went wrong between your table and the referee (a move
  /// turned down): the screen builds your table afresh.
  final VoidCallback? onReset;

  late final TourneyFeed feed;
  late final Timer _tick;
  var _disposed = false;

  Doc? _last;

  /// This link's match (as it last was once the party has moved on).
  Doc? get match {
    final m = party.match;
    if (m?['id'] == matchId) _last = m;
    return _last;
  }

  bool get live => match?['status'] == 'live';

  // --- The referee's clock ----------------------------------------------------

  int _serverAt = 0;
  DateTime _heardAt = DateTime.now();
  Object? _turnAt;

  /// The referee's time now, from its last word (`turnAt`: when it wrote
  /// the match) and this phone's clock since.
  int serverNow() => _serverAt + party.clockNow.difference(_heardAt).inMilliseconds;

  void _heard(Doc m) {
    final at = m['turnAt'];
    if (at == _turnAt || at is! int) return;
    _turnAt = at;
    _serverAt = at;
    // When the party heard of it (this table may have opened later: the
    // clock mustn't start again from here).
    _heardAt = (party.match?['id'] == matchId ? party.turnHeard : null) ?? party.clockNow;
  }

  // --- Following the match ----------------------------------------------------

  String? _mineKey;

  void _changed() {
    if (_disposed) return;
    final m = match;
    if (m == null) return;
    _heard(m);
    var changed = false;
    final t = tourneyOf(m);
    if (t != null && m['version'] != _version) {
      _version = m['version'];
      feed.t = t;
      changed = true;
    }
    // Your cards, and the hole cam once you're out.
    final mine = party.mine;
    final key = '${mine?['me']}|${mine?['cam']}';
    if (key != _mineKey) {
      _mineKey = key;
      final me = (mine?['me'] as Map?)?.cast<String, Object?>();
      feed.mine = me == null
          ? null
          : (
              table: me['table']! as int,
              no: me['no']! as int,
              cards: [for (final c in me['cards']! as List) '$c'],
              drawn: me['drawn'] is List ? [for (final c in me['drawn']! as List) '$c'] : null,
            );
      final cam = (mine?['cam'] as Map?) ?? const {};
      feed
        ..holes = _camCards(cam, 'holes')
        ..drawn = _camCards(cam, 'drawn')
        ..holeNo = {for (final e in cam.entries) int.parse('${e.key}'): (e.value as Map)['no'] as int};
      if (!changed) feed.changed();
    }
    if (!live && !feed.t.over && !feed.stopped) {
      feed.stopped = true;
      feed.changed();
    }
    _schedule();
  }

  static Map<int, Map<int, List<String>>> _camCards(Map<Object?, Object?> cam, String key) => {
    for (final e in cam.entries)
      int.parse('${e.key}'): {
        for (final h in (((e.value as Map)[key] as Map?) ?? const {}).entries)
          int.parse('${h.key}'): [for (final c in h.value as List) '$c'],
      },
  };

  Object? _version;
  int? _claimed;
  DateTime _claimedAt = DateTime.now();

  /// Claimed once the referee's clock says it's due, give or take this.
  static const claimMargin = 100;

  /// This phone's wait: each person further down the seats a little later
  /// ([PartyService.claimStep]), so one phone asks and the others see the
  /// tables move (all ask only if the first ones' phones have gone).
  int get _margin => claimMargin + party.claimRank(-1) * PartyService.claimStep;

  /// The next thing due, claimed on the dot (not on the next tick).
  Timer? _due;
  Object? _dueFor;

  void _schedule() {
    final m = match;
    final due = m?['deadline'];
    final key = '${m?['version']}|$due';
    if (key == _dueFor) return;
    _dueFor = key;
    _due?.cancel();
    if (due is! int || !live) return;
    _due = Timer(Duration(milliseconds: max(0, due + _margin - serverNow())), _claimIfDue);
  }

  /// Every second: the board's clock ticks, and anything due is claimed
  /// (if the timer for it didn't).
  void _second() {
    if (_disposed || party.match?['id'] != matchId) return;
    party.watchdog();
    feed.changed();
    _claimIfDue();
  }

  /// Claims what's due (once per version; again a moment later if nothing
  /// came of it).
  void _claimIfDue() {
    if (_disposed || party.match?['id'] != matchId) return;
    final m = match;
    if (m == null || !live) return;
    final due = m['deadline'] as int?;
    if (due == null || serverNow() < due + _margin) return;
    final now = party.clockNow;
    final v = m['version'] as int?;
    if (_claimed == v && now.difference(_claimedAt).inMilliseconds < 1500) return;
    _claimed = v;
    _claimedAt = now;
    unawaited(party.claimTimeout());
  }

  /// Your move at your table (the referee checks it against the hand).
  void send(Map<String, Object?> move) {
    unawaited(
      party.move(move).then((e) {
        if (e != null && !_disposed) onReset?.call();
      }),
    );
  }

  /// Something the referee needs no answer to (you've seen the hand).
  void nudge(Map<String, Object?> move) => unawaited(party.move(move));

  /// Back from sitting out.
  Future<String?> back() => party.move(const {'k': 'back'});

  void dispose() {
    _disposed = true;
    _tick.cancel();
    _due?.cancel();
    party.removeListener(_changed);
    feed.dispose();
  }
}

/// The tournament's screen: your table (or the last one you sat at, once
/// you're out), the blinds clock and LIVE board, and its moments: the seat
/// draw, the final table, sitting out, going out, the champion.
class TourneyPartyScreen extends StatefulWidget {
  const TourneyPartyScreen({super.key, required this.party, this.pace = 1});

  final PartyService party;

  /// Multiplies the table's delays (tests).
  final double pace;

  @override
  State<TourneyPartyScreen> createState() => _TourneyPartyScreenState();
}

class _TourneyPartyScreenState extends State<TourneyPartyScreen> {
  TourneyLink? _link;
  LiveTableController? _c;
  StakeTicket? _ticket;
  String? _matchId;
  late Account _account;

  /// The seat draw is up (a tournament that hasn't started).
  var _draw = false;

  /// In the party, not in the field (joined after it started): the live
  /// board, every table to watch with the cards down.
  var _watching = false;

  /// The last final-table call shown, and the one showing.
  var _finalSeen = 0;
  int? _finalShow;

  /// What the overlays were last built for (rebuilt only when it changes).
  String? _shape;

  /// The board's been closed for a tournament that was ended.
  var _stopSeen = false;

  PartyService get party => widget.party;
  TourneyFeed? get _feed => _link?.feed;

  @override
  void initState() {
    super.initState();
    _account = AccountScope.maybeRead(context) ?? Account();
    party.showing(this, 'tourney');
    party.addListener(_follow);
    _follow();
  }

  void _follow() {
    if (!mounted) return;
    final m = party.match;
    if (m == null) return setState(() {});
    if (m['game'] != 'tourney' || tourneyOf(m) == null) return setState(() {});
    if (m['id'] != _matchId) return setState(() => _fresh(m));
    _place();
    _settle();
    final feed = _feed!;
    final me = feed.me;
    final fin = feed.t.events.where((e) => e.kind == 'final').lastOrNull?.n ?? 0;
    if (fin > _finalSeen) {
      _finalSeen = fin;
      if (me?.live ?? false) _finalShow = fin;
    }
    final shape = [
      me?.live,
      me?.away,
      me?.table,
      feed.t.over,
      m['status'],
      party.leftGame,
      party.trouble,
      _finalShow,
      _c?.tableNo,
    ].join('|');
    if (shape != _shape) setState(() => _shape = shape);
    // Ended by the host: off the board, to the card that says so.
    if (feed.stopped && !_stopSeen) {
      _stopSeen = true;
      backToYourTable(context);
    }
  }

  /// A new tournament: its feed, its stake, your table.
  void _fresh(Doc m) {
    _matchId = m['id'] as String?;
    _stopSeen = false;
    _c?.dispose();
    _c = null;
    _link?.dispose();
    final link = _link = TourneyLink(party, you: _account.persona, onReset: _resetTable);
    _watching = party.seat < 0;
    link.feed.watcher = _watching;
    _ticket = party.ticket(_account, m);
    final t = link.feed.t;
    _draw = link.feed.now < t.startedAt && (link.feed.me?.live ?? false);
    // Opened when you're out already (home's Watch): the board, at once.
    if (!(link.feed.me?.live ?? true) && !t.over) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _matchId == m['id']) _openBoard();
      });
    }
    _finalSeen = t.events.where((e) => e.kind == 'final').lastOrNull?.n ?? 0;
    _finalShow = null;
    _place();
  }

  /// Your table: where the tournament sits you (a new one once the hand
  /// you were in is over there). Out, you stay at the last one.
  void _place() {
    final link = _link;
    final me = link?.feed.me;
    if (link == null || me == null) return;
    final c = _c;
    if (c != null && c.tableNo == me.table && c.mySeat == me.seat) return;
    if (c != null && !me.live) return;
    if (c != null && c.hand != null && c.handIndex(0) != null) return;
    c?.removeListener(_place);
    c?.dispose();
    // Kept before it starts: starting tells its listeners (this) at once.
    final next = _c = LiveTableController.seated(
      link.feed,
      me.table,
      me.seat,
      send: link.send,
      nudge: link.nudge,
      pace: widget.pace,
    )..addListener(_place);
    // What you've seen of them so far (this seat, this tournament).
    final key = 'tourney:$_matchId:${me.table}:${me.seat}';
    next
      ..takeNotes(_account.tableNotes(key))
      ..afterHand = (() => _account.noteTable(key, next.notes()))
      ..start();
    if (mounted && c != null) setState(() {});
  }

  /// A move was turned down: your table from the tournament as it is.
  void _resetTable() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _c?.removeListener(_place);
        _c?.dispose();
        _c = null;
        _place();
      });
    });
  }

  /// Over: the stats (the referee moved the pips).
  void _settle() {
    final t = _ticket, m = party.match;
    if (_watching) return;
    if (t == null || t.settled || m == null || m['id'] != _matchId || m['status'] != 'over') return;
    final payouts = (m['result'] as Map?)?['payouts'];
    if (t.stake > 0 && payouts is! Map) return;
    final won = ((payouts as Map?)?['${party.seat}'] as int?) ?? 0;
    final me = _feed?.me;
    t.settle(
      t.stake == 0
          ? (me?.place == 1 ? Outcome.win : Outcome.loss)
          : won > t.stake
          ? Outcome.win
          : won == t.stake
          ? Outcome.tie
          : Outcome.loss,
    );
  }

  Future<void> _leave() async {
    final me = _feed?.me;
    final going = party.inGame && party.match?['id'] == _matchId && party.match?['status'] == 'live';
    if (going && (me?.live ?? false)) {
      final ok = await askToon(
        context,
        title: 'Leave the tournament?',
        body:
            'You sit out from now: your chips are blinded away, and you can still finish in the money. '
            'Rejoin from the party any time.',
      );
      if (!ok || !mounted) return;
    }
    // Out already, only watching: you just go (it plays on without you).
    if (going) await party.forfeit(of: _matchId);
    if (mounted) await toParty(context);
  }

  void _openBoard() {
    final feed = _feed;
    if (feed != null) unawaited(openTourneyBoard(context, feed, table: _c, pace: widget.pace));
  }

  @override
  void dispose() {
    party.removeListener(_follow);
    party.hidden(this);
    _c?.removeListener(_place);
    _c?.dispose();
    _link?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      PokerRoomFor(_feed?.t.variant ?? PokerRoom.chosen, child: Builder(builder: _screen));

  Widget _screen(BuildContext context) {
    final feed = _feed, c = _c, ticket = _ticket;
    if (party.match?['id'] != _matchId && feed != null && !feed.t.over) return GameGone(party: party);
    // Watching: the live board is the screen (back goes to the party).
    if (_watching && feed != null) {
      return KeepAwake(
        on: party.match?['id'] == _matchId && party.playing,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(toParty(context));
          },
          child: TourneyBoardScreen(feed: feed, pace: widget.pace),
        ),
      );
    }
    if (feed == null || c == null || ticket == null) {
      return const Scaffold(body: Center(child: ToonSpinner()));
    }
    final m = party.match?['id'] == _matchId ? party.match : null;
    final me = feed.me;
    final over = m?['status'] == 'over' || feed.t.over;
    return KeepAwake(
      on: party.inGame && m != null && !over && (me?.live ?? false),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_leave());
        },
        child: Scaffold(
          backgroundColor: PokerRoom.paper,
          body: Zoom.game(
            child: SafeArea(
              child: Stack(
                children: [
                  ListenableBuilder(
                    listenable: c,
                    builder: (context, _) => GameLayout(
                      top: _Top(c: c, feed: feed, ticket: ticket, onLeave: _leave),
                      commentary: TableInfo(c: c),
                      table: TableView(c: c, felt: c.isDraw ? Felt.draw : Felt.green),
                      controls: ActionBar(c: c),
                      panelExtra: TourneyNews(feed: feed),
                    ),
                  ),
                  ReconnectingBar(on: party.trouble),
                  // Back from away: the hands folded for you meanwhile.
                  AwayNote(
                    listenable: feed,
                    count: () => feed.me?.autoFolds ?? 0,
                    checks: () => feed.me?.autoChecks ?? 0,
                    overTable: true,
                  ),
                  // Left with chips still in front of you (out already, the
                  // out card says so: nothing to rejoin).
                  if (party.leftGame && m != null && (me?.live ?? true))
                    Positioned.fill(
                      child: LeftCard(party: party, onLeave: () => toParty(context)),
                    )
                  else if (me != null && me.live && me.away && !over)
                    Positioned(
                      left: 0,
                      // On its side: over the table, clear of the panel's
                      // buttons.
                      right: GameLayout.isWide(MediaQuery.sizeOf(context))
                          ? GameLayout.panelWidth(MediaQuery.sizeOf(context).width)
                          : 0,
                      bottom: 12,
                      child: _SittingOut(onBack: () => unawaited(_link?.back())),
                    ),
                  if (_finalShow case final n?)
                    Positioned.fill(
                      child: FinalTableBanner(key: ValueKey('final $n'), feed: feed, pace: widget.pace),
                    ),
                  if (_draw)
                    Positioned.fill(
                      child: SeatDraw(
                        feed: feed,
                        pace: widget.pace,
                        // Gone as the cards go round.
                        showMs: max(1500, feed.t.startedAt - feed.now),
                        onDone: () {
                          if (mounted) setState(() => _draw = false);
                        },
                      ),
                    ),
                  // Out: as soon as the hand you went out in has been shown
                  // here (the referee settles it a moment later).
                  if (me != null && !over)
                    ListenableBuilder(
                      listenable: c,
                      builder: (context, _) {
                        final busted = c.outPlace != null || c.phase == TablePhase.finished;
                        if (me.live && !busted) return const SizedBox.shrink();
                        return Positioned.fill(
                          child: _OutCard(
                            feed: feed,
                            place: me.place ?? c.outPlace ?? feed.t.left + 1,
                            onWatch: _openBoard,
                            onLeave: _leave,
                          ),
                        );
                      },
                    ),
                  if (over && m != null)
                    Positioned.fill(
                      child: _Finished(
                        feed: feed,
                        party: party,
                        ticket: ticket,
                        face: _account.persona,
                        onBoard: _openBoard,
                        onLeave: () => toParty(context),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Back, the title and stake, who's left and the blinds clock.
class _Top extends StatelessWidget {
  const _Top({required this.c, required this.feed, required this.ticket, required this.onLeave});

  final LiveTableController c;
  final TourneyFeed feed;
  final StakeTicket ticket;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final side = SidePanel.of(context);
    return Padding(
      padding: side ? const EdgeInsets.fromLTRB(12, 4, 12, 2) : const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          ToonButton(
            key: const Key('leave tourney'),
            color: Toon.card,
            padding: const EdgeInsets.all(8),
            tooltip: 'Leave',
            onPressed: onLeave,
            child: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      // (A table of its own once the rest have broken up.)
                      feed.t.liveTables.length == 1 && feed.t.left > 1
                          ? 'Final table'
                          : 'Table ${c.tableNo + 1}',
                      maxLines: 1,
                      style: Toon.text(18, weight: FontWeight.w700),
                    ),
                    StakeBadge(ticket),
                  ],
                ),
                ListenableBuilder(
                  listenable: feed,
                  builder: (context, _) {
                    return Text(
                      clockLine(feed.t, feed.now, side: side),
                      key: const Key('tourney clock'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const SoundButton(),
          const SizedBox(width: 6),
          GuideButton(
            title: c.variant.label,
            stages: c.isDraw ? drawGuide : pokerGuide,
            current: () => pokerStage(c),
          ),
        ],
      ),
    );
  }
}

/// You're sitting out (your clock ran out, or your phone went quiet):
/// dealt in again once you say so.
class _SittingOut extends StatelessWidget {
  const _SittingOut({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Center(
    child: Pop(
      child: Container(
        key: const Key('sitting out'),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
        decoration: Toon.box(Toon.paper, radius: 16, shadow: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                'You\'re sitting out: your hands fold.',
                style: Toon.text(15, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 10),
            ToonButton(
              key: const Key('im back'),
              color: Toon.green,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: onBack,
              child: const Text("I'm back"),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Out before the end: your place, your prize (paid at the end), and the
/// rest to watch.
class _OutCard extends StatelessWidget {
  const _OutCard({required this.feed, required this.place, required this.onWatch, required this.onLeave});

  final TourneyFeed feed;

  /// Where you finished.
  final int place;
  final VoidCallback onWatch;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeRead(context) ?? Account();
    final t = feed.t;
    final prize = t.prizeFor(feed.pool, place);
    final cashed = place <= t.shares.length;
    return ColoredBox(
      color: Toon.ink.withValues(alpha: 0.55),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Pop(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: ToonBox(
                key: const Key('tourney out'),
                color: Toon.paper,
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Face(feed.you, size: 64),
                    const SizedBox(height: 8),
                    Text(
                      'Out in ${ordinal(place)}',
                      textAlign: TextAlign.center,
                      style: Toon.text(28, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      cashed
                          ? (prize > 0
                                ? 'In the money! ${account.money(prize)} is yours when it ends.'
                                : 'In the money: ${ordinal(place)} of ${t.field}.')
                          : '${place - 1} still in. Watch the rest: every table, every card.',
                      textAlign: TextAlign.center,
                      style: Toon.text(16, weight: FontWeight.w500),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: ToonButton(
                            key: const Key('over leave'),
                            color: Toon.card,
                            onPressed: onLeave,
                            child: const FittedBox(child: Text('Back to party', maxLines: 1)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ToonButton(
                            key: const Key('watch rest'),
                            color: Toon.red,
                            onPressed: onWatch,
                            child: const FittedBox(child: Text('Watch the rest', maxLines: 1)),
                          ),
                        ),
                      ],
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

/// It's over: the champion, your place and prize, the podium.
class _Finished extends StatelessWidget {
  const _Finished({
    required this.feed,
    required this.party,
    required this.ticket,
    required this.face,
    required this.onBoard,
    required this.onLeave,
  });

  final TourneyFeed feed;
  final PartyService party;
  final StakeTicket ticket;
  final Persona face;
  final VoidCallback onBoard;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.maybeRead(context) ?? Account();
    final t = feed.t;
    final me = feed.me;
    final standings = t.standings;
    final place = me == null ? null : (me.place ?? standings.indexOf(me) + 1);
    final champ = standings.firstOrNull;
    final m = party.match;
    // Stopped early, the host's say: "Ask for a rematch" (it's the host's).
    final again = party.rematchButton(m);
    final ended = (m?['result'] as Map?)?['reason'] == 'ended';
    final level = ended && t.left == t.field && t.entrants.every((e) => e.stack == t.entrants.first.stack);
    return RecordGame(
      // (Stopped early isn't a result.)
      me == null || ended ? null : feed.recap ??= tourneyRecap(feed, me),
      child: GameOverCard(
        face: face,
        won: place == 1 && !ended,
        title: ended
            ? 'The game was ended'
            : place == 1
            ? 'Champion!'
            : place == null
            ? 'It\'s over'
            : 'You finished ${ordinal(place)}',
        subtitle: ended
            ? level || place == null
                  ? 'Everyone was level: no places this time.'
                  : 'You stood ${ordinal(place)}, as the chips were.'
            : place == 1
            ? 'You beat all ${t.field} players.'
            : '${champ?.name ?? 'Someone'} won the tournament.',
        ticket: ticket,
        extra: Column(
          key: const Key('podium'),
          children: [
            for (final (k, e) in standings.take(level ? 0 : t.shares.length).indexed)
              Text(
                '${ordinal(e.place ?? k + 1)}  ${e.name}'
                '${feed.pool > 0 ? '  ${account.money(t.prizeFor(feed.pool, e.place ?? k + 1))}' : ''}',
                style: Toon.text(
                  15,
                  weight: e.id == party.uid ? FontWeight.w700 : FontWeight.w500,
                  color: e.id == party.uid ? Toon.fg : Toon.muted,
                ),
              ),
          ],
        ),
        onAgain: again.press,
        againLabel: again.label == 'Rematch' ? 'Play again' : again.label,
        leaveLabel: 'Back to party',
        onLeave: onLeave,
      ),
    );
  }
}

// --- Setting it up in the Poker Lounge ------------------------------------------

/// The party's tournament in the lounge: how it works, and the host's
/// picks (field, seating, buy-in).
const partyTourneyMode = LoungeMode(
  id: 'party tourney',
  name: 'Party Tournament',
  tagline: 'Outlast the field. And each other.',
  icon: Icons.emoji_events_rounded,
  color: Lounge.sky,
  open: true,
  line: 'Your party in a bigger field. Outlast everyone, friends included.',
  steps: [
    (Icons.groups_rounded, 'Fill the seats', 'Bots take the empty ones'),
    (Icons.trending_up_rounded, 'Survive', 'Blinds rise every 3 minutes'),
    (Icons.payments_rounded, 'Get paid', 'The top places share the pool'),
  ],
  how: [
    'A field of 12, 18 or 27 at tables of six, everyone on 1,500 chips. Bots fill the empty seats.',
    'The draw spreads your party around the tables. Together puts you all at one.',
    'Tap LIVE for every table and the chip counts. Once you\'re out, watch any table with the cards up.',
    'With a buy-in, the top three share the pool (the top four of 27).',
    'If you leave or run out of time, your hands fold. Come back whenever you like.',
  ],
);

/// The Party Tournament page (Friend mode, in the Poker Lounge).
class PartyTourneyScreen extends StatelessWidget {
  const PartyTourneyScreen({super.key, required this.party});

  final PartyService party;

  @override
  Widget build(BuildContext context) => PokerRoomLight(
    child: Builder(
      builder: (context) => LoungeRoom(
        key: const Key('mode party tourney'),
        title: partyTourneyMode.name,
        line: partyTourneyMode.line,
        steps: partyTourneyMode.steps,
        onHow: () => openHow(context, partyTourneyMode),
        offers: [PartyTourneySetup(party: party)],
      ),
    ),
  );
}

/// The host's picks and Start.
class PartyTourneySetup extends StatefulWidget {
  const PartyTourneySetup({super.key, required this.party});

  final PartyService party;

  @override
  State<PartyTourneySetup> createState() => _PartyTourneySetupState();
}

class _PartyTourneySetupState extends State<PartyTourneySetup> {
  var _field = tournamentPlayers;
  var _together = false;
  var _buyIn = 0;
  var _busy = false;

  /// The buy-ins, as the lounge's own (none, Regular, Main Event).
  static const buyIns = [0, 500, 5000];

  /// The bots play as the lounge's at the same buy-in.
  static String _level(int buyIn) => switch (buyIn) {
    0 => 'easy',
    500 => 'normal',
    _ => 'hard',
  };

  Future<void> _start() async {
    final party = widget.party;
    setState(() => _busy = true);
    final options = {
      'field': _field,
      'seating': _together ? 'together' : 'draw',
      'level': _level(_buyIn),
      if (AccountScope.read(context).poker case final v when v != PokerVariant.holdem) 'game': v.name,
    };
    final error = party.mode == 'vote'
        ? await party.vote('tourney', stake: _buyIn, options: options)
        : await party.start('tourney', stake: _buyIn, options: options);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      toonSnack(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final party = widget.party;
    TextStyle text(double size, {FontWeight weight = FontWeight.w600, Color color = Lounge.cream}) =>
        TextStyle(fontFamily: 'Fredoka', fontSize: size, fontWeight: weight, color: color, height: 1.3);
    Widget pick<T>(String label, List<(T, String)> options, T value, void Function(T) onPick) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: text(15, weight: FontWeight.w700, color: Lounge.dim),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (v, name) in options)
                ToonButton(
                  key: Key('$label $v'),
                  color: v == value ? Lounge.gold : Lounge.night,
                  radius: 12,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  onPressed: () => setState(() => onPick(v)),
                  child: Text(
                    name,
                    style: text(15, weight: FontWeight.w700, color: v == value ? Lounge.night : Lounge.cream),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    return ListenableBuilder(
      listenable: party,
      builder: (context, _) {
        final pool = _buyIn * _field;
        final shares = Tournament.paidFor(_field);
        // Joined after it started: the party's own note says what's on.
        final on = partyGameOn(party);
        final playing = on != null;
        final vote = party.mode == 'vote';
        final canPick = party.canStart || vote;
        final people = party.size;
        final why = !party.inParty
            ? 'Playing with friends needs the internet.'
            : playing
            ? (on == 'tourney'
                  ? 'The tournament is on.${party.seat < 0 ? ' You’re in the next one.' : ''}'
                  : 'Your party is playing ${gameById(on)?.name ?? 'a game'}. Finish it first.')
            : people < 2
            ? 'Needs 2+ players: invite a friend.'
            : !canPick
            ? '${party.hostName} picks and starts it. It opens here by itself.'
            : null;
        return Container(
          key: const Key('party tourney setup'),
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Lounge.panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Lounge.gold, width: 2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const PokerSwitch(),
              const SizedBox(height: 10),
              pick('Players', [for (final f in tournamentFields) (f, '$f')], _field, (v) => _field = v),
              pick(
                'Seating',
                const [(false, 'The draw'), (true, 'Together')],
                _together,
                (v) => _together = v,
              ),
              pick(
                'Buy-in',
                [for (final b in buyIns) (b, b == 0 ? 'For fun' : account.money(b))],
                _buyIn,
                (v) => _buyIn = v,
              ),
              Text(
                '${tablesFor(_field)} tables · ${people.clamp(0, _field)} of you, ${_field - people} bots'
                '${pool > 0 ? ' · pool ${account.money(pool)}, top ${shares.length} paid' : ' · for fun'}',
                key: const Key('tourney summary'),
                style: text(14, weight: FontWeight.w500, color: Lounge.dim),
              ),
              const SizedBox(height: 12),
              if (why != null)
                Text(
                  why,
                  key: const Key('tourney why'),
                  style: text(15, color: Lounge.lamp),
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: ToonButton(
                    key: const Key('start tourney'),
                    color: Lounge.gold,
                    onPressed: _busy || party.busy ? null : _start,
                    child: Text(
                      vote ? 'Vote for it' : 'Start the tournament',
                      style: text(17, weight: FontWeight.w700, color: Lounge.night),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
