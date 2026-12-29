import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/help/first_tips.dart';
import '../../../core/online/online_link.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/recap/player_card.dart';
import '../mahjong_notes.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import '../../bank/ui/bank_bits.dart';
import 'mahjong_card.dart';
import 'mahjong_controller.dart';
import 'mahjong_tiles.dart';

export 'mahjong_card.dart' show mahjongGuide;

/// American Mahjong, you and three bots, or with your party (bots in the
/// empty seats): one hand, or four. The walls and
/// the dice, the Charleston, then draw and discard towards a line of the
/// card ([MahjongCard], always a tap away).
class MahjongScreen extends StatefulWidget {
  const MahjongScreen({
    super.key,
    required this.difficulty,
    this.hands = 4,
    this.pace = 1,
    this.seed,
    this.stake,
    this.options,
  }) : link = null;

  /// With your party, online (inside an [OnlineGameFrame]).
  MahjongScreen.online({
    super.key,
    required OnlineLink this.link,
    required StakeTicket this.stake,
    this.pace = 1,
    this.options,
  }) : difficulty = Difficulty.normal,
       hands = link.state['hands'] as int? ?? 1,
       seed = null;

  /// The party's game (null: against bots).
  final OnlineLink? link;

  final Difficulty difficulty;
  final int hands;
  final double pace;
  final int? seed;

  /// The stake taken when you hit Play! (null: a free game).
  final StakeTicket? stake;

  /// The start and hints to use (null: what the player last chose).
  final MjOptions? options;

  @override
  State<MahjongScreen> createState() => _MahjongScreenState();
}

class _MahjongScreenState extends State<MahjongScreen> {
  late final Account _account = AccountScope.maybeRead(context) ?? Account();
  late StakeTicket _ticket =
      widget.stake ??
      StakeTicket(
        account: _account,
        gameId: 'mahjong',
        stake: 0,
        opponents: 3,
        difficulty: widget.difficulty,
      );

  late final BotGameSlot? _slot = widget.link == null ? BotGameSlot.of(context) : null;

  /// The keyboard's place along your rack.
  final _focus = HandFocus();

  late final MahjongController _c = MahjongController(
    difficulty: widget.difficulty,
    hands: widget.hands,
    pace: widget.pace,
    rng: widget.seed == null ? null : Random(widget.seed),
    you: _account.persona,
    saved: _slot?.take(),
    options: widget.options ?? MjOptions.fromJson(_account.toolState('mahjong')),
    wantsIntro: () => !_account.sawTip('mahjong.intro'),
    link: widget.link,
    onOptions: (o) => _account.saveToolState('mahjong', o.toJson()),
  )..addListener(_settle);

  /// For tests: the game behind the screen.
  @visibleForTesting
  MahjongController get controller => _c;

  @override
  void initState() {
    super.initState();
    _slot?.follow(_c, () => _ticket);
  }

  /// The last hand's done: first place wins, shared first ties.
  void _settle() {
    final g = _c.game;
    if (!g.isOver || _ticket.settled) return;
    final top = g.leaders;
    _ticket.settle(
      !top.contains(0)
          ? Outcome.loss
          : top.length == 1
          ? Outcome.win
          : Outcome.tie,
    );
  }

  void _playAgain() {
    setState(() => _ticket = _ticket.again());
    _c.playAgain();
  }

  void _introRead() {
    _account.tipShown('mahjong.intro');
    _c.closeIntro();
  }

