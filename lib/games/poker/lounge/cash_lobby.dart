import 'dart:async';
import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/online/cash_service.dart';
import '../../../core/online/features.dart';
import '../../../core/online/doing.dart';
import '../../../core/online/party.dart';
import '../../../core/online/where_switch.dart';
import '../../../core/session/away.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/session/seats.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/toon.dart';
import '../../../features/party/party_call.dart';
import '../../../features/party/version_notice.dart';
import '../ui/cash_screen.dart';
import 'cash_table_card.dart';
import 'lounge_kit.dart';
import 'lounge_modes.dart';
import '../../../core/web/desktop.dart';

/// The cash tables as this phone sees them when it can't reach the shared
/// ones: the same four tables, their bots playing on in their own time
/// (worked out from the clock, so they've moved on when you come back).
abstract final class LocalCashTables {
  /// A fresh table every half hour, played forward to now.
  static const _window = 30 * 60 * 1000;

  static List<CashTableState> at(int now, [PokerVariant game = PokerVariant.holdem]) => [
    for (final stake in CashStake.of(game)) table(stake, now),
  ];

  static CashTableState table(CashStake stake, int now) {
    final w = now ~/ _window;
    final seed = stake.index * 100003 + w;
    final t = CashTableState.fresh(stake, Random(seed), w * _window);
    t.simulate(now, Random(seed ^ 0x5eed));
    return t;
  }
}

/// Cash Games: one table per stake, always running. Pick one, choose how
/// much to sit down with, and play. Your pips are the chips.
class CashLobbyScreen extends StatefulWidget {
  const CashLobbyScreen({super.key, this.now, this.pace = 1});

  /// The clock (tests).
  final int Function()? now;
  final double pace;

  @override
  State<CashLobbyScreen> createState() => _CashLobbyScreenState();
}

class _CashLobbyScreenState extends State<CashLobbyScreen> {
  /// The tables shown: the shared ones when the server answers, else this
  /// phone's (marked Local). Never waits on the network to show something.
  late List<CashTableState> _tables = LocalCashTables.at(_now(), _game);

  /// The lounge's poker: its four tables.
  late final PokerVariant _game = (AccountScope.maybeRead(context) ?? Account()).poker;

  /// Opening: waiting a moment for the shared tables before showing any
  /// (so this phone's don't flash up first).
  var _finding = false;
  var _online = false;

  /// The switch: shared tables (Online) or this phone's (Local).
  var _want = false;

  /// The shared tables are closed for now (a moderators' switch): this
  /// device's tables, and no switch to somewhere that isn't there.
  var _closed = false;

  /// Online picked but the shared tables couldn't be reached.
  String? _problem;

  /// You're seated at this shared table (the app was closed at it).
  String? _mine;

  /// You're seated at a Blackjack table (one seat at a time).
  Doc? _elsewhere;
  Map<String, Doc> _docs = const {};

  /// The first look is taking a while: the tables are waking up (the
  /// referee sleeps when nobody's been on for a while).
  var _waking = false;
  Timer? _wakeNote;
  Timer? _refresh;
  CashService? _service;

