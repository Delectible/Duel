import 'package:duel/core/theme/desktop.dart';
import 'dart:async';
import 'dart:math';

import 'package:duel_engine/blackjack/blackjack.dart';
import 'package:duel_engine/blackjack/showdown.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';

import '../../../core/help/first_tips.dart';
import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/cards/card_view.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/online/bj_service.dart';
import '../../../core/online/online_link.dart';
import '../../../core/online/party.dart';
import '../../../core/online/reconnecting.dart';
import '../../../core/recap/player_card.dart' show PlayerTap;
import '../../../core/recap/recap.dart';
import '../../../core/session/seats.dart';
import '../../../core/table/away_note.dart';
import '../../../core/table/felts.dart';
import '../../../core/table/left_table.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/toon.dart';
import '../../poker/ui/chips.dart';
import '../../../features/moderator/report.dart';
import 'bj_controller.dart';
import 'bj_tables.dart';
import '../../../core/session/screen_awake.dart';
import 'package:flutter/services.dart';
import '../../../core/web/desktop.dart';

const blackjackGuide = [
  GuideStage(
    'bet',
    'Bet',
    'Tap the chips to build your bet (it comes straight off your balance), then Deal. Your last bet stays put for '
        'next time.',
    icon: Icons.toll_rounded,
  ),
  GuideStage(
    'play',
    'Hit or stand',
    'Get closer to 21 than the dealer without going over. Face cards are 10, an Ace 1 or 11 ("soft" while it\'s '
        'counting 11). Hit for a card, Stand to stop.',
    icon: Icons.touch_app_rounded,
  ),
  GuideStage(
    'double',
    'Double and split',
    'On your first two cards: Double puts in the same again for exactly one more card. Two cards of the same '
        'value can Split into two hands, each with its own bet (up to four hands; split Aces get one card each).',
    icon: Icons.call_split_rounded,
  ),
  GuideStage(
    'dealer',
    'The dealer',
    'The dealer has no choices: turns over the hole card and draws to 17 (on a soft 17 the house rules say whether '
        'to stand or hit). With an Ace or a 10 showing, the dealer checks for blackjack first.',
    icon: Icons.person_rounded,
  ),
  GuideStage(
    'paid',
    'Getting paid',
    'Beat the dealer: win your bet. Same total: push, bet back. Blackjack (an Ace and a 10 first up) pays 3 to 2 '
        '(6 to 5 if the house rules say so). '
        'Bust and you lose straight away, even if the dealer busts later.',
    icon: Icons.payments_rounded,
  ),
  GuideStage(
    'rules',
    'Insurance and giving up',
    'When the dealer shows an Ace you can buy insurance: half your bet, paid 2 to 1 if the dealer has blackjack '
        '(usually a bad bet unless you count cards). With surrender on, Give up on your first two cards hands back '
        'half your bet. Set these in House rules in the lobby.',
    icon: Icons.gavel_rounded,
  ),
  GuideStage(
    'home',
    'The home table',
    'Play chips, not your balance: pick a starting stack and the bet limits, play the bots or your party, and Top '
        'up back to the stack between hands. Leave mid-hand anywhere and the dealer stands for you; the round is '
        'still paid.',
    icon: Icons.home_rounded,
  ),
];

/// Showdown with the party: the same play, but everyone on the same chips,
/// side by side against the dealer.
final showdownGuide = [
  GuideStage(
    'table',
    'Side by side',
    'Everyone starts with ${chips(showdownChips)} chips and plays their own hands against the dealer at the same '
        'table. Nobody plays against anybody else: each of you just tries to beat the dealer. After the last '
        'round, the most chips takes the pot.',
    icon: Icons.groups_rounded,
  ),
  const GuideStage(
    'bet',
    'Bet',
    'Tap the chips to build your bet, then Deal. The cards go out once everyone\'s bet is in: the seats still '
        'betting say so, and the clock bets the least for anyone who runs out of time.',
    icon: Icons.toll_rounded,
  ),
  for (final s in blackjackGuide)
    if (s.id == 'play' || s.id == 'double' || s.id == 'dealer') s,
  const GuideStage(
    'paid',
    'Getting paid',
    'Beat the dealer: win your bet. Same total: push, bet back. Blackjack (an Ace and a 10 first up) pays 3 to 2. '
        'Bust and you lose straight away. Each round shows how everyone did against the dealer. No insurance or '
        'giving up here. Out of chips: you watch the rest.',
    icon: Icons.payments_rounded,
  ),
];

/// One blackjack table: you, bots and the dealer, as long as you like.
class BjScreen extends StatefulWidget {
  const BjScreen({
    super.key,
    required this.table,
    this.bots = 2,
    this.difficulty,
    this.seated,
    this.rules,
    this.pace = 1,
    this.seed,
  }) : service = null,
       doc = null,
       link = null,
       stake = null,
       home = null,
       chips = null;

  /// A home table here, against bots: play chips, [home]'s stack (or
  /// [chips], coming back to it), limits and house rules.
  BjScreen.home({super.key, required HomeSetup this.home, this.chips, this.seated, this.pace = 1, this.seed})
    : table = home.table(),
      bots = 2,
      difficulty = null,
      rules = home.rules,
      service = null,
      doc = null,
      link = null,
      stake = null;

  /// A shared table online (you're already sitting at it: [doc]); a
  /// party's home table too.
  BjScreen.online({super.key, required BjService this.service, required Doc this.doc, this.pace = 1})
    : table = BjTable.ofDoc(doc) ?? bjTables.first,
      bots = 0,
      difficulty = null,
      seated = null,
      rules = null,
      seed = null,
      link = null,
      stake = null,
      home = null,
      chips = null;

  /// Showdown with the party: everyone on the same chips for a set number
  /// of rounds; most chips at the end wins the pot.
  const BjScreen.party({
    super.key,
    required OnlineLink this.link,
    required StakeTicket this.stake,
    this.pace = 1,
  }) : table = showdownTable,
       bots = 0,
       difficulty = null,
       seated = null,
       rules = null,
       seed = null,
       service = null,
       doc = null,
       home = null,
       chips = null;

  /// A home table here: its setup, and the chips you had (coming back).
  final HomeSetup? home;
  final int? chips;

  final OnlineLink? link;
  final StakeTicket? stake;

  final BjService? service;
  final Doc? doc;

  final BjTable table;

  /// Bots, when not from the lobby's [seated] crowd.
  final int bots;

  /// The table's own unless given.
  final Difficulty? difficulty;
  final List<BjSitter?>? seated;

  /// Your house rules (the account's unless given).
  final BjRules? rules;
  final double pace;
  final int? seed;

  @override
  State<BjScreen> createState() => _BjScreenState();
}

class _BjScreenState extends State<BjScreen> {
  /// The table (tests).
  @visibleForTesting
  BjController get controllerForTests => _c;

  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late final BjController _c = widget.link != null
      ? ShowdownController(link: widget.link!, account: _account, pace: widget.pace)
      : widget.doc != null
      ? OnlineBjController(service: widget.service!, doc: widget.doc!, account: _account, pace: widget.pace)
      : widget.home != null
      ? HomeBjController(
          setup: widget.home!,
          chips: widget.chips,
          seated: widget.seated,
          account: _account,
          pace: widget.pace,
          rng: widget.seed == null ? null : Random(widget.seed),
        )
      : BjController(
          table: widget.table,
          bots: widget.bots,
          difficulty: widget.difficulty,
          seated: widget.seated,
          rules: widget.rules ?? _account.bjRules,
          account: _account,
          pace: widget.pace,
          rng: widget.seed == null ? null : Random(widget.seed),
        );