  @override
  void dispose() {
    _slot?.stop();
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  String? _stage() => switch (_c.stage) {
    MjStage.opening => 'start',
    MjStage.charleston => 'charleston',
    MjStage.calling => 'call',
    MjStage.handOver || MjStage.over => 'win',
    MjStage.playing => 'turn',
  };

  Future<void> _leave() async {
    final link = widget.link;
    if (link != null) return link.leave(context, _ticket, over: _c.game.isOver);
    if (_c.game.isOver || await confirmLeave(context, _ticket)) {
      if (mounted) Navigator.of(context).pop();
    }
  }

  void _card() => showMahjongCard(context, _c);

  void _options() => showMahjongOptions(context, _c);

  void _tap(int id) {
    final why = _c.tapTile(id);
    if (why != null) toonSnack(context, why, duration: const Duration(seconds: 2));
  }

  /// What a tap on each rack tile does now (null: nothing).
  List<VoidCallback?> _taps() => [
    for (final r in _c.rack) _c.picking || _c.yourTurn ? () => _tap(r.id) : null,
  ];

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      body: Zoom.game(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _c,
            builder: (context, _) {
              final you = _c.game.scores[0];
              return Stack(
                children: [
                  GameLayout(
                    top: GameTopBar(
                      title: 'Mahjong',
                      subtitle: _c.clockLeft != null
                          ? '${_c.handLabel} · ${_c.clockLeft}s'
                          : widget.hands == 1
                          ? '${_c.handLabel} · ${_c.online ? 'With your party' : widget.difficulty.label}'
                          : '${_c.handLabel} · you ${MahjongController.signed(you)}',
                      onLeave: _leave,
                      ticket: _ticket,
                      guide: mahjongGuide,
                      stage: _stage,
                    ),
                    commentary: FirstTips(
                      game: 'mahjong',
                      tips: [
                        FirstTip(
                          'pass',
                          'Pass three you have no use for. Keep your pairs.',
                          when: !_c.intro && _c.picking,
                        ),
                        FirstTip(
                          'line',
                          'The card shows every winning hand. Pick one line and build it.',
                          when: !_c.intro && _c.yourTurn,
                        ),
                        FirstTip(
                          'call',
                          'Call a tile only if your line needs it: that set stays face up.',
                          when: _c.stage == MjStage.calling,
                        ),
                      ],
                      child: CommentaryStrip(
                        trailing: _c.link == null ? const AutoSkipPill() : null,
                        text: _c.commentary(),
                        yourMove: _c.yourMove,
                      ),
                    ),
                    table: _Table(c: _c, focus: _focus, taps: _taps(), onCard: _card),
                    panelExtra: _Side(c: _c, onCard: _card),
                    controls: GameKeys(
                      keys: _keys(),
                      child: _Actions(c: _c, onCard: _card, onOptions: _options),
                    ),
                  ),
                  if (_c.stage == MjStage.handOver) Positioned.fill(child: _HandOver(c: _c)),
                  if (_c.stage == MjStage.over) Positioned.fill(child: _over()),
                  if (_c.intro)
                    Positioned.fill(
                      child: MahjongIntro(c: _c, onDone: _introRead),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  /// Arrows walk along your rack, Enter or Space lifts a tile and then
  /// throws it (or picks it to pass). C the card, O options, S sort, K
  /// skip the start, P pass, G go on and X stop (or let a discard go), T
  /// take a discard, M Mahjong, J swap for a joker, N the next hand, 0–3
  /// the courtesy pass.
  Map<LogicalKeyboardKey, VoidCallback?> _keys() {
    final c = _c;
    if (c.intro) return const {};
    final g = c.game;
    const mahjong = MjCall.mahjong();
    final take = c.calls.where((x) => !x.mahjong).firstOrNull;
    final callM = c.calls.contains(mahjong);
    final voting = c.stage == MjStage.charleston && !c.sent && g.phase == MjPhase.voting;
    final courtesy = c.stage == MjStage.charleston && !c.sent && g.phase == MjPhase.courtesy;
    final pass = c.picking && c.whyNotPass == null ? c.passPicked : null;
    final VoidCallback? enter = c.stage == MjStage.calling
        ? (callM ? () => c.call(mahjong) : (take == null ? null : () => c.call(take)))
        : c.stage == MjStage.handOver
        ? c.nextHand
        : c.canWinNow
        ? c.declareWin
        : pass ?? (c.yourTurn && c.lifted != null ? c.discardLifted : null);
    final swaps = c.swaps;
    return {
      ..._focus.keys(_taps(), keep: true, enter: enter),
      LogicalKeyboardKey.keyC: _card,
      LogicalKeyboardKey.keyO: _options,
      LogicalKeyboardKey.keyS: c.stage == MjStage.opening || c.stage == MjStage.over ? null : c.sortRack,
      LogicalKeyboardKey.keyK: c.canSkip ? c.skipStart : null,
      LogicalKeyboardKey.keyP: pass,
      LogicalKeyboardKey.keyG: voting ? () => c.vote(true) : null,
      LogicalKeyboardKey.keyX: voting
          ? () => c.vote(false)
          : c.stage == MjStage.calling
          ? c.letGo
          : null,
      LogicalKeyboardKey.keyT: take == null ? null : () => c.call(take),
      LogicalKeyboardKey.keyM: c.canWinNow ? c.declareWin : (callM ? () => c.call(mahjong) : null),
      LogicalKeyboardKey.keyJ: swaps.isEmpty ? null : () => c.exchange(swaps.first.$1, swaps.first.$2),
      LogicalKeyboardKey.keyN: c.stage == MjStage.handOver ? c.nextHand : null,
      for (var n = 0; n <= 3; n++)
        for (final k in [
          if (n == 0) ...[
            LogicalKeyboardKey.digit0,
            LogicalKeyboardKey.numpad0,
          ] else
            ...GameKeys.digits[n - 1],
        ])
          k: courtesy ? () => c.offerCourtesy(n) : null,
    };
  }

  Widget _over() {
    final g = _c.game;
    final top = g.leaders;
    final won = top.contains(0);
    final you = g.scores[0];
    final pts = '${MahjongController.signed(you)} point${you.abs() == 1 ? '' : 's'}';
    final all = g.scores.every((s) => s == 0);
    return GameOverCard(
      face: _c.personas[won ? 0 : top.first],
      title: all
          ? 'Nobody won'
          : won
          ? (top.length == 1 ? 'You won!' : 'A tie at the top!')
          : '${_c.name(top.first)} won',
      subtitle: all
          ? (widget.hands == 1 ? 'A wall game: nobody pays.' : 'Four wall games: nobody paid a thing.')
          : widget.hands == 1
          ? 'One hand: you finished on $pts.'
          : '${widget.hands} hands: you finished on $pts.',
      ticket: _ticket,
      won: won && !all,
      recap: _c.recap,
      extra: _Results(c: _c),
      onAgain: widget.link == null ? _playAgain : widget.link!.rematch,
      againLabel: widget.link?.rematchLabel ?? 'Play again',
      leaveLabel: widget.link == null ? 'Games' : 'Back to party',
      onLeave: widget.link == null ? () => Navigator.of(context).pop() : _leave,
    );
  }
}

// --- Where everything goes ---------------------------------------------------------

/// Which way a seat is from you: right, across (up), left; you're down.
Offset _toward(int seat, double far) => switch (seat % 4) {
  1 => Offset(far, -far * 0.25),
  2 => Offset(0, -far),
  3 => Offset(-far, -far * 0.25),
  _ => Offset(0, far),
};

/// Wind letters (seat winds round the compass).
const _windLetters = ['E', 'S', 'W', 'N'];
const _windNames = ['East', 'South', 'West', 'North'];

/// The table worked out for one size: the others along the top of the
/// felt, the walls round the discards in the middle, your exposed groups
/// on top of your rack, the rack along the bottom (two rows on a phone
/// held upright).
class _Geo {
  _Geo(this.c, this.size, this.wide) {
    final g = c.game;
    final w = size.width, h = size.height;
    n = c.rack.length;
    tw = wide ? min(44.0, (w - 24) / 14) : min(48.0, (w - 20) / 8);
    th = tileHeight(tw);
    rows = !wide && n > 8 ? 2 : 1;
    cols = rows == 2 ? 7 : max(1, n);
    lift = th * 0.2;
    final rackH = lift + rows * th + (rows - 1) * rowGap + 9;
    rack = Rect.fromLTWH(0, h - rackH, w, rackH);
    x0 = (w - cols * tw) / 2;

    mw = wide ? min(22.0, tw * 0.75) : 22;
    final ledgeH = g.exposed[0].isEmpty ? 0.0 : tileHeight(mw) + 7;
    ledge = Rect.fromLTWH(8, rack.top - ledgeH, w - 16, ledgeH);
    final pinsH = wide ? 0.0 : MjPins.rowsFor(c) * pinRow + 5;
    pins = Rect.fromLTWH(12, ledge.top - pinsH, w - 24, pinsH);
    felt = Rect.fromLTRB(0, 0, w, pins.top);
    final inner = Rect.fromLTRB(21, 15, w - 21, felt.bottom - 13);

    // The others: left, across, right.
    ow = wide ? 14 : 13;
    final colW = inner.width / 3;
    var most = 0;
    for (final p in [1, 2, 3]) {
      most = max(most, groupRows(g.exposed[p], ow, colW - 4));
    }
    final oppH = headH + most * (tileHeight(ow) + 3);
    for (final p in [1, 2, 3]) {
      seats[p] = Rect.fromLTWH(inner.left + colW * const {3: 0, 2: 1, 1: 2}[p]!, inner.top, colW, oppH);
    }
    middle = Rect.fromLTRB(inner.left, inner.top + oppH + 3, inner.right, inner.bottom);
    pool = middle.deflate(wallThick + 5);
  }

  static const headH = 53.0, rowGap = 3.0, pinRow = 21.0, wallThick = 11.0;

  final MahjongController c;
  final Size size;
  final bool wide;

  /// Your rack: tiles, their size, rows and columns, how far a lifted one
  /// rises, where the first column starts.
  late int n, rows, cols;
  late double tw, th, lift, x0;
  late Rect rack, ledge, pins, felt, middle, pool;

  /// Tile widths in your exposed groups and in the others'.
  late double mw, ow;
  final seats = <int, Rect>{};

  /// Rows [groups] take wrapped into [width], tiles [tw] wide.
  static int groupRows(List<Exposure> groups, double tw, double width) {
    if (groups.isEmpty) return 0;
    var rows = 1;
    var x = 0.0;
    for (final e in groups) {
      final part = e.size * tw;
      if (x > 0 && x + part > width) {
        rows++;
        x = 0;
      }
      x += part + 4;
    }
    return rows;
  }

  /// Top-left of the rack's [i]th place (not lifted), in the table.
  Offset slot(int i) {
    final row = i ~/ cols, col = i % cols;
    return Offset(x0 + col * tw, rack.top + lift + row * (th + rowGap));
  }

  /// The place nearest a tile whose middle is at [at].
  int nearest(Offset at) {
    final row = ((at.dy - rack.top - lift - th / 2) / (th + rowGap)).round().clamp(0, rows - 1);
    final col = ((at.dx - x0) / tw).floor().clamp(0, cols - 1);
    return (row * cols + col).clamp(0, max(0, n - 1));
  }
}

// --- The table --------------------------------------------------------------------

class _Table extends StatelessWidget {
  const _Table({required this.c, required this.focus, required this.taps, required this.onCard});

  final MahjongController c;
  final HandFocus focus;
  final List<VoidCallback?> taps;
  final VoidCallback onCard;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      final wide = GameLayout.wide(context);
      final geo = _Geo(c, size, wide);
      final g = c.game;
      final children = <Widget>[
        Positioned.fromRect(rect: geo.felt, child: const FeltPanel()),
        Positioned.fromRect(
          rect: geo.middle,
          child: _Middle(c: c, pool: geo.pool.shift(-geo.middle.topLeft)),
        ),
        // A tap anywhere on the felt hurries the start along.
        if (c.stage == MjStage.opening && !c.intro)
          Positioned.fromRect(
            rect: geo.felt,
            child: GestureDetector(
              key: const Key('hurry'),
              behavior: HitTestBehavior.opaque,
              onTap: c.speedUp,
            ),
          ),
        for (final p in [1, 2, 3])
          Positioned.fromRect(
            rect: geo.seats[p]!,
            child: _Seat(c: c, p: p, tw: geo.ow),
          ),
        if (!wide)
          Positioned.fromRect(
            rect: geo.pins,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: MjPins(c: c, onCard: onCard),
            ),
          ),
        if (g.exposed[0].isNotEmpty)
          Positioned.fromRect(
            rect: geo.ledge,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _Groups(c: c, p: 0, tw: geo.mw),
              ),
            ),
          ),
        Positioned.fill(
          child: _Rack(c: c, geo: geo, focus: focus, taps: taps),
        ),
      ];
      _bubbles(context, geo, children);
      return Stack(clipBehavior: Clip.none, children: children);
    },
  );

  /// What everyone calls, by their seat, clear of faces, tiles and each
  /// other.
  void _bubbles(BuildContext context, _Geo geo, List<Widget> children) {
    final hard = <Rect>[
      geo.rack,
      for (final p in [1, 2, 3]) geo.seats[p]!,
    ];
    // The discards so far, which a remark keeps off.
    final n = c.game.discards.length;
    final (cols, tw) = _PoolPainter.fit(geo.pool.size, n);
    final thrown = Rect.fromLTWH(
      geo.pool.center.dx - cols * tw / 2,
      geo.pool.top,
      cols * tw,
      (n / cols).ceil() * tw * _PoolPainter.pitch,
    );
    for (final p in [0, 1, 2, 3]) {
      var said = c.speech[p];
      if (said == null || c.stage == MjStage.over) continue;
      final seat = p == 0 ? geo.rack : geo.seats[p]!;
      final aside = c.asides.contains(p);
      var spot = bubbleSpot(
        text: said,
        context: context,
        seat: seat,
        area: geo.size,
        sides: p == 0 ? const [BubbleSide.above] : const [BubbleSide.below],
        hard: [...hard, if (aside) thrown],
        gap: 4,
        always: !aside,
      );
      if (spot == null) {
        // No room by them: on the bare felt under the discards, by name.
        said = '${c.name(p)}: $said';
        final Size(:width, :height) = SpeechBubble.sizeOf(said, context);
        final room = geo.pool.right - geo.pool.left - width;
        if (room < 0) continue;
        spot = Rect.fromLTWH(
          (seat.center.dx - width / 2).clamp(geo.pool.left, geo.pool.left + room),
          thrown.bottom + 6,
          width,
          height,
        );
        // Above the count of what's left in the wall, or not said at all.
        if (spot.bottom > geo.pool.bottom - 18 || hard.any(spot.overlaps)) continue;
      }
      hard.add(spot);
      children.add(
        BubbleAt(
          spot,
          bubble: SpeechBubble(
            said,
            key: ValueKey('say$p-${c.speechId}'),
            color: p == 0 ? Toon.yellow : null,
          ),
        ),
      );
    }
  }
}

// --- The middle: walls and discards ---------------------------------------------------

/// Where the wall's 76 stacks go round a box, clockwise from the right end
/// of your own wall (each player's wall starts at their right hand).
class _Ring {
  _Ring(Rect r, double t) {
    final across = (38 * r.width / (r.width + r.height)).round().clamp(10, 28).toInt();
    final up = 38 - across;
    final w = r.width / across, h = (r.height - 2 * t - 4) / up;
    for (var i = 0; i < across; i++) {
      slots.add(Rect.fromLTWH(r.right - (i + 1) * w, r.bottom - t, w, t));
    }
    for (var i = 0; i < up; i++) {
      slots.add(Rect.fromLTWH(r.left, r.bottom - t - 2 - (i + 1) * h, t, h));
    }
    for (var i = 0; i < across; i++) {
      slots.add(Rect.fromLTWH(r.left + i * w, r.top, w, t));
    }
    for (var i = 0; i < up; i++) {
      slots.add(Rect.fromLTWH(r.right - t, r.top + t + 2 + i * h, t, h));
    }
    starts = {0: 0, 3: across, 2: across + up, 1: 2 * across + up};
    counts = {0: across, 3: up, 2: across, 1: up};
  }

