import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/mahjong/mahjong.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/account/account.dart';
import '../../../core/account/stake.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/help/game_guide.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/theme/desktop.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import 'mahjong_controller.dart';
import 'mahjong_tiles.dart';

/// Stages of a Mahjong game for the "How to play" sheet.
const mahjongGuide = [
  GuideStage(
    'deal',
    'The deal',
    'Four players, 13 tiles each; East (the dealer) starts with 14 and throws first. Flowers are bonus tiles: '
        'they go face up beside you and you draw again.',
    icon: Icons.grid_view_rounded,
  ),
  GuideStage(
    'turn',
    'Your turn',
    'You draw a tile, then throw one away so you hold 13. Tap a tile to lift it, tap it again (or Throw) to '
        'throw it into the middle. Keep tiles that go together, throw the loners.',
    icon: Icons.touch_app_rounded,
  ),
  GuideStage(
    'call',
    'Calling a throw',
    'When someone throws a tile you need, buttons pop up for a moment: Pung (you have two the same), Kong (you '
        'have three), Chow (a run of three, only from the player on your left) or Mahjong! if it wins. A called '
        'set goes face up and you throw one.',
    icon: Icons.campaign_rounded,
  ),
  GuideStage(
    'win',
    'Mahjong!',
    'Win with four sets and a pair (14 tiles). Sets are pungs (three the same), kongs (four) or chows (runs of '
        'three in one suit). Seven pairs and Thirteen Orphans win too.',
    icon: Icons.emoji_events_rounded,
  ),
  GuideStage(
    'score',
    'Scoring',
    'Special hands earn fan: one suit with honours 3, one suit only 7, all pungs 3, a dragon pung 1, your own wind '
        '1, drawing the winner yourself 1... More fan, many more points. Win off a throw and the thrower pays 3 '
        'times; draw it yourself and everyone pays.',
    icon: Icons.calculate_rounded,
  ),
];

/// Mahjong, Hong Kong style, you and three bots: one hand, or an East
/// round of four.
class MahjongScreen extends StatefulWidget {
  const MahjongScreen({
    super.key,
    required this.difficulty,
    this.hands = 4,
    this.pace = 1,
    this.seed,
    this.stake,
  });

  final Difficulty difficulty;
  final int hands;
  final double pace;
  final int? seed;

  /// The stake taken when you hit Play! (null: a free game).
  final StakeTicket? stake;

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

  late final BotGameSlot? _slot = BotGameSlot.of(context);

  late final MahjongController _c = MahjongController(
    difficulty: widget.difficulty,
    hands: widget.hands,
    pace: widget.pace,
    rng: widget.seed == null ? null : Random(widget.seed),
    you: _account.persona,
    saved: _slot?.take(),
  )..addListener(_settle);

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

  @override
  void dispose() {
    _slot?.stop();
    _c.dispose();
    super.dispose();
  }

  String? _stage() => switch (_c.stage) {
    MjStage.dealing => 'deal',
    MjStage.calling => 'call',
    MjStage.handOver || MjStage.over => _c.game.lastResult?.drawn ?? true ? 'win' : 'score',
    MjStage.playing => 'turn',
  };