  OnlineBjController? get _online => _c is OnlineBjController ? _c : null;
  ShowdownController? get _showdown => _c is ShowdownController ? _c : null;

  @override
  void initState() {
    super.initState();
    if (widget.link != null) {
      // The party's game: the party keeps the seat.
      _c.addListener(_settle);
      return;
    }
    // One seat at a time: what takes you elsewhere (your party's game)
    // gets you up from here properly first.
    Seats.hold(
      this,
      HeldSeat(
        name: widget.table.playChips
            ? 'the home Blackjack table'
            : 'the Blackjack ${widget.table.name.toLowerCase()}',
        cost: () => _c.midHand && _c.inRound ? _midHandCost : null,
        leave: () async {
          _forgetSeat();
          await _c.leaveTable();
        },
        where: widget.doc != null ? 'bj:${widget.table.id}' : null,
        close: _closeHere,
      ),
    );
    // Reopening the app comes back here while you're seated (a local
    // table: kept as a bot game in progress, with its crowd).
    if (widget.doc != null) {
      _account.seatedAt = 'bj:${widget.table.id}';
      _c.addListener(_leftIdle);
    } else {
      _keepSeat();
      _c.addListener(_keepSeat);
    }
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
    unawaited(showLeftTable(nav.context, cash: false, note: note));
  }

  /// What leaving mid-hand means: the dealer stands for you.
  String get _midHandCost =>
      'The dealer stands for you this round; your ${_c.money(_c.round!.staked(_c.youSeat))} stays in '
      'and is paid as the round ends.';

  /// The save of this local table: which one, who's sitting at it, and at
  /// a home table your chips and its setup (between rounds; a round cut
  /// off by the app closing is lost).
  String? _kept;