  static const stacks = 76;

  final slots = <Rect>[];
  late final Map<int, int> starts, counts;

  /// Where East breaks the wall: [sum] stacks along from their right.
  int breakAt(int east, int sum) => (starts[east]! + min<int>(sum, counts[east]! - 1)) % stacks;
}

class _WallPainter extends CustomPainter {
  _WallPainter({
    required this.tiles,
    required this.east,
    required this.sum,
    required this.built,
    required this.mark,
    required this.ink,
  });

  /// Tiles left in the wall.
  final int tiles;
  final int east, sum;

  /// How much of the wall is built (the start's first step): 0 to 1.
  final double built;

  /// Show where it was broken.
  final bool mark;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = _Ring(Offset.zero & size, _Geo.wallThick);
    final at = ring.breakAt(east, sum);
    final left = (tiles + 1) ~/ 2;
    final gone = _Ring.stacks - left;
    final body = Paint()..color = MjColors.jadeDark;
    final top = Paint()..color = MjColors.jade;
    final shine = Paint()..color = MjColors.jadeLight;
    final edge = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    for (var k = 0; k < _Ring.stacks; k++) {
      // Tiles are taken clockwise from the break: stack k goes kth.
      if (k < gone) continue;
      final s = (at + k) % _Ring.stacks;
      if (built < 1 && s >= built * _Ring.stacks) continue;
      var r = ring.slots[s].deflate(0.7);
      // An odd tile left: the stack at the front is one high.
      final one = k == gone && tiles.isOdd;
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(2.4));
      canvas.drawRRect(rr, one ? top : body);
      if (!one) {
        // Two high: the top tile's face, a touch smaller.
        r = Rect.fromLTRB(r.left + 0.6, r.top + 0.4, r.right - 0.6, r.bottom - 2.6);
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), top);
        canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(1.8), const Radius.circular(1.4)), shine);
      }
      canvas.drawRRect(rr, edge);
    }
    if (mark) {
      final c = ring.slots[at].center;
      canvas.drawCircle(c, 6.5, Paint()..color = Toon.yellow);
      canvas.drawCircle(
        c,
        6.5,
        Paint()
          ..color = ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_WallPainter old) =>
      old.tiles != tiles ||
      old.east != east ||
      old.sum != sum ||
      old.built != built ||
      old.mark != mark ||
      old.ink != ink;
}