  int _now() => widget.now?.call() ?? DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    final party = PlaySetupScope.read(context)?.party;
    if (party != null) {
      _service = CashService(party);
      // Known closed from the last answer: no waiting on them.
      _closed = Features.of(party)?.sharedTables == false;
      _finding = !_closed;
      _want = !_closed;
    }
    unawaited(_load(first: true));
    // The tables move on while you watch; offline, it keeps trying. Only
    // while you're looking: not from the background, nor from under the
    // table you sat down at (coming back from it loads afresh).
    _refresh = awakeTimer(const Duration(seconds: 15), (_) {
      if (mounted && (ModalRoute.isCurrentOf(context) ?? true)) unawaited(_load());
    });
  }

  Future<void> _load({bool first = false}) async {
    final service = _service;
    if (service != null && _want) {
      try {
        // The first look waits longer (it may be signing in, or the referee
        // waking up: "Waking the tables…" after a moment); after that it
        // keeps trying in the background.
        if (first) {
          _wakeNote = Timer(PartyService.wakeSaid, () {
            if (mounted && _finding) setState(() => _waking = true);
          });
        }
        final r = await service.lobby(
          game: _game,
          limit: Duration(seconds: first ? 25 : 8),
        );
        _wakeNote?.cancel();
        if (!mounted) return;
        // Closed, and you're not still sitting at one: this device's tables.
        _closed = !r.shared && r.mine == null;
        if (_closed) {
          _want = false;
        } else {
          setState(() {
            _finding = false;
            _waking = false;
            _elsewhere = r.elsewhere;
            _online = true;
            _problem = null;
            _mine = r.mine;
            _docs = {for (final d in r.tables) '${d['stake']}': d};
            _tables = [for (final d in r.tables) CashTableState.fromJson(d)];
          });
          return;
        }
      } on Object {
        // No connection, or the server's down: say so (Local is a tap away).
        _wakeNote?.cancel();
        if (!mounted) return;
        setState(() {
          _finding = false;
          _waking = false;
          _online = false;
          _tables = const [];
          _problem = "Can't reach the online tables right now. Try Local, or wait a moment.";
        });
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _finding = false;
      _online = false;
      _mine = null;
      _problem = null;
      _tables = LocalCashTables.at(_now(), _game);
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _wakeNote?.cancel();
    super.dispose();
  }

  Future<void> _open(Doc doc) async {
    // Your other device follows the referee: it isn't to open this one too.
    Seats.opening = 'cash:${doc['stake']}';
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DoingMark(
          doing: DoingNow('cash', game: 'holdem', id: '${doc['stake'] ?? ''}'),
          child: CashScreen.online(service: _service!, doc: doc, pace: widget.pace),
        ),
      ),
    );
    if (mounted) unawaited(_load());
  }

  Future<void> _sit(CashTableState table) async {
    final account = AccountScope.read(context);
    // Back at your seat (the app was closed at this table).
    if (_online && _mine == table.stake.name) return _open(_docs[_mine]!);
    // One seat at a time: another cash table or a Blackjack table is left
    // first (after asking). Any cash table is a game without your party:
    // it leaves the party (and its game) first, after asking.
    final party = _service?.party;
    final here = 'at ${table.stake.called}';
    if (!await playWithoutParty(context) || !mounted) return;
    if (_online && party != null) {
      final other = _mine != null
          ? <String, Object?>{'kind': 'cash', 'id': _mine, 'name': _called(_mine!)}
          : _elsewhere;
      if (!await leaveOtherTable(context, party, other, here) || !mounted) return;
      setState(() {
        _mine = null;
        _elsewhere = null;
      });
    }
    // Pick an open seat (a full table: a bot gets up for you).
    int? seat;
    if (table.seats.contains(null)) {
      seat = await chooseSeat(context, table);
      if (seat == null || !mounted) return;
    }
    final pips = await chooseBuyIn(context, stake: table.stake, balance: account.balance);
    if (pips == null || !mounted) return;
    if (_online) {
      try {
        // Set before sitting: the referee notes the seat (for your other
        // devices) before its answer comes back here.
        Seats.opening = 'cash:${table.stake.name}';
        final doc = await _service!.sit(table.stake, pips, seat: seat);
        if (mounted) await _open(doc);
        return;
      } on OnlineError catch (e) {
        Seats.opening = null;
        // The table's rules are newer than this app's: the store.
        if (e.status == 426) {
          if (mounted) await showUpdateNeeded(context, e.message);
          return;
        }
        if (mounted) {
          toonSnack(context, e.message);
        }
        return;
      } on Object {
        Seats.opening = null;
        // Lost the connection just now: play here instead.
        if (!mounted) return;
        setState(() => _online = false);
        if (!await playWithoutParty(context)) return;
      }
    }
    if (!mounted) return;
    account.cashIn(pips);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DoingMark(
          doing: DoingNow('cash', game: 'holdem', id: table.stake.name),
          child: CashScreen(table: table, buyIn: pips, seat: seat, pace: widget.pace),
        ),
      ),
    );
    if (mounted) unawaited(_load());
  }

  static String _called(String stake) => CashStake.values.asNameMap()[stake]?.called ?? 'the cash table';

  void _switch(bool online) {
    if (_service == null) {
      toonSnack(context, "Online isn't available right now: playing Local.");
      return;
    }
    setState(() {
      _want = online;
      _finding = online;
    });
    unawaited(_load(first: true));
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final friends = {
      for (final m in PlaySetupScope.of(context).party?.members ?? const <PartyMember>[])
        if (!m.you) m.uid,
    };
    return Scaffold(
      backgroundColor: Lounge.navy,
      body: DecoratedBox(
        // The lamp over the room, as in the lounge.
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -1.1),
            radius: 1.3,
            colors: [Lounge.glow, Lounge.navy, Lounge.night],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final top = [
                LoungeHeader(
                  title: 'Cash Games',
                  subtitle: _game == PokerVariant.draw ? 'Five-card draw' : "Texas Hold'em",
                  balance: account.money(account.balance),
                  backKey: const Key('lobby back'),
                  balanceKey: const Key('lobby balance'),
                  trailing: _closed
                      ? null
                      : KeyedSubtree(
                          key: Key(
                            _finding
                                ? 'finding'
                                : _online
                                ? 'online tables'
                                : 'local tables',
                          ),
                          child: WhereSwitch(online: _want, onChanged: _switch),
                        ),
                ),
                const SizedBox(height: 12),
                _Welcome(online: _want),
                const SizedBox(height: 14),
                if (_problem != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      _problem!,
                      key: const Key('online problem'),
                      style: Toon.text(14, weight: FontWeight.w600, color: Lounge.gold),
                    ),
                  ),
              ];
              Widget tables(double room) {
                if (_finding) {
                  return Padding(
                    key: const Key('finding tables'),
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        const ToonSpinner(),
                        const SizedBox(height: 12),
                        Text(
                          _waking ? 'Waking the tables…' : 'Finding the tables…',
                          style: Toon.text(15, color: Lounge.dim),
                        ),
                      ],
                    ),
                  );
                }
                final cols = room >= 640 ? 2 : 1;
                return Wrap(
                  spacing: 14,
                  runSpacing: 16,
                  children: [
                    for (final t in _tables)
                      SizedBox(
                        width: (room - (cols - 1) * 14) / cols,
                        child: CashTableCard(
                          table: t,
                          balance: account.balance,
                          yours: _online && _mine == t.stake.name,
                          friends: friends,
                          onSit: () => _sit(t),
                        ),
                      ),
                  ],
                );
              }

              // A phone on its side: what it is on the left, the tables on
              // the right, each scrolling by itself.
              if (box.maxWidth > box.maxHeight * 1.15 && box.maxWidth >= 560 && box.maxHeight < 560) {
                final side = gutter(box.maxWidth, 980);
                final left = (box.maxWidth - 2 * side) * 0.42;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: side + left,
                      child: SingleChildScrollView(
                        padding: EdgeInsets.fromLTRB(side, 10, 8, 16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: top),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        key: const Key('cash lobby'),
                        padding: EdgeInsets.fromLTRB(8, 12, side, 20),
                        child: tables(box.maxWidth - 2 * side - left - 16),
                      ),
                    ),
                  ],
                );
              }
              final side = gutter(box.maxWidth, 980);
              return SingleChildScrollView(
                key: const Key('cash lobby'),
                padding: EdgeInsets.fromLTRB(side, 12, side, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...top, tables(box.maxWidth - 2 * side)],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// What to expect, in a breath: sit down, play, cash out. The rest is
/// behind "How it works".
class _Welcome extends StatelessWidget {
  const _Welcome({required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) {
    Widget step(IconData icon, String title, String line) => Expanded(
      child: Column(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Lounge.gold,
              shape: BoxShape.circle,
              border: Border.all(color: Lounge.night, width: 2.5),
            ),
            child: Icon(icon, size: 21, color: Lounge.night),
          ),
          const SizedBox(height: 5),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Toon.text(14, weight: FontWeight.w700, color: Lounge.cream),
          ),
          Text(
            line,
            textAlign: TextAlign.center,
            style: Toon.text(12, weight: FontWeight.w500, color: Lounge.dim),
          ),
        ],
      ),
    );
    return LoungePanel(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        children: [
          Text(
            online
                ? 'Poker for as long as you like, at tables that never close. Anyone can pull up a chair.'
                : 'Poker for as long as you like, at tables that never close.',
            textAlign: TextAlign.center,
            style: Toon.text(15, weight: FontWeight.w600, color: Lounge.cream),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              step(Icons.event_seat_rounded, 'Sit down', 'Your balance is your chips'),
              const SizedBox(width: 8),
              step(Icons.style_rounded, 'Play', 'As many hands as you want'),
              const SizedBox(width: 8),
              step(Icons.payments_rounded, 'Cash out', 'Keep what\'s in front of you'),
            ],
          ),
          Tappable(
            key: const Key('cash info'),
            radius: 10,
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const LoungeModeScreen(mode: LoungeMode.cash))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'How it works',
                    style: Toon.text(14, weight: FontWeight.w700, color: Lounge.gold),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 20, color: Lounge.gold),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Where to sit: the table from above, the open seats to tap. Null if you
