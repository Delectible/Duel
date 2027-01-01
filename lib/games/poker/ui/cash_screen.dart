import 'package:duel/core/theme/desktop.dart';
import 'dart:async';
import 'dart:math';

import 'package:duel_engine/poker/cash.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';
import '../../../features/friends/other_devices.dart';
import '../../../features/settings/sound_controls.dart';

import '../../../core/account/account.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/cash_service.dart';
import '../../../core/online/party.dart';
import '../../../core/online/reconnecting.dart';
import '../../../core/online/screen_kind.dart';
import '../../../core/session/seats.dart';
import '../../../core/cards/card_view.dart';
import '../../../core/table/away_note.dart';
import '../../../core/table/felts.dart';
import '../../../core/table/left_table.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/poker_room.dart';
import '../../../core/theme/toon.dart';
import 'action_bar.dart';
import 'poker_controller.dart';
import 'poker_guide.dart';
import 'table_stats.dart';
import 'table_view.dart';
import '../../../core/session/screen_awake.dart';

/// A table's price of play in a few words: "Blinds 25 / 50", or at the
/// Kitchen Table "No blinds · 5 to play".
/// [short]: for the table's top bar ("5 to play": the table says the rest).
String stakeRates(CashStake s, {bool short = false}) => s.toPlay > 0
    ? '${short ? '' : 'No blinds · '}${chips(s.toPlay)} to play'
    : 'Blinds ${chips(s.smallBlind)} / ${chips(s.bigBlind)}';