/// The discards, face up in rows as they came, all but the newest (that
/// one flies in as its own widget).
class _PoolPainter extends CustomPainter {
  _PoolPainter(this.tiles, this.cols, this.tw, this.origin, this.ink, this.round);

  final List<int> tiles;
  final int cols;
  final double tw;
  final Offset origin;
  final Color ink;
  final int round;

  static const pitch = 1.4;

  /// The most columns and the biggest tiles that hold [count] discards in
  /// [area] (in steps, so the rows don't reflow with every tile).
  static (int, double) fit(Size area, int count) {
    var cap = 112;
    for (final c in const [18, 32, 50, 72, 112]) {
      if (count <= c) {
        cap = c;
        break;
      }
    }
    var best = (max(1, area.width ~/ 15), 15.0);
    var found = false;
    for (var cols = 4; cols <= 32; cols++) {
      final tw = min(34.0, area.width / cols);
      final rows = (area.height / (tw * pitch)).floor();
      if (cols * rows >= cap && (!found || tw > best.$2)) {
        best = (cols, tw);
        found = true;
      }
    }
    return best;
  }

  static Offset at(int i, int cols, double tw, Offset origin) =>
      origin + Offset((i % cols) * tw, (i ~/ cols) * tw * pitch);

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, t) in tiles.indexed) {
      MjPictures.draw(canvas, at(i, cols, tw, origin), tw - 1.5, t, ink);
    }
  }

  @override
  bool shouldRepaint(_PoolPainter old) =>
      old.tiles.length != tiles.length ||
      old.cols != cols ||
      old.tw != tw ||
      old.origin != origin ||
      old.ink != ink ||
      old.round != round;
}

class _Middle extends StatelessWidget {
  const _Middle({required this.c, required this.pool});

  final MahjongController c;

  /// Where the discards go, inside the walls.
  final Rect pool;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final ink = Toon.ink;
    final opening = c.stage == MjStage.opening;
    Widget wall(double built) => CustomPaint(
      painter: _WallPainter(
        tiles: c.wallShown,
        east: g.dealer,
        sum: g.dice[0] + g.dice[1],
        built: built,
        mark: opening && (c.open == MjOpen.breaking || c.open == MjOpen.dealing),
        ink: ink,
      ),
    );
    final n = g.discards.length;
    final (cols, tw) = _PoolPainter.fit(pool.size, n);
    final origin = pool.topLeft + Offset((pool.width - cols * tw) / 2, 0);
    final newest = n == 0 ? null : g.discards.last;
    final offered = g.phase == MjPhase.claims && newest != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: opening && c.open == MjOpen.walls && !c.intro
                ? TweenAnimationBuilder<double>(
                    key: ValueKey('walls${c.round}'),
                    tween: Tween(begin: 0, end: 1),
                    duration: Motion.of(Duration(milliseconds: (900 * c.pace).round())),
                    builder: (context, t, _) => wall(t),
                  )
                : wall(opening && c.intro ? 0 : 1),
          ),
        ),
        if (n > 1)
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PoolPainter(g.discards.sublist(0, n - 1), cols, tw, origin, ink, c.round),
              ),
            ),
          ),
        if (newest != null)
          Positioned(
            left: _PoolPainter.at(n - 1, cols, tw, origin).dx,
            top: _PoolPainter.at(n - 1, cols, tw, origin).dy,
            child: DealIn(
              key: ValueKey('discard${c.discardId}-${c.round}'),
              from: _toward(g.discardedBy.last, 110),
              child: MjTileView(key: const Key('newest'), tile: newest, width: tw - 1.5, glow: offered),
            ),
          ),
        if (opening && !c.intro && (c.open == MjOpen.dice || c.open == MjOpen.breaking))
          Positioned.fill(
            child: Center(
              child: RepaintBoundary(
                child: RollingDice(a: g.dice[0], b: g.dice[1], roll: c.round, size: 40),
              ),
            ),
          ),
        if (c.stage == MjStage.charleston)
          Positioned.fromRect(
            rect: pool,
            child: Center(child: _PassSign(c: c)),
          ),
        // What's left to draw, in figures too.
        if (!opening)
          Positioned(
            right: _Geo.wallThick + 6,
            bottom: _Geo.wallThick + 3,
            child: Text(
              '${c.wallShown} in the wall',
              key: const Key('wall'),
              style: Toon.text(11, weight: FontWeight.w600, color: MjColors.ivory.withValues(alpha: 0.75)),
            ),
          ),
      ],
    );
  }
}