  void _keepSeat() {
    if (_c.phase != BjPhase.betting || _kept == '') return;
    final crowd = BjSitter.crowdToJson([
      for (final (i, s) in _c.seats.indexed)
        i == _c.youSeat || s.open || s.bot == null ? null : BjSitter(s.persona),
    ]);
    final home = widget.home;
    final key = '$crowd ${home == null ? '' : _c.balance}';
    if (key == _kept) return;
    _kept = key;
    _account.saveBotGame({
      'game': 'blackjack',
      'table': widget.table.id,
      'seated': crowd,
      if (home != null) ...{'home': home.toJson(), 'chips': _c.balance},
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _forgetSeat() {
    if (widget.doc != null) return;
    _kept = '';
    _account.saveBotGame(null);
  }

  /// Showdown's over: the stake settles (the pot as the referee paid it).
  void _settle() {
    final c = _showdown, ticket = widget.stake;
    if (c == null || ticket == null || !c.over || ticket.settled) return;
    final r = (widget.link!.party.match?['result'] as Map?) ?? const {};
    final winners = ((r['winners'] as List?) ?? [?r['winner']]).cast<int>();
    ticket.settle(
      r['draw'] == true || winners.length > 1 && winners.contains(c.youSeat)
          ? Outcome.tie
          : winners.contains(c.youSeat)
          ? Outcome.win
          : Outcome.loss,
    );
  }

  @override
  void dispose() {
    Seats.release(this);
    _c.dispose();
    super.dispose();
  }

  String? _stage() => switch (_c.phase) {
    BjPhase.betting => 'bet',
    BjPhase.insurance => 'rules',
    BjPhase.dealing || BjPhase.playing => _c.moves.contains(BjMove.split) ? 'double' : 'play',
    BjPhase.dealer => 'dealer',
    BjPhase.paid => 'paid',
  };

  var _going = false;

  Future<void> _leave() async {
    final link = widget.link;
    if (link != null) return link.leave(context, widget.stake!, over: _showdown!.over, out: _showdown!.out);
    if (_c.midHand && _c.inRound && !await askToon(context, title: 'Leave mid-hand?', body: _midHandCost)) {
      return;
    }
    if (_going) return;
    _going = true;
    Seats.release(this);
    _forgetSeat();
    await _c.leaveTable();
    // The floor shows how the session went (after a few rounds).
    if (mounted) Navigator.of(context).pop(_c.endSession());
  }

  @override
  // At a shared table online: the screen stays on.
  Widget build(BuildContext context) => KeepAwake(on: widget.service != null, child: _screen(context));

  Widget _screen(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      body: Zoom.game(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: Listenable.merge([_c, _account]),
            builder: (context, _) => Stack(
              children: [
                GameLayout(
                  top: GameTopBar(
                    title: _showdown != null ? 'Blackjack Showdown' : 'Blackjack',
                    subtitle: _showdown != null
                        ? 'Home table · Round ${_showdown!.roundNo} of ${_showdown!.roundCount} · bets ${chips(widget.table.min)}–${chips(widget.table.max)}'
                        : widget.table.playChips
                        ? 'Home table${widget.doc != null ? ' · Party' : ''} · bets ${chips(widget.table.min)}–${chips(widget.table.max)}'
                        : '${widget.table.name}${widget.doc != null ? ' · Online' : ''} · bets ${chips(widget.table.min)}–${chips(widget.table.max)}',
                    onLeave: _leave,
                    ticket: widget.stake,
                    guide: _showdown != null ? showdownGuide : blackjackGuide,
                    stage: _stage,
                  ),
                  commentary: FirstTips(
                    game: 'blackjack',
                    on: _online == null && _showdown == null,
                    tips: [
                      FirstTip('bet', 'Set your bet, then tap Deal.', when: _c.phase == BjPhase.betting),
                      FirstTip(
                        'hit',
                        'Get closer to 21 than the dealer. Hit takes a card, Stand stops. Over 21 loses.',
                        when: _c.yourTurn,
                      ),
                    ],
                    child: Builder(
                      builder: (context) => CommentaryStrip(
                        trailing: _c.canAutoSkip && GameLayout.wide(context) ? const AutoSkipPill() : null,
                        text: _c.commentary(),
                        yourMove: _c.yourTurn || _c.phase == BjPhase.betting,
                        leading: _showdown != null || widget.table.playChips
                            ? ScorePill(
                                key: const Key('showdown chips'),
                                value: _c.balance,
                                label: 'chips',
                                format: chips,
                                minWidth: 56,
                              )
                            : BalancePill(account: _c.account, value: () => _c.shownBalance),
                      ),
                    ),
                  ),
                  table: Stack(
                    children: [
                      Positioned.fill(child: _Table(c: _c)),
                      if (_online case final o?) ...[
                        Positioned(
                          top: 4,
                          left: 0,
                          right: 0,
                          child: Center(child: Reconnecting(on: o.trouble)),
                        ),
                        if (!o.seated)
                          Positioned.fill(
                            child: _StoodUp(c: o, onLeave: _leave),
                          )
                        else
                          // Back from away: the hands the dealer stood for you.
                          Positioned.fill(
                            child: AwayNote(listenable: o, count: () => o.stoodFor, stood: true),
                          ),
                      ],
                    ],
                  ),
                  controls: _Controls(c: _c),
                ),
                if (_showdown case final s? when s.over) Positioned.fill(child: _over(s)),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// Showdown's end: everyone's final chips, most first (the most takes
  /// the pot). Only the host starts a rematch (at once, for everyone); the
  /// others wait for it or head back to the party. The host gone: they ask
  /// the host for one.
  Widget _over(ShowdownController c) {
    final link = widget.link!;
    final stacks = [for (var i = 0; i < c.players; i++) c.seats[i].chips];
    final top = stacks.reduce(max);
    final most = [
      for (var i = 0; i < c.players; i++)
        if (stacks[i] == top) i,
    ];
    final mine = stacks[c.youSeat];
    final places = placesFrom(stacks);
    final first = c.seats[most.contains(c.youSeat) ? c.youSeat : most.first].persona;
    final names = namesOf([
      if (most.contains(c.youSeat)) 'You',
      for (final i in most)
        if (i != c.youSeat) c.seats[i].persona.name,
    ]);
    final subtitle = most.length > 1
        ? '$names tied for the most: ${c.money(top)} each.'
              '${most.contains(c.youSeat) ? '' : ' You finished on ${c.money(mine)}.'}'
        : most.first == c.youSeat
        ? 'You finished with the most: ${c.money(mine)}.'
        : '$names finished with the most: ${c.money(top)}. '
              'You came ${_ordinal(places[c.youSeat])} on ${c.money(mine)}.';
    final host = c.startsRematch;
    return GameOverCard(
      face: first,
      title: 'After ${c.roundCount} rounds',
      subtitle: subtitle,
      ticket: widget.stake!,
      won: most.length == 1 && most.first == c.youSeat,
      recap: c.recap,
      onAgain: host ? link.rematch : null,
      againLabel: link.rematchLabel,
      showAgain: host,
      extra: host
          ? null
          : Text(
              key: const Key('host rematch'),
              'Waiting for ${c.hostName} to start a rematch, or head back to the party.',
              textAlign: TextAlign.center,
              style: Toon.text(13, color: Toon.muted),
            ),
      leaveLabel: 'Back to party',
      onLeave: _leave,
    );
  }

  static String _ordinal(int n) => switch (n) {
    1 => '1st',
    2 => '2nd',
    3 => '3rd',
    _ => '${n}th',
  };
}

/// Online, stood up (the phone was away a long while, or sat out too many
/// rounds): say so, and offer the seat again.
class _StoodUp extends StatefulWidget {
  const _StoodUp({required this.c, required this.onLeave});

  final OnlineBjController c;
  final VoidCallback onLeave;

  @override
  State<_StoodUp> createState() => _StoodUpState();
}

class _StoodUpState extends State<_StoodUp> {
  var _busy = false;
  String? _error;

  Future<void> _sit() async {
    setState(() => _busy = true);
    final e = await widget.c.sitAgain();
    if (mounted) {
      setState(() {
        _busy = false;
        _error = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.black.withValues(alpha: 0.45),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: ToonBox(
            key: const Key('stood up'),
            color: Toon.paper,
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text("You're not at the table", style: Toon.text(20, weight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                  _error ?? 'Your seat was given up while you were away. Sit back down?',
                  textAlign: TextAlign.center,
                  style: Toon.text(15, weight: FontWeight.w500),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ToonButton(
                        key: const Key('stood up leave'),
                        color: Toon.card,
                        onPressed: widget.onLeave,
                        child: const FittedBox(child: Text('Leave')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ToonButton(
                        key: const Key('sit again'),
                        color: Toon.green,
                        onPressed: _busy ? null : _sit,
                        child: const FittedBox(child: Text('Sit down')),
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
  );
}

/// Where each of the five seats sits, as fractions of the table (you're
/// seat 2, the bottom middle): bots' cards + faces, and their betting spots.
/// Fixed places, so nothing overlaps however many sit down.
({List<Offset> seats, List<Offset> spots}) _seatPlaces(bool wide) => wide
    ? (
        seats: const [
          Offset(0.12, 0.42),
          Offset(0.27, 0.76),
          Offset.zero,
          Offset(0.73, 0.76),
          Offset(0.88, 0.42),
        ],
        spots: const [
          Offset(0.235, 0.47),
          Offset(0.315, 0.55),
          Offset.zero,
          Offset(0.685, 0.55),
          Offset(0.765, 0.47),
        ],
      )
    : (
        seats: const [
          Offset(0.19, 0.42),
          Offset(0.2, 0.68),
          Offset.zero,
          Offset(0.8, 0.68),
          Offset(0.81, 0.42),
        ],
        spots: const [
          Offset(0.4, 0.43),
          Offset(0.37, 0.575),
          Offset.zero,
          Offset(0.63, 0.575),
          Offset(0.6, 0.43),
        ],
      );

class _Table extends StatelessWidget {
  const _Table({required this.c});

  final BjController c;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = Size(box.maxWidth, box.maxHeight);
      final wide = GameLayout.wide(context);
      Offset px(Offset f) => Offset(f.dx * size.width, f.dy * size.height);
      final felt = c.homeLook
          ? _kitchen
          : _clothOf(Felt.forLevel(bjTables.indexOf(c.table).clamp(0, 3), bjTables.length));
      final big = min(size.width * 0.15, size.height * (wide ? 0.16 : 0.1)).clamp(40.0, 62.0);
      final dealerW = big * 1.05;
      final small = big * 0.5;
      final places = _seatPlaces(wide);
      final shoe = Offset(size.width - 46, 44);
      final faceAt = Offset(size.width / 2, 26);
      final dealerAt = Offset(size.width / 2, faceAt.dy + 28 + dealerW * 0.7 + 4);
      final dealerBox = Rect.fromCenter(center: dealerAt, width: dealerW * 2.9, height: dealerW * 1.4 + 12);
      final betSpot = Offset(size.width / 2, size.height - (wide ? 40 : 54));
      final youAt = Offset(size.width / 2, betSpot.dy - 50 - big * 0.7 - 12);
      final yourBox = Rect.fromCenter(
        center: youAt.translate(0, -9),
        width: big * 2.7,
        height: big * 1.4 + 12,
      );
      // The table turned round so you're in the middle (online you may sit
      // anywhere): seat i shows in place (i - you + 2).
      int place(int i) => (i - c.youSeat + 2 + bjSeatCount) % bjSeatCount;
      final seats = [for (var i = 0; i < bjSeatCount; i++) px(places.seats[place(i)])];
      final spots = [for (var i = 0; i < bjSeatCount; i++) px(places.spots[place(i)])];
      final children = <Widget>[
        Positioned.fill(
          key: const ValueKey('felt'),
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _FeltPainter(
                felt: felt,
                dealer: dealerBox,
                you: yourBox,
                bet: betSpot,
                spots: [
                  for (var i = 0; i < spots.length; i++)
                    if (i != c.youSeat) spots[i],
                ],
              ),
            ),
          ),
        ),
        Positioned(
          key: const ValueKey('shoe'),
          right: 26,
          top: 22,
          child: _ShoeView(c: c),
        ),
        At(
          faceAt,
          key: const ValueKey('dealer face'),
          child: _DealerFace(c: c),
        ),
        At(
          dealerAt,
          key: const ValueKey('dealer'),
          child: _Dealer(c: c, width: dealerW, from: shoe - dealerAt + Offset(dealerW, 0)),
        ),
      ];
      var bets = children.length;
      for (var i = 0; i < c.seats.length; i++) {
        if (i == c.youSeat) continue;
        final at = seats[i], spot = spots[i];
        if (c.seats[i].open) continue;
        // Keyed by seat and who sits there: someone leaving or sitting
        // down leaves everyone else's cards where they are.
        final who = c.seats[i].persona.name;
        // Bets go under the seats, so a pile never hides a name.
        children.insert(
          bets++,
          At(
            spot,
            key: ValueKey('bet $i $who'),
            child: _BotBet(c: c, seat: i),
          ),
        );
        children.add(
          At(
            at,
            key: ValueKey('seat $i $who'),
            child: _BotSeat(c: c, seat: i, width: small, from: shoe - at),
          ),
        );
      }
      children.add(
        At(
          youAt,
          key: const ValueKey('you'),
          child: _YourCards(c: c, width: big, from: shoe - youAt + Offset(big * 0.5, big * 0.7)),
        ),
      );
      children.add(
        At(
          betSpot,
          key: const ValueKey('your bet'),
          child: _YourBet(c: c),
        ),
      );
      // Speech: the dealer's beside the dealer, the bots' above them.
      final said = c.speech[-1];
      if (said != null) {
        children.add(
          Positioned(
            key: const ValueKey('dealer says'),
            // Left of Dot (face and name, centred), where there's room
            // (the shoe's on the right).
            left: 10,
            top: 6,
            right: size.width / 2 + 66,
            child: Align(
              alignment: Alignment.topRight,
              child: SpeechBubble(said, key: ValueKey('say-1-${c.speechId}')),
            ),
          ),
        );
      }
      // The bots' beside their own seat, clear of every card, face, name
      // and pile of chips: above the seats up the table, under the ones
      // near you, else to the side.
      Rect seatBox(int i) => Rect.fromCenter(center: seats[i], width: 128, height: small * 1.4 + 72);
      final hard = <Rect>[
        for (var i = 0; i < c.seats.length; i++)
          if (i != c.youSeat && !c.seats[i].open) seatBox(i),
        dealerBox.inflate(4),
        // Dot and the name beside.
        Rect.fromCenter(center: faceAt.translate(40, 4), width: 170, height: 60),
        // The shoe and its count.
        Rect.fromLTRB(size.width - 92, 16, size.width - 16, 112),
        // Your cards, the total under them, your bet.
        Rect.fromCenter(center: youAt, width: big * 2.7 - 20, height: big * 1.4 + 8),
        Rect.fromCenter(center: youAt.translate(0, big * 0.7 + 18), width: 120, height: 30),
        Rect.fromCenter(center: betSpot, width: 110, height: 44),
        // Everyone's chips.
        for (var i = 0; i < c.seats.length; i++)
          if (i != c.youSeat && !c.seats[i].open) Rect.fromCenter(center: spots[i], width: 76, height: 38),
        if (said != null) Rect.fromLTRB(10, 6, size.width / 2 - 66, 60),
      ];
      for (var i = 0; i < c.seats.length; i++) {
        if (i == c.youSeat || c.seats[i].open) continue;
        final at = seats[i];
        final line = c.speech[i];
        if (line == null) continue;
        final inwards = at.dx < size.width / 2 ? BubbleSide.right : BubbleSide.left;
        final near = at.dy > size.height * 0.55;
        final spot = bubbleSpot(
          text: line,
          context: context,
          seat: seatBox(i),
          area: size,
          sides: near
              ? [BubbleSide.below, BubbleSide.above, inwards]
              : [BubbleSide.above, inwards, BubbleSide.below],
          hard: hard,
        );
        // Nowhere clear (a small phone, everyone in): better unsaid than
        // over somebody's cards.
        if (spot == null) continue;
        hard.add(spot);
        children.add(
          BubbleAt(
            spot,
            key: ValueKey('says $i'),
            bubble: SpeechBubble(line, key: ValueKey('say$i-${c.speechId}')),
          ),
        );
      }
      // The pop after a round.
      final net = c.lastNet;
      if (c.resultsUp && net != null && c.round!.hands[c.youSeat].isNotEmpty) {
        final bigWin = net >= c.table.min * 4 || c.lastBlackjack && net > 0;
        if (bigWin) {
          children.add(
            const Positioned.fill(
              key: ValueKey('confetti'),
              child: IgnorePointer(child: SuitConfetti()),
            ),
          );
        }
        children.add(
          Positioned.fill(
            key: const ValueKey('result'),
            child: IgnorePointer(
              child: _ResultPop(
                key: ValueKey('pop${c.rounds}'),
                text: c.lastBlackjack && net > 0
                    ? 'BLACKJACK! +${c.money(net)}'
                    : net > 0
                    ? '+${c.money(net)}'
                    : net < 0
                    ? '−${c.money(-net)}'
                    : 'Push',
                color: net > 0
                    ? Toon.yellow
                    : net < 0
                    ? Toon.red
                    : Toon.card,
                big: bigWin,
              ),
            ),
          ),
        );
      }
      children.add(
        At(
          Offset(size.width - 46, 66),
          key: const ValueKey('new shoe'),
          child: _NewShoe(c: c),
        ),
      );
      // Skip sits on the table's corner, away from Hit / Stand / Double, so a
      // hurried tap can't land on it by mistake.
      // (Auto Skip beside it; once that's on, it stays there to stop it.)
      // On its side the seats reach that corner: the strip has it there.
      final corner = c.canAutoSkip && !GameLayout.wide(context);
      final auto = c.canAutoSkip && AutoSkip.shown(context);
      if ((c.canHurry && !auto) || (corner && auto)) {
        children.add(
          Positioned(
            key: const ValueKey('skip'),
            right: 4,
            bottom: 4,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (corner)
                  AutoSkipButton(
                    onChanged: (on) {
                      if (on) c.hurry();
                    },
                  ),
                if (!auto) ...[
                  if (corner) const SizedBox(width: 8),
                  ToonButton(
                    key: const Key('hurry'),
                    color: Toon.yellow,
                    radius: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    tooltip: 'Hurry the bots up',
                    onPressed: c.hurry,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.fast_forward_rounded, size: 18),
                        const SizedBox(width: 3),
                        Text('Skip', style: Toon.text(14, weight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }
      return GoldCards(
        on: felt.gold,
        child: Stack(clipBehavior: Clip.none, children: children),
      );
    },
  );
}

/// The dealer at the head of the table: Dot at the casino, Pops at home.
class _DealerFace extends StatelessWidget {
  const _DealerFace({required this.c});

  final BjController c;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      FaceRing(c.dealerPersona, size: 44),
      const SizedBox(width: 6),
      NamePlate(c.dealerPersona.name, line: c.homeLook ? 'Deals tonight' : 'Dealer'),
    ],
  );
}

/// A bot's chips in its betting spot.
class _BotBet extends StatelessWidget {
  const _BotBet({required this.c, required this.seat});

  final BjController c;
  final int seat;

  @override
  Widget build(BuildContext context) {
    final r = c.round;
    final staked = r == null || c.phase == BjPhase.betting || r.hands[seat].isEmpty ? 0 : r.staked(seat);
    return SizedBox(
      width: 40,
      height: 34,
      child: staked == 0
          ? null
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: ChipPile(amount: staked, perStack: 4, centered: true),
            ),
    );
  }
}

/// The shoe: how many decks, and how far through it the dealer is (the
/// cut card's the line), for counting.
class _ShoeView extends StatelessWidget {
  const _ShoeView({required this.c});

  final BjController c;

  @override
  Widget build(BuildContext context) {
    final left = c.shoeLeft / (c.shoeDecks * 52);
    return Column(
      key: const Key('shoe'),
      children: [
        SizedBox(
          width: 40,
          height: 44,
          child: Stack(
            children: [
              for (var i = 0; i < 4; i++)
                Positioned(
                  left: i * 2.0,
                  top: i * 1.5,
                  child: const CardView(card: null, width: 28, faceUp: false),
                ),
            ],
          ),
        ),
        Text(
          '${c.shoeDecks} ${c.shoeDecks == 1 ? 'deck' : 'decks'}',
          style: Toon.text(11, weight: FontWeight.w700, color: Colors.white),
        ),
        const SizedBox(height: 2),
        // Cards left in the shoe.
        Container(
          width: 40,
          height: 6,
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(3),
          ),
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: left.clamp(0.0, 1.0),
            child: Container(
              decoration: BoxDecoration(color: Toon.yellow, borderRadius: BorderRadius.circular(3)),
            ),
          ),
        ),
        Text('${c.decksLeft.toStringAsFixed(1)} left', style: Toon.text(10, color: Colors.white70)),
      ],
    );
  }
}

/// "New shoe" flashes up when the dealer shuffles.
class _NewShoe extends StatelessWidget {
  const _NewShoe({required this.c});

  final BjController c;

  @override
  Widget build(BuildContext context) {
    if (c.shuffles == 0) return const SizedBox();
    return TweenAnimationBuilder<double>(
      key: ValueKey('shoe${c.shuffles}'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 3200),
      builder: (context, t, child) {
        final o = t < 0.1 ? t / 0.1 : (t > 0.8 ? (1 - t) / 0.2 : 1.0);
        return Opacity(
          opacity: o.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 0.8 + 0.2 * Curves.easeOutBack.transform(min(1, t * 6)),
            child: child,
          ),
        );
      },
      child: IgnorePointer(
        child: Container(
          key: const Key('new shoe'),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: Toon.box(Toon.yellow, radius: 10, shadow: 2),
          child: Text(
            'New shoe!',
            style: Toon.text(12, weight: FontWeight.w700, color: Toon.on(Toon.yellow)),
          ),
        ),
      ),
    );
  }
}

/// A row of overlapping cards, the newest dealt in.
/// A hand's cards, each dealt from the shoe the way poker deals: spinning
/// across face down, turning over as it lands. The dealer's hole card
/// stays down until it turns.
class _CardRow extends StatelessWidget {
  const _CardRow({
    required this.cards,
    required this.width,
    required this.keyBase,
    required this.from,
    this.hideSecond = false,
    this.dealer = false,
  });

  final List<PlayingCard> cards;
  final double width;
  final String keyBase;

  /// The shoe, from the first card's spot.
  final Offset from;
  final bool hideSecond;
  final bool dealer;

  @override
  Widget build(BuildContext context) {
    final step = width * 0.45;
    return SizedBox(
      width: width + step * max(0, cards.length - 1),
      height: width * 1.4,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (i, card) in cards.indexed)
            Positioned(
              left: i * step,
              child: dealer && i == 1 && !hideSecond
                  ? TurnOver(key: ValueKey('$keyBase-turn-${card.id}'), card: card, width: width)
                  : DealCard(
                      key: ValueKey('$keyBase-$i-${card.id}'),
                      from: from - Offset(i * step, 0),
                      delay: 0,
                      width: width,
                      flip: !(dealer && i == 1),
                      child: CardView(card: card, width: width, faceUp: !(hideSecond && i == 1)),
                    ),
            ),
        ],
      ),
    );
  }
}

Widget _pill(String text, {Color? color, double size = 12}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
  decoration: BoxDecoration(
    color: color ?? Toon.inkLight.withValues(alpha: 0.8),
    borderRadius: BorderRadius.circular(9),
    border: color == null ? null : Border.all(color: Toon.inkLight, width: 1.5),
  ),
  child: Text(
    text,
    style: Toon.text(size, weight: FontWeight.w700, color: color == null ? Colors.white : Toon.on(color)),
  ),
);

class _Dealer extends StatelessWidget {
  const _Dealer({required this.c, required this.width, required this.from});

  final Offset from;

  final BjController c;
  final double width;

  @override
  Widget build(BuildContext context) {
    final cards = c.dealerCards;
    final shownCards = c.holeUp ? cards : cards.take(1).toList();
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        SizedBox(
          height: width * 1.4,
          width: width * 2.8,
          child: Center(
            child: cards.isEmpty
                ? null
                : _CardRow(
                    cards: cards,
                    width: width,
                    keyBase: 'd${c.rounds}',
                    from: from,
                    hideSecond: !c.holeUp,
                    dealer: true,
                  ),
          ),
        ),
        if (shownCards.isNotEmpty)
          Positioned(
            bottom: -16,
            child: _pill(
              c.totalLabel(shownCards),
              color: c.holeUp && bjTotal(cards).total > 21 ? Toon.red : null,
              size: 17,
            ),
          ),
      ],
    );
  }
}

/// A hand's result badge.
Widget? _result(BjController c, BjHand h, double size) {
  if (!c.resultsUp || h.result == null) return null;
  final m = c.money;
  return switch (h.result!) {
    BjResult.blackjack => _pill('Blackjack +${m(h.net)}', color: Toon.yellow, size: size),
    BjResult.win => _pill('Win +${m(h.net)}', color: Toon.green, size: size),
    BjResult.push => _pill('Push', color: Toon.cardFace, size: size),
    BjResult.lose => _pill('Lose', color: Toon.red, size: size),
    BjResult.bust => _pill('Bust', color: Toon.red, size: size),
    BjResult.surrender => _pill('Surrendered', color: Toon.grey, size: size),
  };
}

class _Hands extends StatelessWidget {
  const _Hands({
    required this.c,
    required this.seat,
    required this.width,
    required this.from,
    this.big = false,
  });

  final Offset from;

  /// Yours: bigger totals.
  final bool big;

  final BjController c;
  final int seat;
  final double width;

  @override
  Widget build(BuildContext context) {
    final r = c.round;
    if (r == null || r.hands[seat].isEmpty) return SizedBox(height: width * 1.4 + 18);
    final hands = r.hands[seat];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, h) in hands.indexed)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: hands.length > 1 ? 3 : 0),
            child: Builder(
              builder: (context) {
                final cards = i < c.shown[seat].length ? c.cardsShown(seat, i) : <PlayingCard>[];
                final active = c.phase == BjPhase.playing && r.turn == (seat, i);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: Motion.of(const Duration(milliseconds: 200)),
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: active ? Toon.yellow : Colors.transparent, width: 2.5),
                      ),
                      child: SizedBox(
                        height: width * 1.4,
                        child: cards.isEmpty
                            ? SizedBox(width: width)
                            : _CardRow(
                                cards: cards,
                                width: width,
                                keyBase: 's${c.rounds}-$seat-$i',
                                from: from,
                              ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    _result(c, h, big ? 17 : 13) ??
                        (cards.isEmpty
                            ? SizedBox(height: big ? 26 : 20)
                            : _pill(
                                '${c.totalLabel(cards, fromSplit: h.fromSplit)}${h.doubled ? ' ×2' : ''}',
                                color: bjTotal(cards).total > 21 ? Toon.red : null,
                                size: big ? 18 : 14,
                              )),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

class _BotSeat extends StatelessWidget {
  const _BotSeat({required this.c, required this.seat, required this.width, required this.from});

  final Offset from;

  final BjController c;
  final int seat;
  final double width;

  @override
  Widget build(BuildContext context) {
    final s = c.seats[seat];
    // Showdown: still to bet (everyone waits on them).
    final betting = c is ShowdownController && (c as ShowdownController).betting(seat);
    final (String, String)? person = switch (c) {
      final OnlineBjController o when o.personAt(seat) != null => (o.personAt(seat)!, o.table.id),
      _ => null,
    };
    // Wide enough for the longest names ("Jellybean", "Lady Luck").
    return SizedBox(
      width: 128,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: _Hands(c: c, seat: seat, width: width, from: from),
              ),
              if (betting)
                KeyedSubtree(
                  key: Key('betting $seat'),
                  child: _pill('Betting…', color: Toon.orange, size: 13),
                ),
            ],
          ),
          const SizedBox(height: 2),
          () {
            final plate = Row(
              key: person == null ? null : Key('person $seat'),
              mainAxisSize: MainAxisSize.min,
              children: [
                FaceRing(
                  s.persona,
                  size: 24,
                  color: betting || c.phase == BjPhase.playing && c.round?.turn?.$1 == seat
                      ? Toon.orange
                      : null,
                ),
                const SizedBox(width: 4),
                Flexible(child: NamePlate(s.persona.name, line: chips(s.chips), maxWidth: 100)),
              ],
            );
            if (person != null) {
              // A real person at a shared table: their card (add, report).
              return GestureDetector(
                onTap: () => showPlayerCard(
                  context,
                  uid: person.$1,
                  persona: s.persona,
                  met: (kind: 'bj', id: person.$2),
                ),
                child: plate,
              );
            }
            return PlayerTap(
              key: Key('about seat $seat'),
              table: c.about,
              who: s.persona,
              bot: !s.person,
              level: s.person || c is ShowdownController ? null : c.table.difficulty,
              child: plate,
            );
          }(),
        ],
      ),
    );
  }
}

/// Your cards, big, above your betting circle (last round's stay up
/// while you bet).
class _YourCards extends StatelessWidget {
  const _YourCards({required this.c, required this.width, required this.from});

  final BjController c;
  final double width;
  final Offset from;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width - 60),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: _Hands(c: c, seat: c.youSeat, width: width, from: from, big: true),
    ),
  );
}

