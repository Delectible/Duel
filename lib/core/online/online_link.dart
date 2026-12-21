import 'dart:async';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';

import '../../features/party/lobby.dart';
import '../../features/party/party_call.dart';
import '../account/account.dart';
import '../account/stake.dart';
import '../avatars/faces.dart';
import '../table/table_bits.dart';
import 'party.dart';
import 'reconnecting.dart';
import '../session/away.dart';
import '../session/screen_awake.dart';
import 'watching.dart';

/// A card game played with the party (Crazy Eights, Go Fish, Spades): the
/// server keeps the seed, the seating and the log of moves; every phone
/// rebuilds the same table from them (turned round so you sit at 0) and
/// plays the others' moves through it as they arrive. The game's
/// controller asks [next] where it would ask a bot, and [send]s your moves.
class OnlineLink {
  OnlineLink(this.party)
    : _matchId = party.match!['id']! as String,
      watching = party.seat < 0,
      _viewSeat = party.seat < 0 ? party.viewSeat : party.seat {
    party.addListener(_changed);
    Away.notifier.addListener(_awayChanged);
    _tick = awakeTimer(const Duration(seconds: 1), (_) => _second());
    open.add(this);
  }

  /// Every link not yet disposed (tests wait for a watcher's table to
  /// catch up with the game).
  @visibleForTesting
  static final open = <OnlineLink>{};

  final PartyService party;
  final String _matchId;
  late final Timer _tick;
  var _disposed = false;

  /// Watching, not playing (in the party, not seated: joined after it
  /// started). The table is seen from [_viewSeat]'s chair (local 0, the
  /// host's seat), every seat's moves come from the log ([next]), nothing
  /// is sent or claimed, and nobody's cards are face up: a game asks
  /// [mine] where it would treat local seat 0 as you.
  final bool watching;

  /// The match seat at local 0: yours, or the one a watcher sees from.
  final int _viewSeat;

  /// Local seat [p] is you, playing on this phone (never while watching).
  bool mine(int p) => p == 0 && !watching;

  /// This link's match: the party's while it's still this one, else as it
  /// last was (the party moved on and this screen is on its way out).
  Doc? get _match {
    final m = party.match;
    if (m?['id'] == _matchId) _last = m;
    return _last;
  }

  Doc? _last;
  Doc get state => ((_match?['state'] as Map?) ?? const {}).cast<String, Object?>();

  bool get live => _match?['status'] == 'live';
  int get n => state['n']! as int;
  int get seed => state['seed']! as int;
  Doc get options => ((state['options'] as Map?) ?? const {}).cast<String, Object?>();

  /// Engine position -> match seat (null while Spades partners are picked).
  List<int>? get order => (state['order'] as List?)?.cast<int>();
  bool get seated => order != null;

  int get _myPos => order!.indexOf(_viewSeat);

  /// Your seat on this phone (0) from an engine position, and back.
  int local(int pos) => (pos - _myPos) % n;
  int pos(int local) => (local + _myPos) % n;

  int get localDealer => local(state['dealer']! as int);
  Random get rng => Random(seed);

  /// Who sits at each local seat (you at 0).
  List<Persona> personas(Persona you) {
    final m = _match!;
    final seats = (m['seats']! as List).cast<String>();
    final names = (m['names']! as List).cast<Object?>();
    final bots = (m['bots'] as List?) ?? const [];
    return [
      for (var l = 0; l < n; l++)
        () {
          final seat = order![pos(l)];
          if (seat == party.seat && !watching) return you;
          final bot = bots[seat];
          if (bot is Map) return PartyBot.fromJson(bot).persona;
          final member = party.members.where((x) => x.uid == seats[seat]).firstOrNull;
          return Persona(
            name: '${names[seat] ?? 'Player'}',
            look: Look.headband,
            avatar: member?.persona.avatar ?? Avatar.forName('${names[seat]}'),
          );
        }(),
    ];
  }

  /// Whether a bot sits at [local] (the host's party bots).
  bool isBot(int local) {
    final bots = (_match?['bots'] as List?) ?? const [];
    final seat = order![pos(local)];
    return seat < bots.length && bots[seat] is Map;
  }