  Future<void> _leave() async {
    if (_c.game.isOver || await confirmLeave(context, _ticket)) {
      if (mounted) Navigator.of(context).pop();
    }
  }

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
            builder: (context, _) => Stack(
              children: [
                GameLayout(
                  top: GameTopBar(
                    title: 'Mahjong',
                    subtitle: '${_c.handLabel} · ${widget.difficulty.label}',
                    onLeave: _leave,
                    ticket: _ticket,
                    guide: mahjongGuide,
                    stage: _stage,
                  ),
                  commentary: CommentaryStrip(
                    text: _c.commentary(),
                    yourMove: _c.yourTurn || _c.stage == MjStage.calling,
                  ),
                  table: _Table(c: _c),
                  panelExtra: _Scores(c: _c),
                  controls: GameKeys(
                    keys: _keys(),
                    child: _Actions(c: _c),
                  ),
                ),
                if (_c.stage == MjStage.handOver) Positioned.fill(child: _HandOver(c: _c)),
                if (_c.stage == MjStage.over) Positioned.fill(child: _over()),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// Arrows lift a tile, Enter throws it; M wins, K kongs, P pungs, C chows,
  /// X lets a throw go, N goes on after a hand.
  Map<LogicalKeyboardKey, VoidCallback?> _keys() {
    final c = _c;
    Claim? call(ClaimKind k) => c.calls.where((x) => x.kind == k).firstOrNull;
    VoidCallback? calling(ClaimKind k) => call(k) == null ? null : () => c.call(call(k)!);
    return {
      LogicalKeyboardKey.arrowLeft: c.yourTurn ? () => c.selectBy(-1) : null,
      LogicalKeyboardKey.arrowRight: c.yourTurn ? () => c.selectBy(1) : null,
      LogicalKeyboardKey.enter: c.yourTurn && c.selected != null ? c.discardSelected : null,
      LogicalKeyboardKey.keyM: c.canWinNow ? c.declareWin : calling(ClaimKind.win),
      LogicalKeyboardKey.keyK: c.yourKongs.isNotEmpty
          ? () => c.kong(c.yourKongs.first)
          : calling(ClaimKind.kong),
      LogicalKeyboardKey.keyP: calling(ClaimKind.pung),
      LogicalKeyboardKey.keyC: calling(ClaimKind.chow),
      LogicalKeyboardKey.keyX: c.stage == MjStage.calling ? c.pass : null,
      LogicalKeyboardKey.keyN: c.stage == MjStage.handOver ? c.nextHand : null,
    };
  }

  Widget _over() {
    final g = _c.game;
    final top = g.leaders;
    final won = top.contains(0);
    final you = g.scores[0];
    final pts = '${you > 0 ? '+' : ''}$you point${you.abs() == 1 ? '' : 's'}';
    return GameOverCard(
      face: _c.personas[won ? 0 : top.first],
      title: won ? (top.length == 1 ? 'You won!' : 'A tie at the top!') : '${_c.name(top.first)} won',
      subtitle: widget.hands == 1
          ? 'One hand: you finished on $pts.'
          : 'East round, 4 hands: you finished on $pts.',
      ticket: _ticket,
      won: won,
      recap: _c.recap,
      onAgain: _playAgain,
      onLeave: () => Navigator.of(context).pop(),
    );
  }
}

// --- Where everything goes ---------------------------------------------------------

/// Seats round the table, as you see it: you at the bottom, then on round
/// to the right, across, the left.
enum _Side { bottom, right, top, left }

const _sides = [_Side.bottom, _Side.right, _Side.top, _Side.left];

/// Wind letters (seat winds round the compass).
const _windLetters = ['E', 'S', 'W', 'N'];

/// The table worked out for one size: your hand, your sets, the others'
/// seats, the four rivers of thrown tiles round the compass.
class _Geo {
  _Geo(this.c, this.size, this.wide) {
    final g = c.game;
    final w = size.width, h = size.height;
    // Your hand: one row, or two upright when one would make the tiles
    // too small.
    tiles = c.yourTiles;
    final n = tiles.length;
    final apart = c.drewLast ? 0.4 : 0.0;
    final cap = wide ? min(46.0, h * 0.135) : min(50.0, h * 0.085);
    final one = min((w - 48) / (n + apart), cap);
    split = n;
    hw = one;
    if (!wide && one < 34 && n > 4) {
      final k = _split(tiles, c.drewLast ? n - 1 : n);
      final two = min((w - 48) / (max(k, n - k) + apart), cap);
      if (two > one * 1.15) {
        split = k;
        hw = two;
      }
    }
    final th = tileHeight(hw);
    lift = th * 0.22;
    final rows = split < n ? 2 : 1;
    final handH = rows * th + (rows - 1) * 4 + lift;
    final handW = (split < n ? max(split, n - split + apart) : n + apart) * hw;
    hand = Rect.fromLTWH((w - handW) / 2, h - 16 - handH, handW, handH);

    // Your sets and flowers just above.
    mw = (hw * 0.6).clamp(15.0, 26.0);
    yourSets = Rect.fromLTRB(8, hand.top - 4 - tileHeight(mw), w - 8, hand.top - 4);

    // The others: upright along the top; on its side, round the rivers.
    ow = wide ? 14.0 : ((w - 16) / 3 / 8.6).clamp(13.0, 18.0);
    final setRows = [for (var p = 0; p < 4; p++) _setRows(p, wide ? 150 : (w - 16) / 3 - 6)];
    final top = wide ? 4.0 : 4 + _head + 3 + max(1, setRows.skip(1).reduce(max)) * (tileHeight(ow) + 3);
    final zone = Rect.fromLTRB(8, top + 2, w - 8, yourSets.top - 4);

    // The rivers: six across, two rows kept (more as they grow).
    riverRows = max(2, [for (final r in g.rivers) (r.length / 6).ceil()].reduce(max));
    final across = 6 + 2 * riverRows * 1.44 + 0.5;
    final room = wide ? zone.width - 2 * 110 : zone.width - 28;
    r = min(min(zone.height, room) / across, wide ? 30.0 : 34.0);
    center = zone.center;
    box = Rect.fromCenter(center: center, width: 6 * r, height: 6 * r);
    final reach = 3 * r + 3 + riverRows * tileHeight(r);

    // The others' seats (the face and name card; their sets hang below).
    for (final p in [1, 2, 3]) {
      final double x, y, width;
      if (!wide) {
        width = (w - 16) / 3;
        x = 8 + width * const {3: 0, 2: 1, 1: 2}[p]!;
        y = 4;
      } else if (p == 2) {
        width = max(110.0, center.dx - 3 * r - 14);
        x = 6;
        y = 4;
      } else {
        width = max(104.0, center.dx - reach - 8);
        final block = _head + 3 + setRows[p] * (tileHeight(ow) + 3);
        x = p == 3 ? 4 : w - 4 - width;
        final mid = p == 1
            ? center.dy
            : max(center.dy + r, seats[2]!.top + _head + 3 + setRows[2] * 22 + 8 + block / 2);
        y = (mid - block / 2).clamp(4.0, max(4.0, zone.bottom - block));
      }
      seats[p] = Rect.fromLTWH(x, y, width, _head + 3 + setRows[p] * (tileHeight(ow) + 3));
      heads[p] = Rect.fromCenter(
        center: Offset(x + width / 2, y + _head / 2),
        width: min(width, 130),
        height: _head,
      );
    }
  }

  static const _head = 40.0;

  final MahjongController c;
  final Size size;
  final bool wide;

  late final List<int> tiles;

  /// Your hand: where the second row starts (the length: one row).
  late int split;

  /// Your tiles' width, and how far a lifted one rises.
  late double hw, lift;
  late Rect hand, yourSets;

  /// Tile widths in your sets and in the others'.
  late double mw, ow;

  /// River tile width and rows kept.
  late double r;
  late int riverRows;
  late Offset center;
  late Rect box;
  final seats = <int, Rect>{};
  final heads = <int, Rect>{};

  /// Splits [n] tiles into two rows near the middle, between suits if one
  /// is close.
  static int _split(List<int> tiles, int n) {
    final half = (n / 2).ceil();
    for (final d in [0, 1, -1, 2, -2]) {
      final k = half + d;
      if (k <= 0 || k >= n) continue;
      if (suitOf(tiles[k - 1]) != suitOf(tiles[k])) return k;
    }
    return half;
  }

  /// Rows [p]'s sets and flowers take, [width] wide.
  int _setRows(int p, double width) {
    final tw = p == 0 ? mw : ow;
    var rows = 1;
    var x = 0.0;
    for (final part in setParts(c.game, p, tw)) {
      if (x > 0 && x + part > width) {
        rows++;
        x = 0;
      }
      x += part + 4;
    }
    return rows;
  }

  /// Widths of [p]'s sets, then their flowers, tiles [tw] wide.
  static List<double> setParts(Mahjong g, int p, double tw) => [
    for (final m in g.melds[p])
      (m.tiles.length - (m.claimed == null ? 0 : 1)) * tw + (m.claimed == null ? 0 : tileHeight(tw)),
    if (g.flowers[p].isNotEmpty) g.flowers[p].length * tw,
  ];

  /// Top-left of your [i]th tile (not lifted).
  Offset tileAt(int i) {
    final n = tiles.length;
    final th = tileHeight(hw);
    final drawn = c.drewLast && i == n - 1;
    if (split >= n) {
      final x = (size.width - (n + (c.drewLast ? 0.4 : 0)) * hw) / 2 + i * hw + (drawn ? 0.4 * hw : 0);
      return Offset(x, hand.top + lift);
    }
    final row = i < split ? 0 : 1;
    final inRow = row == 0 ? split : n - split;
    final col = row == 0 ? i : i - split;
    final width = (inRow + (row == 1 && c.drewLast ? 0.4 : 0)) * hw;
    final x = (size.width - width) / 2 + col * hw + (drawn ? 0.4 * hw : 0);
    return Offset(x, hand.top + lift + row * (th + 4));
  }

  /// Where [p]'s [i]th thrown tile lies, and how it's turned.
  (Rect, int) riverTile(int p, int i) {
    final th = tileHeight(r);
    final row = i ~/ 6, col = i % 6;
    switch (_sides[p]) {
      case _Side.bottom:
        // Left to right, rows coming towards you.
        return (Rect.fromLTWH(box.left + col * r, box.bottom + 3 + row * (th - r * 0.12), r, th), 0);
      case _Side.top:
        // Right to left, rows going away.
        return (Rect.fromLTWH(box.right - (col + 1) * r, box.top - 3 - th - row * (th - r * 0.12), r, th), 0);
      case _Side.left:
        // Top to bottom, rows going left; lying turned towards them.
        return (Rect.fromLTWH(box.left - 3 - (row + 1) * (th + 1), box.top + col * r, th, r), 1);
      case _Side.right:
        // Bottom to top, rows going right.
        return (Rect.fromLTWH(box.right + 3 + row * (th + 1), box.bottom - (col + 1) * r, th, r), -1);
    }
  }
}

// --- The table --------------------------------------------------------------------

class _Table extends StatelessWidget {
  const _Table({required this.c});

  final MahjongController c;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      final geo = _Geo(c, size, GameLayout.wide(context));
      final g = c.game;
      final children = <Widget>[const Positioned.fill(child: FeltPanel())];

      // The rivers, far rows first so nearer tiles sit over their edges.
      final river = <(Rect, Widget)>[];
      for (var p = 0; p < 4; p++) {
        final tiles = g.rivers[p];
        for (final (i, t) in tiles.indexed) {
          final (rect, turns) = geo.riverTile(p, i);
          final last = i == tiles.length - 1;
          final offered = last && g.phase == MjPhase.claims && g.discarder == p;
          Widget tile = MjTileView(tile: t, width: geo.r, turns: turns, glow: offered);
          if (last) tile = Pop(key: ValueKey('river$p-${tiles.length}-${c.round}'), child: tile);
          river.add((rect, tile));
        }
      }
      river.sort((a, b) => a.$1.top.compareTo(b.$1.top));
      for (final (rect, tile) in river) {
        children.add(Positioned.fromRect(rect: rect, child: tile));
      }

      children.add(
        Positioned.fromRect(
          rect: geo.box,
          child: _Compass(c: c, r: geo.r),
        ),
      );

      // The others.
      for (final p in [1, 2, 3]) {
        children.add(
          Positioned(
            left: geo.seats[p]!.left,
            top: geo.seats[p]!.top,
            width: geo.seats[p]!.width,
            child: _Seat(c: c, p: p, tileWidth: geo.ow),
          ),
        );
      }

      // Your sets and flowers.
      if (g.melds[0].isNotEmpty || g.flowers[0].isNotEmpty) {
        children.add(
          Positioned.fromRect(
            rect: geo.yourSets,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _Sets(g: g, p: 0, tileWidth: geo.mw),
            ),
          ),
        );
      }

      // Your hand.
      final tiles = geo.tiles;
      for (final (i, t) in tiles.indexed) {
        final at = geo.tileAt(i);
        final up = c.selected == i;
        final waiting = c.stage == MjStage.calling && c.calls.any((x) => _uses(x, g.discard!, t));
        Widget tile = AnimatedSlide(
          duration: const Duration(milliseconds: 120),
          offset: Offset(0, up ? -geo.lift / tileHeight(geo.hw) : 0),
          child: MjTileView(tile: t, width: geo.hw, glow: up || waiting),
        );
        if (c.stage == MjStage.dealing) {
          tile = DealIn(key: ValueKey('deal${c.round}-$i'), delay: i * 45, child: tile);
        }
        children.add(
          Positioned(
            left: at.dx,
            top: at.dy,
            child: GestureDetector(
              key: Key('tile $i'),
              behavior: HitTestBehavior.opaque,
              onTap: c.yourTurn
                  ? () {
                      Haptics.tick();
                      c.tapTile(i);
                    }
                  : null,
              child: tile,
            ).lifts,
          ),
        );
      }

      _bubbles(context, geo, children);
      return Stack(clipBehavior: Clip.none, children: children);
    },
  );

  /// Whether [t] in your hand goes with the throw [d] in call [x].
  static bool _uses(Claim x, int d, int t) => switch (x.kind) {
    ClaimKind.chow => t != d && t >= x.chow! && t <= x.chow! + 2,
    ClaimKind.win => false,
    _ => t == d,
  };

  /// What everyone calls, by their seat, clear of faces, tiles and each
  /// other.
  void _bubbles(BuildContext context, _Geo geo, List<Widget> children) {
    final size = geo.size;
    final hard = <Rect>[
      geo.hand,
      geo.box,
      for (final p in [1, 2, 3]) geo.heads[p]!,
    ];
    for (final p in [0, 1, 2, 3]) {
      final said = c.speech[p];
      if (said == null || c.stage == MjStage.over) continue;
      final seat = p == 0 ? geo.hand : geo.heads[p]!;
      final spot = bubbleSpot(
        text: said,
        context: context,
        seat: seat,
        area: size,
        sides: switch (_sides[p]) {
          _Side.bottom => const [BubbleSide.above],
          _Side.top => const [BubbleSide.below, BubbleSide.right, BubbleSide.left],
          _Side.left => const [BubbleSide.right, BubbleSide.below, BubbleSide.above],
          _Side.right => const [BubbleSide.left, BubbleSide.below, BubbleSide.above],
        },
        hard: hard,
        gap: 4,
        always: true,
      );
      if (spot == null) continue;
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

/// The middle: the seat winds round the edge (the turn lit), the tiles
/// left in the wall, or the throw on offer, big.
class _Compass extends StatelessWidget {
  const _Compass({required this.c, required this.r});

  final MahjongController c;
  final double r;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final offer = g.phase == MjPhase.claims ? g.discard : null;
    final dot = (r * 1.05).clamp(16.0, 28.0);
    Widget wind(int p) => WindBadge(
      wind: g.seatWind(p),
      size: dot,
      lit: g.turn == p && g.phase == MjPhase.turn && c.stage == MjStage.playing,
    );

    return Container(
      margin: EdgeInsets.all(r * 0.12),
      decoration: Toon.box(MjColors.jadeDark, radius: r * 0.7, shadow: 3),
      child: Stack(
        children: [
          Align(alignment: const Alignment(0, 0.9), child: wind(0)),
          Align(alignment: const Alignment(0.9, 0), child: wind(1)),
          Align(alignment: const Alignment(0, -0.9), child: wind(2)),
          Align(alignment: const Alignment(-0.9, 0), child: wind(3)),
          Center(
            child: offer != null
                ? Pop(
                    key: ValueKey('offer${g.moves.length}'),
                    child: MjTileView(tile: offer, width: r * 1.6, glow: c.stage == MjStage.calling),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${g.live}',
                        key: const Key('wall'),
                        style: Toon.text(r * 0.95, weight: FontWeight.w700, color: MjColors.ivory),
                      ),
                      Text(
                        'left',
                        style: Toon.text(max(10, r * 0.42), color: MjColors.ivory.withValues(alpha: 0.8)),
                      ),
                    ],
                  ),
          ),
        ],
      ),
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

/// Another player: face with their seat wind, name and points, their sets.
class _Seat extends StatelessWidget {
  const _Seat({required this.c, required this.p, required this.tileWidth});

  final MahjongController c;
  final int p;
  final double tileWidth;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final now = g.turn == p && g.phase == MjPhase.turn && c.stage == MjStage.playing;
    final s = g.scores[p];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: _Geo._head,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  FaceRing(c.personas[p], size: 28, color: now ? Toon.yellow : null),
                  Positioned(right: -6, bottom: -4, child: WindBadge(wind: g.seatWind(p), size: 17)),
                ],
              ),
              const SizedBox(width: 7),
              Flexible(
                child: NamePlate(
                  c.personas[p].name,
                  key: Key('seat $p'),
                  line: '${s > 0 ? '+' : ''}$s pts',
                  maxWidth: 84,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        _Sets(g: g, p: p, tileWidth: tileWidth, wrap: true),
      ],
    );
  }
}