/// Your chips in the betting circle painted on the felt.
class _YourBet extends StatelessWidget {
  const _YourBet({required this.c});

  final BjController c;

  @override
  Widget build(BuildContext context) {
    final r = c.round;
    final betting = c.phase == BjPhase.betting;
    final amount = betting ? c.bet : (r?.staked(c.youSeat) ?? 0);
    return SizedBox(
      key: const Key('your bet'),
      width: 120,
      height: 56,
      child: Center(
        child: amount > 0
            ? ChipPile(amount: amount, stacks: 3, perStack: 5, centered: true)
            : Text(
                'BET',
                style: Toon.text(14, weight: FontWeight.w700, color: Colors.white70),
              ),
      ),
    );
  }
}

/// A table's colours (the felt, its lamp-lit middle, the printed lines and
/// the rail): a casino [Felt] by the table's limits, or the home table's
/// green baize on a kitchen table.
typedef _Cloth = ({Color felt, Color lit, Color line, Color rail, bool gold, bool home});

_Cloth _clothOf(Felt f) => (felt: f.felt, lit: f.lit, line: f.line, rail: f.rail, gold: f.gold, home: false);

/// The kitchen table's wood grain, and the rings mugs left on it.
const _oakGrain = Color(0xFF8A5A2E);
const _mugStain = Color(0xFF5B3A1E);