  List<Map<Object?, Object?>> get moves =>
      ((state['moves'] as List?) ?? const []).cast<Map<Object?, Object?>>();

  /// Moves already played on this table.
  int cursor = 0;

  /// The next move to show (the local player in 'p'), or null while
  /// waiting for it (or while the game is paused).
  Map<String, Object?>? next() {
    if (party.paused != null) return null;
    final list = moves;
    if (cursor >= list.length) return null;
    final m = list[cursor].cast<String, Object?>();
    return {...m, 'p': local(m['p']! as int)};
  }

  /// Called once when a new move arrives (or the pause lifts).
  VoidCallback? waiting;

  /// Every move in the log has been shown.
  bool get caughtUp => cursor >= moves.length;

  /// Plays your move: counted as shown, sent to the referee. If it's
  /// refused the screen is rebuilt from the server's state ([onReset]).
  void send(Doc move) {
    if (watching) return;
    cursor++;
    unawaited(
      party.move(move).then((e) {
        if (e != null && !_disposed) onReset?.call();
      }),
    );
  }

  VoidCallback? onReset;

  /// Seconds left on whoever's turn it is (the server's clock).
  int get secondsLeft {
    final m = _match;
    final d = m?['deadline'] as int?, at = m?['turnAt'] as int?;
    if (d == null || at == null || !live) return 0;
    return (((d - at) - DateTime.now().difference(_heard).inMilliseconds) / 1000).ceil().clamp(0, 999);
  }

  DateTime _heard = DateTime.now();
  Object? _turnAt;
  int? _claimed;
  DateTime _claimedAt = DateTime.now();

  // --- Coming back to the app -------------------------------------------------

  /// Whether this table is well behind the server: rebuilt at once when
  /// the app comes back ([onReset]) rather than playing the missed moves
  /// through. Games that read the move log needn't set it ([jumpAt] moves
  /// behind); games that follow rounds say how they stand.
  bool Function()? farBehind;

  /// Moves behind (in the log) that count as well behind.
  static const jumpAt = 3;

  bool get _farBehind => farBehind?.call() ?? moves.length - cursor >= jumpAt;

  var _wasAway = false;
  DateTime? _backAt;

  void _awayChanged() {
    if (_disposed) return;
    if (Away.now) {
      _wasAway = true;
      return;
    }
    if (!_wasAway) return;
    _wasAway = false;
    // What happened meanwhile may still be on its way: watch a few seconds.
    _backAt = DateTime.now();
    _jumpIfBehind();
  }

  void _jumpIfBehind() {
    final back = _backAt;
    if (back == null) return;
    if (DateTime.now().difference(back) > const Duration(seconds: 6) || !live) {
      _backAt = null;
      return;
    }
    if (_farBehind) {
      _backAt = null;
      onReset?.call();
    }
  }

  void _changed() {
    if (_disposed) return;
    _jumpIfBehind();
    if (_disposed) return;
    final m = _match;
    if (m?['turnAt'] != _turnAt) {
      _turnAt = m?['turnAt'];
      _heard = DateTime.now();
    }
    final w = waiting;
    if (w != null && next() != null) {
      waiting = null;
      w();
    }
  }

  /// A person ran out of time: claim it (the referee moves for them). Once
  /// per version, and again every few seconds if nothing came of it (a
  /// lost call: Bank!'s bots wait on these claims). The party's watchdog
  /// fetches the match if it has gone quiet.
  void _second() {
    if (_disposed || _match?['id'] != party.match?['id']) return;
    party.watchdog();
    // Only the players claim (the referee refuses anyone else).
    if (watching) return;
    final m = _match;
    if (m == null || !live || m['paused'] != null) return;
    final d = m['deadline'] as int?, at = m['turnAt'] as int?;
    if (d == null || at == null) return;
    final now = DateTime.now();
    final left = (d - at) - now.difference(_heard).inMilliseconds;
    if (left < -1500 && (_claimed != m['version'] || now.difference(_claimedAt).inSeconds >= 4)) {
      _claimed = m['version'] as int?;
      _claimedAt = now;
      unawaited(party.claimTimeout());
    }
  }