/// The Charleston's signpost in the middle of the table: which pass this
/// is and which way it goes.
class _PassSign extends StatelessWidget {
  const _PassSign({required this.c});

  final MahjongController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final soft = MjColors.ivory.withValues(alpha: 0.8);
    final (icon, line) = switch (g.phase) {
      MjPhase.passing => (
        const [
          Icons.arrow_forward_rounded,
          Icons.arrow_upward_rounded,
          Icons.arrow_back_rounded,
        ][Mahjong.passSteps[g.passNo] - 1],
        'Pass ${Mahjong.passNames[min(g.passNo, 5)]}',
      ),
      MjPhase.voting => (Icons.replay_rounded, 'Once more round?'),
      _ => (Icons.swap_vert_rounded, 'Courtesy pass'),
    };
    final passes = g.passNo >= 3 ? 6 : 3;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: AnimatedSwitcher(
        duration: Motion.of(Motion.normal),
        child: Column(
          key: ValueKey('sign ${g.phase.name} ${g.passNo}'),
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: soft),
            Text(
              line,
              style: Toon.text(16, weight: FontWeight.w700, color: soft),
            ),
            if (g.phase == MjPhase.passing) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < passes; i++)
                    Container(
                      width: 9,
                      height: 9,
                      margin: EdgeInsets.only(left: i == 3 ? 9 : 3, right: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i < g.passNo ? soft : (i == g.passNo ? Toon.yellow : null),
                        border: Border.all(color: soft, width: 1.5),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// --- Tiles laid face up ---------------------------------------------------------------

/// A run of tiles painted in one go (exposed groups, a hand laid down).
class _TilesPainter extends CustomPainter {
  _TilesPainter(this.tiles, this.tw, this.ink);

  final List<int> tiles;
  final double tw;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (i, t) in tiles.indexed) {
      MjPictures.draw(canvas, Offset(i * tw, 0), tw - 1, t, ink);
    }
  }

  @override
  bool shouldRepaint(_TilesPainter old) {
    if (old.tw != tw || old.ink != ink || old.tiles.length != tiles.length) return true;
    for (var i = 0; i < tiles.length; i++) {
      if (old.tiles[i] != tiles[i]) return true;
    }
    return false;
  }
}

class _TileRow extends StatelessWidget {
  const _TileRow(this.tiles, this.tw);

  final List<int> tiles;
  final double tw;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(tiles.length * tw, tileHeight(tw - 1)),
    painter: _TilesPainter([...tiles], tw, Toon.ink),
  );
}

/// A seat's exposed groups. One holding a joker you could take right now
/// (you hold the real tile, it's your turn) is ringed: tap it to swap.
class _Groups extends StatelessWidget {
  const _Groups({required this.c, required this.p, required this.tw});

  final MahjongController c;
  final int p;
  final double tw;

  @override
  Widget build(BuildContext context) {
    final swaps = c.swaps;
    return Wrap(
      spacing: 4,
      runSpacing: 3,
      alignment: WrapAlignment.center,
      children: [
        for (final (i, e) in c.game.exposed[p].indexed)
          () {
            final can = swaps.contains((p, i));
            final row = _TileRow(e.tiles, tw);
            return Pop(
              key: ValueKey('group$p-$i-${c.round}'),
              child: can
                  ? Tooltip(
                      message: Desktop.keyTip('Swap your ${kindName(e.kind)} for the joker', 'J') ?? '',
                      child: GestureDetector(
                        key: Key('swap $p $i'),
                        onTap: () => c.exchange(p, i),
                        child: DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: Toon.yellow, width: 2.5),
                          ),
                          child: row,
                        ),
                      ).clickable,
                    )
                  : row,
            );
          }(),
      ],
    );
  }
}

/// A seat wind's letter in a disc (East in red); [lit]: their turn.
class WindBadge extends StatelessWidget {
  const WindBadge({super.key, required this.wind, required this.size, this.lit = false});

  final int wind;
  final double size;
  final bool lit;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: lit ? Toon.yellow : MjColors.ivory,
      shape: BoxShape.circle,
      border: Border.all(color: Toon.inkLight, width: 1.5),
    ),
    child: Text(
      _windLetters[wind],
      style: Toon.text(size * 0.55, weight: FontWeight.w700, color: wind == 0 ? MjColors.red : MjColors.navy),
    ),
  );
}

/// Their tiles, face down in a row (a count would do, but you can see a
/// rack).
class _BacksPainter extends CustomPainter {
  _BacksPainter(this.count, this.ink);

  final int count;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final w = min(7.0, size.width / 14);
    final x0 = (size.width - count * w) / 2;
    final edge = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    for (var i = 0; i < count; i++) {
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x0 + i * w + 0.4, 0.5, w - 0.8, size.height - 1),
        const Radius.circular(1.8),
      );
      canvas.drawRRect(r, Paint()..color = MjColors.jade);
      canvas.drawRRect(r, edge);
    }
  }

  @override
  bool shouldRepaint(_BacksPainter old) => old.count != count || old.ink != ink;
}

/// Another player: face with their seat wind, name and what they hold,
/// their rack's backs, their exposed groups.
class _Seat extends StatelessWidget {
  const _Seat({required this.c, required this.p, required this.tw});