/// How many pips to sit down (or buy back in, or top up) with: from the
/// table's minimum (or [least]) up to its full buy-in, never more than
/// you have. Null if you change your mind.
Future<int?> chooseBuyIn(
  BuildContext context, {
  required CashStake stake,
  required int balance,
  String title = 'Buy in',
  String action = 'Sit down',
  int? most,
  int? least,
}) {
  final bb = stake.bigBlind;
  final top = min(most ?? stake.maxBuyIn, balance);
  final bottom = min(least ?? stake.minBuyIn, top);
  if (top <= 0) return Future.value(null);
  var pick = top;
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: Toon.paper,
    builder: (context) => StatefulBuilder(
      builder: (context, set) => SafeArea(
        child: SingleChildScrollView(
          key: const Key('buy in'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$title · ${stake.label}', style: Toon.text(22, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '${stakeRates(stake)} · ${chips(bottom)} to ${chips(top)}',
                style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  chips(pick),
                  key: const Key('buy in amount'),
                  style: Toon.text(34, weight: FontWeight.w800),
                ),
              ),
              Center(
                child: Text(
                  stake.toPlay > 0
                      ? '${(pick / stake.toPlay).round()} times the ${chips(stake.toPlay)} to play'
                      : '${(pick / bb).round()} big blinds',
                  style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                ),
              ),
              if (top > bottom)
                Slider(
                  key: const Key('buy in slider'),
                  value: pick.toDouble(),
                  min: bottom.toDouble(),
                  max: top.toDouble(),
                  divisions: max(1, (top - bottom) ~/ bb),
                  onChanged: (v) => set(() => pick = (v / bb).round() * bb),
                ),
              const SizedBox(height: 8),
              ToonButton(
                key: const Key('buy in go'),
                color: Toon.green,
                onPressed: () => Navigator.pop(context, pick.clamp(bottom, top)),
                child: Text(action),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A cash table on this phone. Your chips come from your balance and go
/// back to it when you leave.
class CashScreen extends StatefulWidget {
  const CashScreen({super.key, required this.table, required this.buyIn, this.seat, this.pace = 1, this.seed})
    : service = null,
      doc = null;

  /// At a shared table online (already seated: [doc] is the table).
  CashScreen.online({super.key, required CashService this.service, required Doc this.doc, this.pace = 1})
    : table = CashTableState.fromJson(doc),
      buyIn = 0,
      seat = null,
      seed = null;

  final CashTableState table;
  final int buyIn;

  /// The open seat you picked (local tables).
  final int? seat;
  final CashService? service;
  final Doc? doc;
  final double pace;
  final int? seed;

  @override
  State<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends State<CashScreen> {
  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late final PokerController _c = (widget.service == null
      ? CashController.sit(
          table: widget.table,
          buyIn: widget.buyIn,
          seat: widget.seat,
          you: _account.persona,
          pace: widget.pace,
          rng: widget.seed == null ? null : Random(widget.seed),
          onChips: _account.cashChips,
        )
      : OnlineCashController.forTable(
          widget.service!,
          widget.doc!,
          you: _account.persona,
          pace: widget.pace,
          clock: () => widget.service!.party.clockNow,
        ));

  /// What the table has seen of everyone, kept while you're at it: closing
  /// the app doesn't make you start reading them again.
  void _notes() {
    final key = '${_onlineTable ? 'cash' : 'local'}:${stake.name}';
    final kept = _account.tableNotes(key);
    final bot = _account.botGame;
    final back = _onlineTable
        ? DateTime.now().millisecondsSinceEpoch - (kept?['at'] as int? ?? 0) < _remembered.inMilliseconds
        : bot?['game'] == 'cash' && bot?['stake'] == stake.name;
    if (back) _c.takeNotes(kept);
    _c.afterHand = () =>
        _account.noteTable(key, {..._c.notes(), 'at': DateTime.now().millisecondsSinceEpoch});
  }

  /// A shared table: how long after your last hand there it's still the
  /// same evening.
  static const _remembered = Duration(hours: 2);

  CashStake get stake => widget.table.stake;

  bool get _onlineTable => widget.service != null;
  CashController? get _local => _c is CashController ? _c : null;
  OnlineCashController? get _online => _c is OnlineCashController ? _c : null;
  int get _chips => _local?.yourChips ?? _online!.yourChips;
  int get _maxTopUp => _local?.maxTopUp ?? _online!.maxTopUp;
  int get _pendingTopUp => _local?.pendingTopUp ?? _online!.pendingTopUp;

  void _say(String text) => toonSnack(context, text);

  @override
  void initState() {
    super.initState();
    _notes();
    _c.onCashHand = _account.cashHand;
    _c.start();
    // One seat at a time: what takes you elsewhere (your party's game)
    // cashes you out here first.
    Seats.hold(
      this,
      HeldSeat(
        name: stake.called,
        cost: () => '${chips(_chips)} chips go back to your balance.',
        leave: _standUp,
        where: _onlineTable ? 'cash:${stake.name}' : null,
        close: _closeHere,
      ),
    );
    // Reopening the app comes back here while you're seated (a local
    // table: your chips stay on it, as a bot game in progress).
    if (_onlineTable) {
      _account.seatedAt = 'cash:${stake.name}';
      _c.addListener(_leftIdle);
    } else {
      _account.saveBotGame({
        'game': 'cash',
        'stake': stake.name,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  @override
  void dispose() {
    Seats.release(this);
    _c.dispose();
    super.dispose();
  }

  /// You got up on another of your devices: this one closes the table
  /// (the referee has already stood you up there).
  void _closeHere() {
    if (!mounted) return;
    _account.seatedAt = null;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final nav = Navigator.of(context);
    nav.popUntil((r) => r == route);
    nav.pop();
  }

  /// The referee stood you up for being away (the app was in the
  /// background over five minutes): the table closes and says so.
  void _leftIdle() {
    final note = _online?.leftIdle;
    if (note == null || !mounted) return;
    _c.removeListener(_leftIdle);
    Seats.release(this);
    _account.seatedAt = null;
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    if (route != null && route.isActive) {
      nav.popUntil((r) => r == route);
      nav.pop();
    }
    unawaited(showLeftTable(nav.context, cash: true, note: note));
  }

  /// Gets up: chips back to your balance (online: the referee's, after
  /// the hand you're in).
  Future<void> _standUp() async {
    Seats.release(this);
    _c.leaving();
    if (_online case final online?) {
      _account.seatedAt = null;
      await online.leave();
      return;
    }
    _account.cashOut(_chips);
  }

  var _going = false;

  Future<void> _leave() async {
    if (_going) return;
    final chipsNow = _chips;
    final midHand = _c.youAreIn && _c.hand?.result == null;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: ToonBox(
          color: Toon.paper,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Cash out?', style: Toon.text(22, weight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                '${chips(chipsNow)} chips go back to your balance.'
                '${midHand ? ' You\'re in a hand: what you\'ve bet stays in the pot.' : ''}',
                textAlign: TextAlign.center,
                style: Toon.text(16, weight: FontWeight.w500),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ToonButton(
                      key: const Key('stay'),
                      color: Toon.card,
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Stay'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ToonButton(
                      key: const Key('cash out'),
                      color: Toon.green,
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Cash out'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted || _going) return;
    _going = true;
    if (_online != null) {
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      await _standUp();
      navigator.pop();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Cashed out.')));
      return;
    }
    Seats.release(this);
    _c.leaving();
    final net = _account.cashOut(_chips);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            net == 0
                ? 'Cashed out: broke even.'
                : net > 0
                ? 'Cashed out: up ${_account.money(net)}.'
                : 'Cashed out: down ${_account.money(-net)}.',
          ),
        ),
      );
  }

  Future<void> _topUp() async {
    final pips = await chooseBuyIn(
      context,
      stake: stake,
      balance: _account.balance,
      title: 'Top up',
      action: 'Add chips',
      most: _maxTopUp,
      least: stake.bigBlind,
    );
    if (pips == null || !mounted) return;
    if (_online case final online?) {
      final e = await online.topUp(pips);
      if (e != null && mounted) _say(e);
      return;
    }
    _account.cashIn(pips);
    _local!.topUp(pips);
  }

  Future<void> _rebuy() async {
    final pips = await chooseBuyIn(context, stake: stake, balance: _account.balance, title: 'Buy back in');
    if (pips == null || !mounted) return;
    if (_online case final online?) {
      final e = await online.rebuy(pips);
      if (e != null && mounted) _say(e);
      return;
    }
    _account.cashIn(pips);
    _local!.rebuy(pips);
  }

  @override
  // At a shared table online: the screen stays on.
  Widget build(BuildContext context) => KeepAwake(on: widget.service != null, child: _screen(context));

  Widget _screen(BuildContext context) => PokerRoomFor(stake.game, child: Builder(builder: _room));

  Widget _room(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      backgroundColor: PokerRoom.paper,
      body: Zoom.game(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) => Stack(
              children: [
                GameLayout(
                  top: _CashHud(
                    c: _c,
                    name: stake.label,
                    online: _onlineTable,
                    pending: _pendingTopUp,
                    onLeave: _leave,
                    onTopUp: _account.balance > 0 && _maxTopUp > 0 ? _topUp : null,
                  ),
                  commentary: TableInfo(c: _c),
                  table: Builder(
                    builder: (context) {
                      final felt = cashFelt(stake);
                      return GoldCards(
                        on: felt.gold,
                        child: StopSkippingCorner(
                          show: _c.canAutoSkip,
                          child: TableView(c: _c, felt: felt),
                        ),
                      );
                    },
                  ),
                  controls: ActionBar(c: _c),
                ),
                // The line's down: the chip every online screen shows.
                if (_online case final online?) ReconnectingBar(on: online.trouble),
                // Back from away: the hands folded for you meanwhile.
                if (_online case final online?)
                  AwayNote(
                    listenable: online,
                    count: () => online.autoFolds,
                    checks: () => online.autoChecks,
                    overTable: true,
                  ),
                if (_c.phase == TablePhase.finished)
                  Positioned.fill(
                    child: Material(
                      type: MaterialType.transparency,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: ToonBox(
                            key: const Key('busted'),
                            color: Toon.paper,
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Out of chips', style: Toon.text(24, weight: FontWeight.w700)),
                                const SizedBox(height: 6),
                                Text(
                                  _account.balance >= stake.bigBlind
                                      ? 'Buy back in, or call it a night.'
                                      : 'Not enough ${_account.currency.noun} to buy back in here.',
                                  textAlign: TextAlign.center,
                                  style: Toon.text(15, weight: FontWeight.w500),
                                ),
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ToonButton(
                                        key: const Key('busted leave'),
                                        color: Toon.card,
                                        onPressed: () {
                                          Seats.release(this);
                                          if (_online case final online?) {
                                            _account.seatedAt = null;
                                            unawaited(online.leave());
                                          } else {
                                            _account.cashOut(0);
                                          }
                                          Navigator.of(context).pop();
                                        },
                                        child: const Text('Leave'),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: ToonButton(
                                        key: const Key('rebuy'),
                                        color: Toon.green,
                                        onPressed: _account.balance >= stake.bigBlind ? _rebuy : null,
                                        child: const Text('Buy in'),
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
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _CashHud extends StatelessWidget {
  const _CashHud({
    required this.c,
    required this.name,
    required this.online,
    required this.pending,
    required this.onLeave,
    this.onTopUp,
  });

  final PokerController c;
  final String name;
  final bool online;
  final int pending;
  final VoidCallback onLeave;
  final VoidCallback? onTopUp;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: Row(
      children: [
        ToonButton(
          key: const Key('leave'),
          color: Toon.card,
          padding: const EdgeInsets.all(8),
          tooltip: 'Cash out',
          onPressed: onLeave,
          child: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // (Smaller rather than cut short.)
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(name, maxLines: 1, style: Toon.text(20, weight: FontWeight.w700)),
              ),
              // The Online / Local marker drops under the blinds when it's tight.
              Wrap(
                spacing: 6,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${stakeRates((c.game as CashGame).stake, short: true)}'
                    '${pending > 0 ? ' · +${chips(pending)} next hand' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                  CashWhere(online: online),
                  if (AccountScope.maybeRead(context) case final a?)
                    ListenableBuilder(
                      listenable: a,
                      builder: (context, _) => Text(
                        'Bank ${a.inDebt ? '−${a.money(-a.balance)}' : a.money(a.balance)}',
                        key: const Key('balance'),
                        maxLines: 1,
                        style: Toon.text(
                          13,
                          weight: FontWeight.w700,
                          color: a.inDebt ? Toon.red : Toon.muted,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (online && !c.sittingOut) ...[
          ToonButton(
            key: const Key('sit out'),
            color: Toon.card,
            padding: const EdgeInsets.all(8),
            tooltip: 'Sit out: keep your seat, skip hands',
            onPressed: () => c.setSittingOut(true),
            child: const Icon(Icons.pause_rounded, size: 20),
          ),
          const SizedBox(width: 6),
        ],
        // In the narrow side panel (phone on its side), Top up is an icon.
        // A top-up waiting for the hand to end says so on the button.
        ToonButton(
          key: const Key('top up'),
          color: pending > 0 ? Toon.green : Toon.yellow,
          padding: SidePanel.of(context)
              ? const EdgeInsets.all(8)
              : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          tooltip: pending > 0 ? '+${chips(pending)} comes in next hand' : 'Top up',
          onPressed: onTopUp,
          child: SidePanel.of(context)
              ? Icon(pending > 0 ? Icons.hourglass_top_rounded : Icons.add_circle_outline_rounded, size: 20)
              : Text(
                  pending > 0 ? 'Next hand' : 'Top up',
                  key: const Key('top up label'),
                  style: Toon.text(14),
                ),
        ),
        const SizedBox(width: 6),
        const OtherDevicesChip(),
        const SoundButton(),
        const SizedBox(width: 6),
        GuideButton(
          title: c.variant.label,
          stages: cashGuide(toPlay: c.game.toPlay, draw: c.isDraw),
          current: () => pokerStage(c),
        ),
      ],
    ),
  );
}

/// The table's cloth: its stake's colour, a red for five-card draw's.
Felt cashFelt(CashStake s) => (s.isDraw ? Felt.drawStakes : Felt.stakes)[s.level];

/// The small marker for which tables you're at: the shared online ones, or
/// this phone's own (no connection, or the server can't be reached).
class CashWhere extends StatelessWidget {
  const CashWhere({super.key, required this.online});

  final bool online;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: online
        ? 'Shared tables: anyone can join you.'
        : 'Local tables: playing on this ${ScreenKind.here.noun} (no connection). Friends can\'t join you here.',
    child: Container(
      key: Key(online ? 'online tables' : 'local tables'),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: (online ? Toon.green : Toon.grey).withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(online ? Icons.public_rounded : ScreenKind.here.icon, size: 11, color: Colors.white),
          // Just the icon in the narrow side panel (phone on its side).
          if (!SidePanel.of(context)) ...[
            const SizedBox(width: 3),
            Text(
              online ? 'Online' : 'Local',
              style: Toon.text(11, weight: FontWeight.w700, color: Colors.white),
            ),
          ],
        ],
      ),
    ),
  );
}
