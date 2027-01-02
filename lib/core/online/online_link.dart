import 'dart:async';
import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/veil.dart';
import 'package:flutter/material.dart';

import '../../features/party/lobby.dart';
import '../../features/party/party_call.dart';
import '../account/account.dart';
import '../account/stake.dart';
import '../avatars/faces.dart';
import '../table/table_bits.dart';
import '../theme/toon.dart';
import 'party.dart';
import 'reconnecting.dart';
import '../session/away.dart';
import '../session/screen_awake.dart';
import 'watching.dart';

/// A card game played with the party (Crazy Eights, Go Fish, Spades,
/// Hearts, Blitz): the server keeps the seating and the log of moves; every phone
/// builds the same table from them (turned round so you sit at 0) and
/// plays the others' moves through it as they arrive. The game's
/// controller asks [next] where it would ask a bot, and [send]s your moves.
///
/// The deck is the referee's secret: this phone's engine has your cards
/// ([veil], fed from your own document) and face-down ones for the rest.
/// A move of yours that needs a card you can't see is asked for ([ask])
/// and played when the referee's entry brings it. (A match started before
/// 1.14 still gives its seed, and is replayed from it.)
class OnlineLink {
  OnlineLink(this.party)
    : _matchId = party.match!['id']! as String,
      watching = party.seat < 0,
      _viewSeat = party.seat < 0 ? party.viewSeat : party.seat {
    party.addListener(_changed);
    Away.notifier.addListener(_awayChanged);
    party.absent.addListener(_absentChanged);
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
  Doc get options => ((state['options'] as Map?) ?? const {}).cast<String, Object?>();

  /// Engine position -> match seat (null while Spades partners are picked).
  List<int>? get order => (state['order'] as List?)?.cast<int>();
  bool get seated => order != null;

  int get _myPos => order!.indexOf(_viewSeat);

  /// Your seat on this phone (0) from an engine position, and back.
  int local(int pos) => (pos - _myPos) % n;
  int pos(int local) => (local + _myPos) % n;

  int get localDealer => local(state['dealer']! as int);

  /// The deck of a match from before 1.14; now only for shuffling cards
  /// that are face down here anyway.
  Random get rng => Random(state['seed'] as int? ?? 0);

  // --- Hidden cards ------------------------------------------------------------

  bool get _veiled => state['v'] == 2;

  /// What this phone's engine may see (null: an old match, the seed says).
  Veil? veil;

  /// For a new engine, with the deal's notes read. Only once [dealt].
  Veil? newVeil() {
    if (!_veiled) return null;
    final v = veil = Veil.phone(me: watching ? null : 0);
    v.read((state['open'] as Map?) ?? const {});
    _readMine();
    return v;
  }

  List<Object?> get _mine {
    if (party.match?['id'] != _matchId) return const [];
    final live = (party.mine?['cards'] as List?) ?? const [];
    final answered = (party.mineAnswered?['cards'] as List?) ?? const [];
    return answered.length > live.length ? answered : live;
  }

  /// Your cards as far as they've come (the list only ever grows).
  void _readMine() {
    final v = veil;
    if (v == null || watching) return;
    final cards = _mine;
    if (cards.length > v.mine.length) v.mine = [for (final c in cards) PlayingCard.parse('$c')];
  }

  /// Your next [count] cards are here.
  bool holds(int count) {
    if (!_veiled || watching) return true;
    _readMine();
    return max(veil?.mine.length ?? 0, _mine.length) - (veil?.used ?? 0) >= count;
  }

  /// The card the referee is showing you now, before it's yours or not
  /// (two-handed Spades), once its document has come.
  PlayingCard? get offer {
    final v = veil;
    if (v == null || watching || party.match?['id'] != _matchId) return null;
    for (final doc in [party.mine, party.mineAnswered]) {
      final card = doc?['offer'];
      // (An older document's was for an earlier draw.)
      final dealt = (doc?['cards'] as List?)?.length ?? 0;
      if (card != null && dealt == v.used) return PlayingCard.parse('$card');
    }
    return null;
  }

  /// What you've passed on (Hearts), a line of cards a hand, as far as
  /// your document says (empty while watching).
  List<String> get passed {
    if (watching || party.match?['id'] != _matchId) return const [];
    final live = (party.mine?['passed'] as List?) ?? const [];
    final answered = (party.mineAnswered?['passed'] as List?) ?? const [];
    return [for (final line in answered.length > live.length ? answered : live) '$line'];
  }

  /// Who the game waits on at [local] is a person here to move (not a bot,
  /// nor one sitting in for someone).
  bool person(int local) => !isBot(local) && !party.standIn(order![pos(local)]);

  bool Function()? _here;
  VoidCallback? _then;

  /// Runs [then] once what it needs of yours has come ([here]): now, if it
  /// has. A later call takes an earlier one's place.
  void until(bool Function() here, VoidCallback then) {
    _here = _then = null;
    if (here()) return then();
    _here = here;
    _then = then;
  }

  /// Your cards have come: the table can be laid.
  bool get dealt =>
      veil != null || !seated || holds(Veil.givenIn((state['open'] as Map?) ?? const {}, _myPos));

  /// Waiting for a card of yours whose document hasn't come.
  bool get _short =>
      seated &&
      (!dealt || _then != null || (cursor < moves.length && !holds(Veil.givenIn(moves[cursor], _myPos)))) &&
      party.match?['id'] == _matchId;
  int _shortFor = 0;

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

  /// The level of the bot at [local] (null: a person).
  Difficulty? levelOf(int local) => isBot(local)
      ? Difficulty.parse((((_match?['bots'] as List?)![order![pos(local)]]! as Map)['difficulty']))
      : null;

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
    if (!holds(Veil.givenIn(m, _myPos))) return null;
    return {...m, 'p': local(m['p']! as int)};
  }