/// Green baize, cream chalk lines, a warm oak table round it.
const _Cloth _kitchen = (
  felt: Color(0xFF3C8A47),
  lit: Color(0xFF5FB463),
  line: Color(0xFFFFF4DC),
  rail: Color(0xFFC08A52),
  gold: false,
  home: true,
);

/// The table, shaped like a real one: a straight edge for the dealer and
/// a gentle curve round the players. Printed on the felt: the dealer's
/// card box, a band of suits under it, a betting spot per seat, your card
/// box and betting circle. No rules are printed. At home: the cloth is
/// stitched to an oak table (its grain showing), the band chalked on, and
/// someone's mug has left a ring.
class _FeltPainter extends CustomPainter {
  _FeltPainter({
    required this.felt,
    required this.dealer,
    required this.you,
    required this.bet,
    required this.spots,
  });

  final _Cloth felt;
  final Rect dealer, you;
  final Offset bet;
  final List<Offset> spots;

  static RRect _shape(Rect r) {
    final ry = min(r.width * 0.42, r.height * 0.42);
    return RRect.fromRectAndCorners(
      r,
      topLeft: const Radius.circular(26),
      topRight: const Radius.circular(26),
      bottomLeft: Radius.elliptical(r.width / 2, ry),
      bottomRight: Radius.elliptical(r.width / 2, ry),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final k = felt;
    final ink = Paint()
      ..color = Toon.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = Toon.outline;
    final outer = Rect.fromLTRB(6, 4, size.width - 6, size.height - 6);
    final rail = _shape(outer);
    canvas.drawRRect(rail.shift(const Offset(0, 5)), Paint()..color = Toon.ink);
    canvas.drawRRect(rail, Paint()..color = k.rail);
    canvas.drawRRect(
      _shape(outer.deflate(4)),
      Paint()
        ..color = (k.gold ? k.line : Colors.white).withValues(alpha: k.gold ? 0.5 : 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = k.gold ? 1.5 : 3,
    );
    if (k.home) _grain(canvas, outer);
    canvas.drawRRect(rail, ink);
    final feltRect = outer.deflate(13);
    final top = _shape(feltRect);
    canvas.save();
    canvas.clipRRect(top);
    canvas.drawRRect(top, Paint()..color = k.felt);
    // Lamp light over the middle, brightest at the dealer.
    canvas.drawRRect(
      top,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 0.85,
          colors: [k.lit, k.lit.withValues(alpha: 0)],
        ).createShader(feltRect),
    );
    final line = Paint()
      ..color = k.line.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final faint = Paint()
      ..color = k.line.withValues(alpha: 0.3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    // The band under the dealer: two lines with suits between, curving
    // down between the dealer's box and yours, clear of the seats.
    final spanX = min(size.width * 0.42, dealer.width / 2 + 110);
    final low = dealer.bottom + max(30.0, (you.top - dealer.bottom) * 0.32);
    final band = Rect.fromLTRB(
      size.width / 2 - spanX,
      2 * dealer.center.dy - low,
      size.width / 2 + spanX,
      low,
    );
    final band2 = band.deflate(13);
    const from = 0.22, sweep = pi - 0.44;
    if (k.home) {
      _homeDecor(canvas, feltRect, band, from, sweep);
    } else {
      canvas.drawArc(band, from, sweep, false, line);
      canvas.drawArc(band2, from, sweep, false, line);
    }
    final mid = band.deflate(6.5);
    const n = 13;
    for (var i = 0; i < (k.home ? 0 : n); i++) {
      final a = from + sweep * (i + 0.5) / n;
      final p = Offset(mid.center.dx + cos(a) * mid.width / 2, mid.center.dy + sin(a) * mid.height / 2);
      const s = 7.5;
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(a - pi / 2);
      canvas.drawPath(
        suitPath(Suit.values[i % 4], s).shift(const Offset(-s / 2, -s / 2)),
        Paint()..color = k.line.withValues(alpha: 0.55),
      );
      canvas.restore();
    }
    // The dealer's card box: corners only, like a frame, a diamond each side.
    _corners(canvas, dealer, line, 12);
    for (final dx in [-1, 1]) {
      final c = Offset(dealer.center.dx + dx * (dealer.width / 2 + 14), dealer.center.dy);
      canvas.drawPath(_diamond(c, 6), Paint()..color = k.line.withValues(alpha: 0.5));
    }
    // The bots' betting spots.
    for (final p in spots) {
      canvas.drawCircle(p, 19, Paint()..color = Colors.black.withValues(alpha: 0.1));
      canvas.drawCircle(p, 19, line);
      canvas.drawCircle(p, 15, faint);
    }
    // Your card box and betting circle.
    _corners(canvas, you, line, 12);
    canvas.drawCircle(bet, 34, Paint()..color = Colors.black.withValues(alpha: 0.1));
    canvas.drawCircle(bet, 34, line..strokeWidth = 2.2);
    canvas.drawCircle(bet, 28, faint);
    for (final a in [0.0, pi / 2, pi, pi * 1.5]) {
      canvas.drawPath(
        _diamond(bet + Offset(cos(a), sin(a)) * 34, 4),
        Paint()..color = k.line.withValues(alpha: 0.75),
      );
    }
    canvas.restore();
    canvas.drawRRect(top, ink);
  }

  /// The oak's grain along the rail, between its edge and the cloth.
  void _grain(Canvas canvas, Rect outer) {
    final grain = Paint()
      ..color = _oakGrain.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.save();
    canvas.clipRRect(_shape(outer));
    for (final d in [3.0, 6.5, 9.5]) {
      canvas.drawRRect(_shape(outer.deflate(d)), grain..strokeWidth = d == 6.5 ? 1.8 : 1.0);
    }
    canvas.restore();
  }

  /// Home: a stitched hem round the cloth, the band chalked on with suits
  /// between two dashed lines, and a mug ring by the dealer's elbow.
  void _homeDecor(Canvas canvas, Rect cloth, Rect band, double from, double sweep) {
    final k = felt;
    final stitch = Paint()
      ..color = k.line.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (final m in (Path()..addRRect(_shape(cloth.deflate(6)))).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 11) {
        canvas.drawPath(m.extractPath(d, d + 6), stitch);
      }
    }
    final chalk = Paint()
      ..color = k.line.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final r in [band, band.deflate(13)]) {
      for (final m in (Path()..addArc(r, from, sweep)).computeMetrics()) {
        for (var d = 0.0; d < m.length; d += 14) {
          canvas.drawPath(m.extractPath(d, d + 8), chalk);
        }
      }
    }
    final mid = band.deflate(6.5);
    const n = 9;
    for (var i = 0; i < n; i++) {
      final a = from + sweep * (i + 0.5) / n;
      final p = Offset(mid.center.dx + cos(a) * mid.width / 2, mid.center.dy + sin(a) * mid.height / 2);
      const s = 8.0;
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(a - pi / 2);
      canvas.drawPath(
        suitPath(Suit.values[i % 4], s).shift(const Offset(-s / 2, -s / 2)),
        Paint()..color = k.line.withValues(alpha: 0.5),
      );
      canvas.restore();
    }
    // Someone's mug was here.
    final ring = Offset(cloth.left + cloth.width * 0.14, cloth.top + 26);
    final stain = Paint()
      ..color = _mugStain.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke;
    // A full ring with a faint wash inside: a coffee stain, not a spinner.
    canvas.drawCircle(ring, 14, Paint()..color = _mugStain.withValues(alpha: 0.08));
    canvas.drawCircle(ring, 14, stain..strokeWidth = 2.4);
    canvas.drawArc(Rect.fromCircle(center: ring, radius: 11), 2.2, 2.4, false, stain..strokeWidth = 1.1);
  }