/// [p]'s sets face up (the called tile turned; a kong of their own with
/// its ends face down), then their flowers.
class _Sets extends StatelessWidget {
  const _Sets({required this.g, required this.p, required this.tileWidth, this.wrap = false});

  final Mahjong g;
  final int p;
  final double tileWidth;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final parts = <Widget>[
      for (final m in g.melds[p])
        Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: _meld(m)),
      if (g.flowers[p].isNotEmpty)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [for (final f in g.flowers[p]) MjTileView(tile: f, width: tileWidth)],
        ),
    ];
    if (wrap) return Wrap(spacing: 4, runSpacing: 3, alignment: WrapAlignment.center, children: parts);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final w in parts) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: w),
      ],
    );
  }

  List<Widget> _meld(Meld m) {
    final tiles = [...m.tiles];
    final out = <Widget>[];
    var turned = m.claimed;
    for (final (i, t) in tiles.indexed) {
      if (turned == t) {
        turned = null;
        out.add(MjTileView(tile: t, width: tileWidth, turns: 1));
        continue;
      }
      final down = m.kind == MeldKind.kong && m.concealed && (i == 0 || i == 3);
      out.add(MjTileView(tile: t, width: tileWidth, faceUp: !down));
    }
    return out;
  }
}

// --- Buttons ---------------------------------------------------------------------