  final MahjongController c;
  final int p;
  final double tw;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final now = g.turn == p && g.phase == MjPhase.turn && c.stage == MjStage.playing;
    final s = g.scores[p];
    final held = c.dealtTo(p);
    return Column(
      children: [
        PlayerTap(
          table: TableInfo(
            gameId: 'mahjong',
            title: 'Mahjong',
            notes: const MahjongNotes(),
            difficulty: c.online ? null : c.difficulty,
            color: const Color(0xFF2FA37E),
          ),
          who: c.personas[p],
          bot: c.link?.isBot(p) ?? true,
          level: c.link?.levelOf(p),
          child: SizedBox(
            height: 40,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    FaceRing(c.personas[p], size: 28, color: now ? Toon.yellow : null),
                    Positioned(
                      right: -6,
                      bottom: -4,
                      child: Tooltip(
                        message: '${_windNames[g.seatWind(p)]}${g.seatWind(p) == 0 ? ': the dealer' : ''}',
                        child: WindBadge(wind: g.seatWind(p), size: 17, lit: now),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: NamePlate(
                    c.personas[p].name,
                    key: Key('seat $p'),
                    line: c.hands == 1 ? '$held tiles' : '${MahjongController.signed(s)} · $held',
                    maxWidth: 84,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 2),
        SizedBox(
          height: 9,
          width: double.infinity,
          child: RepaintBoundary(child: CustomPaint(painter: _BacksPainter(held, Toon.ink))),
        ),
        const SizedBox(height: 1),
        Expanded(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            maxHeight: double.infinity,
            child: _Groups(c: c, p: p, tw: tw),
          ),
        ),
      ],
    );
  }
}

// --- Your rack -----------------------------------------------------------------------

/// Your tiles standing on the rack. Drag one along to move it (the others
/// slide aside); on your turn, drag or flick it up onto the table to
/// discard it. A tap lifts it (tap again to discard), or picks it to pass.
class _Rack extends StatefulWidget {
  const _Rack({required this.c, required this.geo, required this.focus, required this.taps});

  final MahjongController c;
  final _Geo geo;
  final HandFocus focus;
  final List<VoidCallback?> taps;

  @override
  State<_Rack> createState() => _RackState();
}

class _RackState extends State<_Rack> {
  /// The tile being dragged, where its top-left is now, where in it the
  /// finger took hold, where it would drop, and whether it's out over the
  /// table (let go: discarded).
  int? _drag;
  Offset _at = Offset.zero, _grab = Offset.zero;
  var _target = 0;
  var _out = false;

  Offset _local(Offset global) => (context.findRenderObject()! as RenderBox).globalToLocal(global);

  void _start(RackTile r, int index, DragStartDetails d) {
    final geo = widget.geo;
    final slot = geo.slot(index);
    setState(() {
      _drag = r.id;
      _at = slot;
      _grab = _local(d.globalPosition) - slot;
      _target = index;
      _out = false;
    });
    Haptics.tick();
  }

  void _move(DragUpdateDetails d) {
    if (_drag == null) return;
    final geo = widget.geo;
    final at = _local(d.globalPosition) - _grab;
    final mid = at + Offset(geo.tw / 2, geo.th / 2);
    final out = widget.c.yourTurn && mid.dy < geo.rack.top - geo.th * 0.15;
    final target = geo.nearest(mid);
    if (out != _out || target != _target) Haptics.tick();
    setState(() {
      _at = at;
      _out = out;
      _target = target;
    });
  }

  void _end(DragEndDetails d) {
    final id = _drag;
    if (id == null) return;
    final c = widget.c;
    final flick =
        c.yourTurn &&
        d.velocity.pixelsPerSecond.dy < -700 &&
        _at.dy < widget.geo.rack.top - widget.geo.th * 0.1;
    final out = _out || flick;
    final target = _target;
    setState(() => _drag = null);
    if (out) {
      c.discard(id);
    } else {
      c.moveTile(id, target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c, geo = widget.geo;
    final shown = c.dealtTo(0).clamp(0, c.rack.length);
    final order = [...c.rack.take(shown)];
    final drag = _drag;
    if (drag != null) {
      final from = order.indexWhere((r) => r.id == drag);
      if (from < 0) {
        _drag = null;
      } else if (!_out) {
        order.insert(_target.clamp(0, order.length - 1), order.removeAt(from));
      }
    }
    final marks = c.marks;
    final nudge = c.nudge;
    final children = <Widget>[
      // The rack itself: a lip of wood under each row.
      for (var row = 0; row < geo.rows; row++)
        if (row == 0 || shown > row * geo.cols)
          Positioned(
            left: geo.x0 - 7,
            width: geo.cols * geo.tw + 14,
            top: geo.rack.top + geo.lift + row * (geo.th + _Geo.rowGap) + geo.th - 9,
            height: 15,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: MjColors.rack,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Toon.ink, width: 2),
                boxShadow: const [BoxShadow(color: MjColors.rackDark, offset: Offset(0, 2))],
              ),
            ),
          ),
    ];
    Widget? dragged;
    for (final (i, r) in order.indexed) {
      final index = c.rack.indexWhere((x) => x.id == r.id);
      final leaving = c.leaving.contains(r.id);
      final picked = c.picked.contains(r.id);
      final up = picked || c.lifted == r.id;
      final isDrag = r.id == drag;
      var at = geo.slot(i);
      if (up) at -= Offset(0, geo.lift);
      if (leaving) at += _toward(c.leavingTo, 160);
      if (isDrag) at = _at;
      final tap = index < widget.taps.length ? widget.taps[index] : null;
      final face = Stack(
        clipBehavior: Clip.none,
        children: [
          MjTileView(tile: r.tile, width: geo.tw - 1.5, glow: up || (isDrag && _out)),
          if (marks.contains(r.id))
            Positioned(
              right: 3,
              top: 3,
              child: Container(
                key: Key('mark ${r.id}'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Toon.orange,
                  shape: BoxShape.circle,
                  border: Border.all(color: Toon.inkLight, width: 1.2),
                ),
              ),
            ),
          if (nudge == r.id && !up)
            Positioned(
              left: 0,
              right: 0,
              top: -9,
              child: Center(
                child: Container(
                  key: const Key('nudge'),
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: Toon.teal,
                    shape: BoxShape.circle,
                    border: Border.all(color: Toon.inkLight, width: 1.5),
                  ),
                  child: const Icon(Icons.arrow_upward_rounded, size: 11, color: Toon.inkLight),
                ),
              ),
            ),
          if (c.fresh.contains(r.id) && c.stage != MjStage.opening)
            Positioned(
              left: geo.tw * 0.3,
              right: geo.tw * 0.3,
              bottom: geo.tw * 0.2,
              height: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Toon.yellow, borderRadius: BorderRadius.circular(2)),
              ),
            ),
        ],
      );
      final tile = Semantics(
        label: tileName(r.tile),
        button: tap != null,
        selected: up,
        child: GestureDetector(
          key: ValueKey('tile ${r.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: tap,
          onPanStart: leaving || c.stage == MjStage.opening ? null : (d) => _start(r, i, d),
          onPanUpdate: _move,
          onPanEnd: _end,
          onPanCancel: () => setState(() => _drag = null),
          child: face,
        ).liftsAt(isDrag ? null : widget.focus, index),
      );
      final placed = AnimatedPositioned(
        key: ValueKey('rack ${r.id}'),
        duration: isDrag ? Duration.zero : Motion.of(leaving ? Motion.slow : Motion.normal),
        curve: leaving ? Motion.exit : Motion.ease,
        left: at.dx,
        top: at.dy,
        child: AnimatedOpacity(
          duration: Motion.of(Motion.slow),
          opacity: leaving ? 0 : 1,
          child: AnimatedScale(
            duration: Motion.of(Motion.fast),
            scale: isDrag ? 1.1 : 1,
            child: DealIn(
              // From the wall (the deal, a draw), or from whoever passed it.
              from: c.freshFrom == null ? const Offset(0, -90) : _toward(c.freshFrom!, 150),
              child: tile,
            ),
          ),
        ),
      );
      if (isDrag) {
        dragged = placed;
      } else {
        children.add(placed);
      }
    }
    // The one in hand goes over the rest.
    if (dragged != null) children.add(dragged);
    final rack = Stack(clipBehavior: Clip.none, children: children);
    return RepaintBoundary(child: rack);
  }
}