  /// [m] (from [next]) is about to be played on the table.
  void took(Map<String, Object?> m) {
    cursor++;
    veil?.read(m);
  }

  /// Called once when a new move arrives (or the pause lifts).
  VoidCallback? waiting;

  /// Every move in the log has been shown.
  bool get caughtUp => cursor >= moves.length;

  /// Plays your move: counted as shown, sent to the referee. If it's
  /// refused the screen is rebuilt from the server's state ([onReset]).
  void send(Doc move) {
    if (watching) return;
    waiting = null;
    cursor++;
    unawaited(
      party.move(move).then((e) {
        if (e != null && !_disposed) onReset?.call();
      }),
    );
  }

  /// Sends your move whose outcome only the referee knows (a card to
  /// draw): not counted as shown, it comes back in the log ([waiting]).
  void ask(Doc move) {
    if (watching) return;
    unawaited(
      party.move(move).then((e) {
        if (e != null && !_disposed) onReset?.call();
      }),
    );
  }

  VoidCallback? onReset;

  /// Who the table is waiting for, when it isn't just whoever's turn it is
  /// (several choosing at once): their names, for the note a long wait
  /// brings up ([WaitingOn]). Empty: nobody to name (you, or it's a secret).
  List<String> Function()? waitingFor;

  /// Seconds left on whoever's turn it is (the referee's allowance, counted
  /// by the party from when this phone heard of the turn: a table rebuilt
  /// mid-turn carries on the same clock).
  int get secondsLeft {
    final left = _match?['id'] == party.match?['id'] && live ? party.turnMsLeft : null;
    return left == null ? 0 : (left / 1000).ceil().clamp(0, 999);
  }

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
    _backAt = party.clockNow;
    _jumpIfBehind();
  }

  /// "I'm here" after a while away from the table: where it stands now.
  void _absentChanged() {
    if (_disposed || party.absent.value) return;
    _backAt = party.clockNow;
    _jumpIfBehind();
  }

  void _jumpIfBehind() {
    final back = _backAt;
    if (back == null) return;
    if (party.clockNow.difference(back) > const Duration(seconds: 6) || !live) {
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
    if (_then case final then? when _here!()) {
      _here = _then = null;
      then();
    }
    if (_disposed) return;
    final w = waiting;
    if (w != null && next() != null) {
      waiting = null;
      w();
    }
  }

  /// Every second: the party's watchdog fetches the match if it has gone
  /// quiet and claims a turn that ran out (a person's clock, or the wait
  /// before a bot's move in Bank!).
  void _second() {
    if (_disposed || _match?['id'] != party.match?['id']) return;
    party.watchdog();
    // The move is here but not the card it gave you: that document's
    // listener may have died, so ask (after two seconds, then every five).
    if (!_short) {
      _shortFor = 0;
    } else if (_shortFor++ % 5 == 2) {
      unawaited(party.refresh());
    }
  }

  /// Leaving mid-game: say what happens, forfeit, back to the party.
  /// [out]: knocked out already, so you just go.
  Future<void> leave(BuildContext context, StakeTicket ticket, {required bool over, bool out = false}) async {
    if (party.inGame && !over) {
      final id = _matchId;
      if (out) ticket.settle(Outcome.loss);
      if (!out && !await confirmLeave(context, ticket, online: leaveNote(party))) return;
      // (On to the next one while the question was up: that one stays.)
      if (party.inGame && party.match?['id'] != id) return;
      await party.forfeit(stake: ticket.stake, of: id);
    }
    // Over already, the table still on its last moves: it counts.
    final m = _match, r = (m?['result'] as Map?) ?? const {};
    if (!watching && m?['status'] == 'over' && !ticket.settled) {
      final won = (r['winners'] as List?)?.cast<int>() ?? [?r['winner'] as int?];
      final reason = r['reason'];
      ticket.settle(
        reason == 'ended' || reason == 'draw' || won.length > 1 && won.contains(party.seat)
            ? Outcome.tie
            : won.contains(party.seat)
            ? Outcome.win
            : Outcome.loss,
      );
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
    party.absent.removeListener(_absentChanged);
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
    if (!mounted) return;
    if (m == null || m['game'] != widget.gameId) return setState(() {});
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
    if (!mounted || party.match?['id'] != _matchId) return;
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
    if (party.match?['id'] != _matchId && link.live) return GameGone(party: party);
    // Your cards are on their way.
    if (!link.dealt) return const Scaffold(body: Center(child: ToonSpinner()));
    if (link.watching) return _watch(link, ticket);
    // (As it last was, if the party has closed since.)
    final m = link._match;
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
          // A long wait on someone else says whose, and for how much longer.
          if (m?['id'] == _matchId && party.inGame && !left)
            WaitingOn(party: party, names: () => _link?.waitingFor?.call()),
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

/// The party closed (or moved on) under a game that was still going.
class GameGone extends StatelessWidget {
  const GameGone({super.key, required this.party});

  final PartyService party;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ToonBox(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('This game is over', style: Toon.text(24, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(party.inParty ? 'The party has moved on.' : 'The party has closed.', style: Toon.text(16)),
              const SizedBox(height: 14),
              ToonButton(
                key: const Key('gone leave'),
                color: Toon.green,
                onPressed: () => toParty(context),
                child: const Text('Back to party'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