class _Actions extends StatelessWidget {
  const _Actions({required this.c});

  final MahjongController c;

  @override
  Widget build(BuildContext context) {
    final children = switch (c.stage) {
      MjStage.calling => _calling(),
      MjStage.playing when c.yourTurn => _turn(),
      _ => _waits(),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: SizedBox(
        height: 62,
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: children),
      ),
    );
  }

  static Widget _button(
    String key,
    String label,
    Color color,
    VoidCallback? onPressed, {
    Widget? child,
    String? tip,
  }) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: ToonButton(
        key: Key(key),
        color: color,
        tooltip: tip,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        onPressed: onPressed,
        child: child ?? FittedBox(child: Text(label, maxLines: 1)),
      ),
    ),
  );

  List<Widget> _calling() => [
    // The clock: the throw goes by when it runs out.
    TweenAnimationBuilder<double>(
      key: ValueKey('clock${c.callId}'),
      tween: Tween(begin: 1, end: 0),
      duration: c.callTime,
      builder: (context, t, _) => Container(
        height: 6,
        margin: const EdgeInsets.only(bottom: 6),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: Toon.grey, borderRadius: BorderRadius.circular(3)),
        child: FractionallySizedBox(
          widthFactor: t,
          child: Container(
            decoration: BoxDecoration(
              color: t > 0.3 ? Toon.green : Toon.red,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    ),
    Row(
      children: [
        for (final x in c.calls)
          switch (x.kind) {
            ClaimKind.win => _button(
              'claim win',
              'Mahjong!',
              Toon.green,
              () => c.call(x),
              tip: Desktop.keyTip('Win', 'M'),
            ),
            ClaimKind.kong => _button(
              'claim kong',
              'Kong',
              Toon.orange,
              () => c.call(x),
              tip: Desktop.keyTip(null, 'K'),
            ),
            ClaimKind.pung => _button(
              'claim pung',
              'Pung',
              Toon.orange,
              () => c.call(x),
              tip: Desktop.keyTip(null, 'P'),
            ),
            ClaimKind.chow => _button(
              'claim chow ${x.chow}',
              'Chow',
              Toon.blue,
              () => c.call(x),
              tip: Desktop.keyTip('Chow', 'C'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [for (var t = x.chow!; t < x.chow! + 3; t++) MjTileView(tile: t, width: 13)],
              ),
            ),
          },
        _button('pass', 'Pass', Toon.card, c.pass, tip: Desktop.keyTip(null, 'X')),
      ],
    ),
  ];

  List<Widget> _turn() => [
    Row(
      children: [
        if (c.canWinNow)
          _button('tsumo', 'Mahjong!', Toon.green, c.declareWin, tip: Desktop.keyTip('Win', 'M')),
        for (final t in c.yourKongs.take(2))
          _button(
            'kong $t',
            'Kong',
            Toon.orange,
            () => c.kong(t),
            tip: Desktop.keyTip('Kong', 'K'),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Kong ', style: Toon.text(15, weight: FontWeight.w700)),
                MjTileView(tile: t, width: 14),
              ],
            ),
          ),
        _button(
          'discard',
          c.selected == null ? 'Pick a tile' : 'Throw',
          Toon.yellow,
          c.selected == null ? null : c.discardSelected,
          tip: Desktop.keyTip('Throw', 'Enter'),
        ),
      ],
    ),
  ];

  /// Waiting: when you're one tile off, the tiles that would win.
  List<Widget> _waits() {
    final waits = c.stage == MjStage.playing ? c.yourWaits : const <int>[];
    if (waits.isEmpty) return const [];
    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('Ready! Waiting on ', style: Toon.text(14, weight: FontWeight.w700)),
          for (final t in waits.take(6))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: MjTileView(tile: t, width: 20),
            ),
        ],
      ),
    ];
  }
}