  static Path _diamond(Offset c, double r) => Path()
    ..moveTo(c.dx, c.dy - r)
    ..lineTo(c.dx + r * 0.7, c.dy)
    ..lineTo(c.dx, c.dy + r)
    ..lineTo(c.dx - r * 0.7, c.dy)
    ..close();

  static void _corners(Canvas canvas, Rect r, Paint p, double len) {
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(8));
    canvas.drawRRect(rr, Paint()..color = Colors.black.withValues(alpha: 0.07));
    final path = Path();
    for (final (x, y, sx, sy) in [
      (r.left, r.top, 1.0, 1.0),
      (r.right, r.top, -1.0, 1.0),
      (r.left, r.bottom, 1.0, -1.0),
      (r.right, r.bottom, -1.0, -1.0),
    ]) {
      path
        ..moveTo(x, y + sy * len)
        ..lineTo(x, y + sy * 6)
        ..quadraticBezierTo(x, y, x + sx * 6, y)
        ..lineTo(x + sx * len, y);
    }
    canvas.drawPath(path, p..strokeWidth = 2.2);
  }

  @override
  bool shouldRepaint(_FeltPainter old) =>
      old.felt != felt ||
      old.dealer != dealer ||
      old.you != you ||
      old.bet != bet ||
      old.spots.length != spots.length;
}