/// change your mind.
Future<int?> chooseSeat(BuildContext context, CashTableState table) => showModalBottomSheet<int>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: Lounge.navy,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      key: const Key('pick seat'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Pick a seat · ${table.stake.label}',
            style: Toon.text(22, weight: FontWeight.w700, color: Lounge.gold),
          ),
          const SizedBox(height: 4),
          Text(
            Desktop.words('Tap an open seat.'),
            style: Toon.text(14, weight: FontWeight.w500, color: Lounge.dim),
          ),
          const SizedBox(height: 14),
          // The table fits the screen either way up.
          SizedBox(
            height: min(MediaQuery.sizeOf(context).width / 1.5, MediaQuery.sizeOf(context).height * 0.5),
            child: LayoutBuilder(
              builder: (context, box) {
                final h = box.maxHeight, w = min(box.maxWidth, h * 1.6);
                // Round the felt, clockwise from the bottom.
                Offset spot(int i) {
                  final a = pi / 2 + i * 2 * pi / cashSeats;
                  return Offset(w / 2 + cos(a) * w * 0.40, h / 2 + sin(a) * h * 0.36);
                }

                return Center(
                  child: SizedBox(
                    width: w,
                    child: Stack(
                      children: [
                        Positioned(
                          left: w * 0.14,
                          right: w * 0.14,
                          top: h * 0.18,
                          bottom: h * 0.18,
                          child: Container(
                            decoration: BoxDecoration(
                              color: cashFelt(table.stake).felt,
                              borderRadius: BorderRadius.circular(h),
                              border: Border.all(color: cashFelt(table.stake).rail, width: 8),
                            ),
                          ),
                        ),
                        for (var i = 0; i < cashSeats; i++)
                          Positioned(
                            left: spot(i).dx - 34,
                            top: spot(i).dy - 30,
                            width: 68,
                            height: 60,
                            child: table.seats[i] == null
                                ? GestureDetector(
                                    key: Key('pick seat $i'),
                                    onTap: () => Navigator.pop(context, i),
                                    child: Column(
                                      children: [
                                        Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: Lounge.gold,
                                            shape: BoxShape.circle,
                                            border: Border.all(color: Lounge.night, width: 2.5),
                                          ),
                                          child: Icon(Icons.add_rounded, color: Lounge.night),
                                        ),
                                        Text(
                                          'Sit here',
                                          style: Toon.text(11, weight: FontWeight.w700, color: Lounge.lamp),
                                        ),
                                      ],
                                    ),
                                  ).clickable
                                : Column(
                                    children: [
                                      Face(
                                        table.seats[i]!.bot
                                            ? Persona.bot(
                                                table.seats[i]!.name,
                                                Look.values.asNameMap()[table.seats[i]!.look] ?? Look.cap,
                                              )
                                            : Persona(
                                                name: table.seats[i]!.name,
                                                look: Look.headband,
                                                avatar: table.seats[i]!.avatar == null
                                                    ? Avatar.forName(table.seats[i]!.name)
                                                    : Avatar.fromJson(table.seats[i]!.avatar!),
                                              ),
                                        size: 40,
                                      ),
                                      Text(
                                        table.seats[i]!.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Toon.text(11, weight: FontWeight.w600, color: Lounge.cream),
                                      ),
                                    ],
                                  ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  ),
);