  /// Leaving mid-game: say what happens, forfeit, back to the party.
  Future<void> leave(BuildContext context, StakeTicket ticket, {required bool over}) async {
    if (party.inGame && !over) {
      if (!await confirmLeave(context, ticket, online: leaveNote(party))) return;
      await party.forfeit(stake: ticket.stake);
    }
    if (context.mounted) await toParty(context);
  }

  /// Rematch (null once you've asked, while it's still going, or while
  /// watching). A game stopped early asks the host instead
  /// ([PartyService.rematchButton]).
  VoidCallback? get rematch =>
      watching ? null : party.rematchButton(_match, onError: onError, hostStarts: hostStarts).press;
  String get rematchLabel => party.rematchButton(_match, hostStarts: hostStarts).label;

  /// The host's Rematch starts the next game at once (the others go
  /// along): Blackjack Showdown.
  bool hostStarts = false;

  /// A rematch press was turned down (the frame shows why).
  void Function(String error)? onError;

  void dispose() {
    _disposed = true;
    open.remove(this);
    _tick.cancel();
    Away.notifier.removeListener(_awayChanged);
    party.removeListener(_changed);
  }
}

/// The online frame round a card game's screen: a fresh table (and stake)
/// per match, the pause while the host decides about someone who left,
/// and the card when the game stops early.
class OnlineGameFrame extends StatefulWidget {
  const OnlineGameFrame({
    super.key,
    required this.party,
    required this.gameId,
    required this.builder,
    this.watchable = false,
  });

  final PartyService party;
  final String gameId;
  final Widget Function(OnlineLink link, StakeTicket ticket) builder;

  /// Someone in the party who isn't seated (joined after it started)
  /// watches the table itself: the game plays every seat from the log
  /// (`link.watching`) and shows nobody's hidden cards. Else they get a
  /// live card ([WatchCard]).
  final bool watchable;

  @override
  State<OnlineGameFrame> createState() => _OnlineGameFrameState();
}

class _OnlineGameFrameState extends State<OnlineGameFrame> {
  OnlineLink? _link;
  StakeTicket? _ticket;
  String? _matchId;
  var _resets = 0;

  /// Watching: an account kept nowhere, so the game's stats, results and
  /// feats never land on yours.
  Account? _sandbox;

  PartyService get party => widget.party;

  @override
  void initState() {
    super.initState();
    party.showing(this, widget.gameId);
    party.addListener(_follow);
    _follow();
  }

  void _follow() {
    final m = party.match;
    if (!mounted || m == null || m['game'] != widget.gameId) return;
    if (m['id'] != _matchId) {
      _matchId = m['id'] as String?;
      _link?.dispose();
      final link = _link = OnlineLink(party)
        ..onReset = _reset
        ..onError = _said;
      final account = AccountScope.maybeRead(context) ?? Account();
      if (link.watching) {
        final sandbox = _sandbox ??= account.sandbox();
        _ticket = StakeTicket(
          account: sandbox,
          gameId: widget.gameId,
          stake: 0,
          opponents: max(1, ((m['seats'] as List?)?.length ?? 2) - 1),
          difficulty: Difficulty.normal,
        );
      } else {
        _ticket = party.ticket(account, m);
      }
    }
    // Stopped early (someone left, the host ended it): settle the stake.
    final r = (m['result'] as Map?) ?? const {};
    final t = _ticket;
    if (m['status'] == 'over' &&
        t != null &&
        !t.settled &&
        !(_link?.watching ?? false) &&
        r['reason'] != 'won' &&
        r['reason'] != 'draw') {
      t.settle(
        r['reason'] == 'ended' ? Outcome.tie : (r['winner'] == party.seat ? Outcome.win : Outcome.loss),
      );
    }
    setState(() {});
  }

  /// Out of step with the server: a fresh table from its state.
  void _reset() {
    if (!mounted) return;
    setState(() {
      _link?.dispose();
      _link = OnlineLink(party)
        ..onReset = _reset
        ..onError = _said;
      _resets++;
    });
  }