/// On its side: everyone's points in the panel.
class _Scores extends StatelessWidget {
  const _Scores({required this.c});

  final MahjongController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ToonBox(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        shadow: 3,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in [0, 1, 2, 3])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Face(c.personas[p], size: 22),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c.name(p),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Toon.text(13, weight: p == 0 ? FontWeight.w700 : FontWeight.w600),
                      ),
                    ),
                    Text(
                      windName(g.seatWind(p)),
                      style: Toon.text(12, color: g.seatWind(p) == 0 ? MjColors.red : Toon.muted),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${g.scores[p] > 0 ? '+' : ''}${g.scores[p]}',
                        textAlign: TextAlign.right,
                        style: Toon.text(14, weight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// --- After a hand -----------------------------------------------------------------

/// Who won the hand, with what, the fan it scored and who paid.
class _HandOver extends StatelessWidget {
  const _HandOver({required this.c});

  final MahjongController c;

  @override
  Widget build(BuildContext context) {
    final g = c.game;
    final r = g.lastResult!;
    final winner = r.winner;
    final title = r.drawn
        ? 'A draw'
        : winner == 0
        ? 'Mahjong! You win'
        : '${c.name(winner!)} wins';
    final how = r.drawn
        ? 'The wall ran out with nobody done. Nobody pays.'
        : r.selfDrawn
        ? '${winner == 0 ? 'You' : c.name(winner!)} drew the winning tile: everyone pays.'
        : 'On ${r.from == 0 ? 'your' : '${c.name(r.from!)}\'s'} throw: ${r.from == 0 ? 'you pay' : 'they pay'} 3 times.';
    return ColoredBox(
      color: Toon.ink.withValues(alpha: 0.5),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Pop(
              child: ToonBox(
                color: Toon.paper,
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (winner != null) ...[
                          FaceRing(c.personas[winner], size: 40, color: Toon.yellow),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: Toon.text(22, weight: FontWeight.w700)),
                              Text(how, style: Toon.text(13, weight: FontWeight.w500)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (winner != null) ...[
                      const SizedBox(height: 10),
                      _WinningHand(r: r),
                      const SizedBox(height: 10),
                      // The fan it scored, each a chip, then the total.
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final f in r.fans)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: Toon.box(
                                f.fan > 0 ? Toon.yellow : Toon.card,
                                radius: 10,
                                shadow: 2,
                              ),
                              child: Text(
                                f.fan == 0 ? f.name : '${f.name} ${f.fan}',
                                style: Toon.text(13, color: Toon.inkLight),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${r.fan} fan${r.fan >= limitFan ? ' (the limit)' : ''} = '
                        '${r.points} point${r.points == 1 ? '' : 's'}',
                        key: const Key('hand points'),
                        style: Toon.text(16, weight: FontWeight.w700),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var p = 0; p < 4; p++)
                          _Paid(c: c, p: p, change: r.payments.isEmpty ? 0 : r.payments[p]),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ToonButton(
                      key: const Key('next hand'),
                      color: Toon.green,
                      onPressed: c.nextHand,
                      tooltip: Desktop.keyTip(null, 'N'),
                      child: Text(g.isOver ? 'See results' : 'Next hand'),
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

/// The hand that won: the tiles held (the winning tile apart), then the
/// sets laid down.
class _WinningHand extends StatelessWidget {
  const _WinningHand({required this.r});

  final HandResult r;

  @override
  Widget build(BuildContext context) {
    final held = [...r.concealed]..remove(r.tile);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final t in sortTiles(held)) MjTileView(tile: t, width: 26),
          const SizedBox(width: 5),
          MjTileView(tile: r.tile, width: 26, glow: true),
          for (final m in r.melds) ...[
            const SizedBox(width: 6),
            for (final t in m.tiles) MjTileView(tile: t, width: 22),
          ],
        ],
      ),
    );
  }
}

/// One seat's face and what the hand paid them.
class _Paid extends StatelessWidget {
  const _Paid({required this.c, required this.p, required this.change});

  final MahjongController c;
  final int p;
  final int change;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(3, 3, 8, 3),
    decoration: Toon.box(Toon.card, radius: 14, shadow: 2),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Face(c.personas[p], size: 22),
        const SizedBox(width: 4),
        Text(
          change == 0 ? '0' : '${change > 0 ? '+' : ''}$change',
          style: Toon.text(
            14,
            weight: FontWeight.w700,
            color: change > 0 ? MjColors.green : (change < 0 ? MjColors.red : null),
          ),
        ),
      ],
    ),
  );
}