// --- The side panel (on its side, and on a desktop) ------------------------------------

/// Beside the table: the lines you pinned, the points in a game of several
/// hands, and where there's room (a desktop window) the card itself.
class _Side extends StatelessWidget {
  const _Side({required this.c, required this.onCard});

  final MahjongController c;
  final VoidCallback onCard;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final roomy = box.maxHeight >= 330;
      final pins = MjPins(c: c, onCard: onCard, rowHeight: 20);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: roomy
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  pins,
                  const SizedBox(height: 6),
                  Expanded(child: MahjongCard(c: c, embedded: true)),
                ],
              )
            : SingleChildScrollView(child: pins),
      );
    },
  );
}

// --- What you can do -------------------------------------------------------------------

class _Actions extends StatelessWidget {
  const _Actions({required this.c, required this.onCard, required this.onOptions});

  final MahjongController c;
  final VoidCallback onCard, onOptions;

  static Widget _label(String s, {double size = 16}) =>
      Text(s, style: Toon.text(size, weight: FontWeight.w700));

  @override
  Widget build(BuildContext context) {
    final wide = GameLayout.wide(context);
    final g = c.game;
    const pad = EdgeInsets.symmetric(horizontal: 13, vertical: 9);
    final main = <Widget>[];
    switch (c.stage) {
      case MjStage.opening:
        if (!c.intro) {
          main.add(
            ToonButton(
              key: const Key('skip'),
              padding: pad,
              color: Toon.card,
              tooltip: Desktop.keyTip('Skip the start', 'K'),
              onPressed: c.canSkip ? c.skipStart : null,
              child: _label('Skip to play'),
            ),
          );
        }
      case MjStage.charleston:
        switch (g.phase) {
          case MjPhase.voting:
            main.addAll([
              ToonButton(
                key: const Key('stop'),
                padding: pad,
                color: Toon.card,
                tooltip: Desktop.keyTip('Stop here', 'X'),
                onPressed: c.sent ? null : () => c.vote(false),
                child: _label('Stop here'),
              ),
              ToonButton(
                key: const Key('go on'),
                padding: pad,
                tooltip: Desktop.keyTip('Go round again', 'G'),
                onPressed: c.sent ? null : () => c.vote(true),
                child: _label('Go again'),
              ),
            ]);
          case MjPhase.courtesy:
            main.addAll([
              for (var n = 0; n <= 3; n++)
                ToonButton(
                  key: Key('courtesy $n'),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  color: n == 0 ? Toon.card : Toon.yellow,
                  tooltip: Desktop.keyTip(n == 0 ? 'No swap' : 'Swap $n', '$n'),
                  onPressed: c.sent ? null : () => c.offerCourtesy(n),
                  child: _label(n == 0 ? 'None' : '$n'),
                ),
            ]);
          default:
            final n = c.picked.length;
            final courtesy = g.phase == MjPhase.courtesyPass;
            final where = courtesy ? 'across' : Mahjong.passNames[min(g.passNo, 5)];
            final blind = !courtesy && g.blindAllowed && n < 3;
            main.addAll([
              ToonButton(
                key: const Key('skip'),
                padding: pad,
                color: Toon.card,
                tooltip: Desktop.keyTip('Skip to play', 'K'),
                onPressed: c.canSkip ? c.skipStart : null,
                child: _label('Skip'),
              ),
              WhyNot(
                reason: c.picking ? c.whyNotPass : null,
                child: ToonButton(
                  key: const Key('pass'),
                  padding: pad,
                  tooltip: Desktop.keyTip('Pass', 'P'),
                  onPressed: c.picking && c.whyNotPass == null ? c.passPicked : null,
                  child: _label(blind ? 'Pass $n + ${3 - n} blind' : 'Pass $where'),
                ),
              ),
            ]);
        }
      case MjStage.calling:
        main.addAll([
          MjTileView(tile: g.discard, width: 28, glow: true),
          ToonButton(
            key: const Key('let go'),
            padding: pad,
            color: Toon.card,
            tooltip: Desktop.keyTip('Let it go', 'X'),
            onPressed: c.letGo,
            child: _label('Pass'),
          ),
          for (final call in c.calls)
            ToonButton(
              key: Key(call.mahjong ? 'mahjong' : 'call ${call.size}'),
              padding: pad,
              color: call.mahjong ? Toon.green : Toon.yellow,
              tooltip: Desktop.keyTip(call.mahjong ? 'Mahjong' : 'Call it', call.mahjong ? 'M' : 'T'),
              onPressed: () => c.call(call),
              child: _label(call.mahjong ? 'Mahjong!' : groupName(call.size)),
            ),
        ]);
      case MjStage.playing:
        if (c.yourTurn) {
          final swaps = c.swaps;
          main.addAll([
            if (swaps.isNotEmpty)
              ToonButton(
                key: const Key('swap'),
                padding: pad,
                color: Toon.purple,
                tooltip: Desktop.keyTip('Swap for a joker', 'J'),
                onPressed: () => c.exchange(swaps.first.$1, swaps.first.$2),
                child: _label('Joker'),
              ),
            if (c.canWinNow)
              ToonButton(
                key: const Key('mahjong'),
                padding: pad,
                color: Toon.green,
                tooltip: Desktop.keyTip('Mahjong', 'M'),
                onPressed: c.declareWin,
                child: _label('Mahjong!'),
              ),
            WhyNot(
              reason: c.whyNotDiscard,
              child: ToonButton(
                key: const Key('discard'),
                padding: pad,
                color: c.canWinNow ? Toon.card : Toon.yellow,
                tooltip: Desktop.keyTip('Discard', 'Enter'),
                onPressed: c.lifted == null ? null : c.discardLifted,
                child: _label('Discard'),
              ),
            ),
          ]);
        }
      case MjStage.handOver || MjStage.over:
        break;
    }
    Widget tool(String key, IconData icon, String tip, String letter, VoidCallback? onTap) => ToonButton(
      key: Key(key),
      padding: const EdgeInsets.all(9),
      color: Toon.card,
      tooltip: Desktop.keyTip(tip, letter) ?? tip,
      onPressed: onTap,
      child: Icon(icon, size: 22),
    );
    final tools = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ToonButton(
          key: const Key('card'),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          color: Toon.teal,
          tooltip: Desktop.keyTip('The card', 'C'),
          onPressed: onCard,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.view_list_rounded, size: 20),
              const SizedBox(width: 4),
              _label('Card'),
            ],
          ),
        ),
        const SizedBox(width: 6),
        tool(
          'sort',
          Icons.sort_rounded,
          'Sort your rack',
          'S',
          c.stage == MjStage.opening || c.stage == MjStage.over ? null : c.sortRack,
        ),
        const SizedBox(width: 6),
        tool('options', Icons.tune_rounded, 'Options', 'O', onOptions),
      ],
    );
    final acts = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: wide ? Alignment.center : Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, w) in main.indexed) ...[if (i > 0) const SizedBox(width: 7), w],
        ],
      ),
    );
    final clock = c.stage == MjStage.calling && c.callTimed
        ? RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              key: ValueKey('clock${c.callId}'),
              tween: Tween(begin: 1, end: 0),
              duration: c.callTime,
              builder: (context, t, _) => Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: t,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(color: Toon.orange, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            ),
          )
        : const SizedBox(height: 4);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          clock,
          const SizedBox(height: 3),
          if (wide) ...[
            SizedBox(height: 50, child: Center(child: acts)),
            const SizedBox(height: 4),
            Center(
              child: FittedBox(fit: BoxFit.scaleDown, child: tools),
            ),
          ] else
            SizedBox(
              height: 50,
              child: Row(
                children: [
                  tools,
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(alignment: Alignment.centerRight, child: acts),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// --- A hand's end ----------------------------------------------------------------------

Color _money(int n) => n > 0
    ? Toon.green
    : n < 0
    ? Toon.red
    : Toon.muted;

/// Who paid what for a hand: four names, four signed amounts.
class _Paid extends StatelessWidget {
  const _Paid({required this.c, required this.payments});

  final MahjongController c;
  final List<int> payments;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
    children: [
      for (var p = 0; p < 4; p++)
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                MahjongController.signed(payments[p]),
                key: Key('paid $p'),
                style: Toon.text(18, weight: FontWeight.w700, color: _money(payments[p])),
              ),
              Text(
                c.name(p),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
              ),
            ],
          ),
        ),
    ],
  );
}