class _Controls extends StatelessWidget {
  const _Controls({required this.c});

  final BjController c;

  @override
  Widget build(BuildContext context) {
    final m = c.money;
    Widget body;
    final sd = c is ShowdownController ? c as ShowdownController : null;
    if (sd != null && c.phase == BjPhase.betting && (sd.betIn || sd.out || sd.over)) {
      // Your bet's in (or you're out of chips): who the table waits for.
      body = SizedBox(
        height: 48,
        child: Center(
          child: Text(
            sd.over ? 'Game over' : '${sd.betIn ? 'Bet in: ${m(c.bet)}. ' : ''}${sd.waitLine ?? 'Waiting…'}',
            key: const Key('bet wait'),
            textAlign: TextAlign.center,
            maxLines: 2,
            style: Toon.text(16, weight: FontWeight.w600, color: Toon.muted),
          ),
        ),
      );
    } else if (c.phase == BjPhase.betting) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Ones at a tap; held, it speeds up in bigger steps.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ToonButton(
                    key: const Key('bet minus'),
                    color: Toon.card,
                    repeat: true,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                    tooltip: Desktop.keyTip('Bet less', '↓') ?? 'Bet less',
                    onPressed: c.bet > 0 ? () => c.nudge(-1) : null,
                    child: const Icon(Icons.remove_rounded, size: 20),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ToonButton(
                    key: const Key('bet plus'),
                    color: Toon.card,
                    repeat: true,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                    tooltip: Desktop.keyTip('Bet more', '↑') ?? 'Bet more',
                    onPressed: c.bet < c.maxBet ? () => c.nudge(1) : null,
                    child: const Icon(Icons.add_rounded, size: 20),
                  ),
                ),
                const SizedBox(width: 6),
                for (final v in c.table.chips)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ToonButton(
                      key: Key('chip $v'),
                      color: Toon.card,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      onPressed: c.bet + v <= c.maxBet ? () => c.addChip(v) : null,
                      child: Text('+${chips(v)}', style: Toon.text(15, weight: FontWeight.w700)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ToonButton(
                    key: const Key('max bet'),
                    color: Toon.card,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    onPressed: c.bet < c.maxBet ? c.maxOut : null,
                    child: Text('Max', style: Toon.text(15, weight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: ToonButton(
                  key: const Key('clear bet'),
                  color: Toon.card,
                  onPressed: c.bet > 0 ? c.clearBet : null,
                  child: const FittedBox(child: Text('Clear', maxLines: 1)),
                ),
              ),
              // Home tables: play chips back up to the starting stack.
              if (c.canTopUp) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: c.broke ? 2 : 1,
                  child: ToonButton(
                    key: const Key('top up'),
                    color: Toon.yellow,
                    tooltip: 'Back up to ${m(c.table.stack!)}',
                    onPressed: c.topUp,
                    child: FittedBox(
                      child: Text(c.broke ? 'Top up · ${chips(c.table.stack!)}' : 'Top up', maxLines: 1),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: WhyNot(
                  reason: c.canDeal || c.phase != BjPhase.betting
                      ? null
                      : c.bet < c.table.min
                      ? 'The least you can bet here is ${m(c.table.min)}'
                      : null,
                  child: ToonButton(
                    key: const Key('deal'),
                    color: Toon.green,
                    tooltip: Desktop.keyTip(null, 'Enter; ↑ ↓ change the bet'),
                    onPressed: c.canDeal ? c.deal : null,
                    child: FittedBox(child: Text(c.bet > 0 ? 'Deal · ${m(c.bet)}' : 'Deal', maxLines: 1)),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    } else if (c.canInsure) {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Insurance for ${m(c.insuranceCost)}? Pays 2 to 1 if the dealer has blackjack.',
            textAlign: TextAlign.center,
            style: Toon.text(14, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: ToonButton(
                  key: const Key('insure'),
                  color: Toon.yellow,
                  onPressed: c.canAffordInsurance ? () => c.insure(true) : null,
                  child: const FittedBox(child: Text('Insurance', maxLines: 1)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ToonButton(
                  key: const Key('no insurance'),
                  color: Toon.card,
                  onPressed: () => c.insure(false),
                  child: const FittedBox(child: Text('No thanks', maxLines: 1)),
                ),
              ),
            ],
          ),
        ],
      );
    } else if (c.yourTurn) {
      final moves = c.moves;
      // Online: the move tapped is on its way (its button says so, the
      // others wait; the row keeps its shape).
      final sent = c.sent;
      Widget move(BjMove mv, String label, Color color) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ToonButton(
            key: Key(mv.name),
            color: color,
            tooltip: Desktop.keyTip(null, _keyNames[mv]!),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            onPressed: sent == null && moves.contains(mv) ? () => c.act(mv) : null,
            child: Pending(
              on: sent == mv,
              child: FittedBox(child: Text(label, maxLines: 1)),
            ),
          ),
        ),
      );
      body = Row(
        children: [
          move(BjMove.hit, 'Hit', Toon.green),
          move(BjMove.stand, 'Stand', Toon.red),
          if (moves.contains(BjMove.double)) move(BjMove.double, 'Double', Toon.yellow),
          if (moves.contains(BjMove.split)) move(BjMove.split, 'Split', Toon.blue),
          if (moves.contains(BjMove.surrender)) move(BjMove.surrender, 'Give up', Toon.card),
        ],
      );
    } else {
      body = SizedBox(
        height: 48,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                c.hurrying
                    ? 'Hurrying along…'
                    : c.waitLine ??
                          switch (c.phase) {
                            BjPhase.dealing => 'Dealing…',
                            BjPhase.dealer => 'Dealer\'s turn…',
                            BjPhase.paid when c is ShowdownController && (c as ShowdownController).over =>
                              'Game over',
                            BjPhase.paid => 'Next hand coming up…',
                            BjPhase.playing => 'Others are playing…',
                            _ => 'Waiting…',
                          },
                textAlign: TextAlign.center,
                style: Toon.text(16, color: Toon.muted),
              ),
            ),
          ],
        ),
      );
    }
    // One height whatever's showing, so the table never changes size.
    return GameKeys(keys: _keys(), child: _padded(body));
  }

  static const _keyNames = {
    BjMove.hit: 'H',
    BjMove.stand: 'S',
    BjMove.double: 'D',
    BjMove.split: 'P',
    BjMove.surrender: 'G',
  };

  /// A keyboard: H hit, S stand, D double, P split, G give up; betting:
  /// ↑ ↓ the bet, Enter deals; insurance: Y / N.
  Map<LogicalKeyboardKey, VoidCallback?> _keys() {
    if (c.phase == BjPhase.betting) {
      return {
        LogicalKeyboardKey.arrowUp: c.bet < c.maxBet ? () => c.nudge(1) : null,
        LogicalKeyboardKey.arrowDown: c.bet > 0 ? () => c.nudge(-1) : null,
        LogicalKeyboardKey.enter: c.canDeal ? c.deal : null,
      };
    }
    if (c.canInsure) {
      return {
        LogicalKeyboardKey.keyY: c.canAffordInsurance ? () => c.insure(true) : null,
        LogicalKeyboardKey.keyN: () => c.insure(false),
      };
    }
    if (!c.yourTurn) return const {};
    final moves = c.moves;
    const keys = {
      BjMove.hit: LogicalKeyboardKey.keyH,
      BjMove.stand: LogicalKeyboardKey.keyS,
      BjMove.double: LogicalKeyboardKey.keyD,
      BjMove.split: LogicalKeyboardKey.keyP,
      BjMove.surrender: LogicalKeyboardKey.keyG,
    };
    return {
      for (final MapEntry(key: mv, value: k) in keys.entries) k: moves.contains(mv) ? () => c.act(mv) : null,
    };
  }

  Widget _padded(Widget body) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: SizedBox(
        height: 108,
        child: Align(alignment: Alignment.bottomCenter, child: body),
      ),
    );
  }
}

class _ResultPop extends StatelessWidget {
  const _ResultPop({super.key, required this.text, required this.color, required this.big});

  final String text;
  final Color color;
  final bool big;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 1800),
    builder: (context, t, _) {
      if (t >= 1) return const SizedBox.shrink();
      final grow = Curves.elasticOut.transform((t / 0.4).clamp(0, 1));
      return Align(
        alignment: const Alignment(0, 0.05),
        child: Opacity(
          opacity: t < 0.8 ? 1 : (1 - t) / 0.2,
          child: Transform.scale(
            scale: (0.4 + 0.6 * grow) * (big ? 1.3 : 1),
            child: ToonBox(
              color: color,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                text,
                style: Toon.text(22, weight: FontWeight.w700, color: Toon.on(color)),
              ),
            ),
          ),
        ),
      );
    },
  );
}