  void _said(String error) {
    if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(error)));
  }

  @override
  void dispose() {
    party.removeListener(_follow);
    party.hidden(this);
    _link?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = _link, ticket = _ticket;
    if (link == null || ticket == null) return const Scaffold(body: SizedBox.shrink());
    if (link.watching) return _watch(link, ticket);
    final m = party.match;
    final r = (m?['result'] as Map?) ?? const {};
    final early =
        m?['id'] == _matchId && m?['status'] == 'over' && r['reason'] != 'won' && r['reason'] != 'draw';
    final left = m?['id'] == _matchId && party.leftGame;
    // Still playing it: the screen stays on.
    return KeepAwake(
      on: m?['id'] == _matchId && party.inGame,
      child: Stack(
        children: [
          KeyedSubtree(key: ValueKey('$_matchId-$_resets'), child: widget.builder(link, ticket)),
          ReconnectingBar(on: party.trouble),
          // Left on another device (or timed out for good): not yours to play.
          if (left)
            Positioned.fill(
              child: LeftCard(party: party, onLeave: () => toParty(context)),
            )
          else if (party.paused != null && !early)
            Positioned.fill(child: PausedCard(party: party)),
          if (early)
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: GameOverCard(
                  face: (AccountScope.maybeRead(context) ?? Account()).persona,
                  title: r['reason'] == 'ended' ? 'Game ended' : 'Game over',
                  subtitle: r['reason'] == 'ended'
                      ? 'The game was ended.${ticket.stake > 0 ? ' Your stake is back.' : ''}'
                      : r['winner'] == party.seat
                      ? 'Everyone else left: you win.'
                      : r['reason'] == 'forfeit'
                      ? 'You left the game.'
                      : 'You ran out of time.',
                  ticket: ticket,
                  won: r['winner'] == party.seat,
                  onAgain: link.rematch,
                  againLabel: link.rematchLabel,
                  leaveLabel: 'Back to party',
                  onLeave: () => toParty(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Watching (not seated): the table from the host's chair, nothing to
  /// play, then who won; or, for a game that can't be watched here, a
  /// live card.
  Widget _watch(OnlineLink link, StakeTicket ticket) {
    final m = party.match?['id'] == _matchId ? party.match : null;
    final over = m != null && m['status'] == 'over';
    if (!widget.watchable) return WatchCard(party: party, matchId: _matchId);
    return KeepAwake(
      on: m != null && !over,
      child: AccountScope(
        account: _sandbox!,
        child: WatchingScope(
          child: Stack(
            children: [
              KeyedSubtree(key: ValueKey('$_matchId-$_resets'), child: widget.builder(link, ticket)),
              ReconnectingBar(on: party.trouble),
              if (party.paused != null && !over) Positioned.fill(child: PausedCard(party: party)),
              // Over: who won (after the last moves have had a moment).
              if (over)
                Positioned.fill(
                  child: _Delayed(link: link, child: _overCard(m)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _overCard(Doc m) => Material(
    type: MaterialType.transparency,
    child: WatchOverCard(party: party, match: m, onLeave: () => toParty(context)),
  );
}

/// [child] once the table has shown every move and had a moment on the
/// last (a watcher's table can run behind the game; the result mustn't
/// give it away).
class _Delayed extends StatefulWidget {
  const _Delayed({required this.link, required this.child});

  final OnlineLink link;
  final Widget child;

  /// How long the table rests on the last move first.
  static const rest = Duration(milliseconds: 2500);

  /// The longest it waits, caught up or not.
  static const most = Duration(seconds: 45);

  @override
  State<_Delayed> createState() => _DelayedState();
}

class _DelayedState extends State<_Delayed> {
  static const _tick = Duration(milliseconds: 500);
  var _shown = false;
  var _waited = Duration.zero;
  var _still = Duration.zero;
  late final Timer _timer = Timer.periodic(_tick, (_) {
    _waited += _tick;
    _still = widget.link.caughtUp ? _still + _tick : Duration.zero;
    if (_still < _Delayed.rest && _waited < _Delayed.most) return;
    _timer.cancel();
    if (mounted) setState(() => _shown = true);
  });

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _shown ? widget.child : const SizedBox.shrink();
}