/// The hand that won, laid down: exposed groups first, then the rest.
class _WinningHand extends StatelessWidget {
  const _WinningHand({required this.result});

  final HandResult result;
  static const tw = 24.0;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in result.exposed)
          Padding(padding: const EdgeInsets.only(right: 5), child: _TileRow(e.tiles, tw)),
        _TileRow(sortTiles(result.concealed), tw),
      ],
    ),
  );
}

/// The line a hand made, as the card prints it, with what it's worth.
class _MadeLine extends StatelessWidget {
  const _MadeLine({required this.result, this.width = 13});

  final HandResult result;
  final double width;

  @override
  Widget build(BuildContext context) {
    final i = result.made!;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MjLineView(groups: groupsOf(i), width: width),
          const SizedBox(width: 8),
          Text('${i.line.value}', style: Toon.text(15, weight: FontWeight.w700)),
          const SizedBox(width: 4),
          XorC(i.line.concealed, size: 16),
        ],
      ),
    );
  }
}

/// Between hands (and before the end card): who made Mahjong with what, or
/// that the wall ran out, and who paid.
class _HandOver extends StatelessWidget {
  const _HandOver({required this.c});

  final MahjongController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final r = g.lastResult!;
    final last = g.isOver;
    final won = r.winner == 0;
    final String title, sub;
    if (r.wallGame) {
      title = 'Wall game';
      sub = 'The wall ran out before anyone made a line. Nobody pays.';
    } else {
      title = won ? 'Mahjong!' : '${c.name(r.winner!)}: Mahjong!';
      final how = r.selfDrawn
          ? 'Self-drawn: everyone pays double.'
          : '${r.from == 0 ? 'You' : c.name(r.from!)} discarded the ${tileName(r.tile!)}, and ${r.from == 0 ? 'pay' : 'pays'} '
                'double.';
      sub =
          '${r.made!.line.section.title}, ${r.value}. $how${r.jokerless ? ' No jokers: doubled again.' : ''}';
    }
    return EndScrim(
      won: won,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: SingleChildScrollView(
            child: ToonBox(
              key: const Key('hand over'),
              color: Toon.paper,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (c.hands > 1) Text(c.handLabel, style: Toon.text(12, color: Toon.muted)),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: Toon.text(24, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  if (!r.wallGame) ...[
                    _WinningHand(result: r),
                    const SizedBox(height: 8),
                    _MadeLine(result: r),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    sub,
                    textAlign: TextAlign.center,
                    style: Toon.text(14, weight: FontWeight.w500),
                  ),
                  const SizedBox(height: 10),
                  _Paid(c: c, payments: r.payments),
                  const SizedBox(height: 12),
                  ToonButton(
                    key: const Key('next hand'),
                    color: Toon.green,
                    tooltip: Desktop.keyTip(last ? 'Results' : 'Next hand', 'N'),
                    onPressed: c.sent && !last ? null : c.nextHand,
                    child: Text(
                      last ? 'Results' : (c.online && c.nextIn > 0 ? 'Next hand · ${c.nextIn}' : 'Next hand'),
                      style: Toon.text(17, weight: FontWeight.w700),
                    ),
                  ),
                  if (c.online && !last) ...[
                    const SizedBox(height: 8),
                    Text(
                      c.sent ? c.waitWords : 'It deals once everyone\'s ready, or when the time is up.',
                      key: const Key('next wait'),
                      textAlign: TextAlign.center,
                      style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The end card's extra: every hand's winner, line and what it cost or
/// earned you.
class _Results extends StatelessWidget {
  const _Results({required this.c});

  final MahjongController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final r in g.results)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 74,
                  child: Text(
                    r.wallGame ? 'Wall game' : c.name(r.winner!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(13, weight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: r.wallGame
                      ? Text(
                          'nobody pays',
                          style: Toon.text(12.5, weight: FontWeight.w500, color: Toon.muted),
                        )
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: _MadeLine(result: r, width: 11),
                        ),
                ),
                const SizedBox(width: 6),
                Text(
                  MahjongController.signed(r.payments[0]),
                  style: Toon.text(14, weight: FontWeight.w700, color: _money(r.payments[0])),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
