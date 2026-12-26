import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/store/cosmetics.dart';
import '../../../core/theme/toon.dart';

/// Chip values and their colours, biggest first (casino style: yellow
/// thousands, purple five hundreds, black hundreds, green 25s, red 5s,
/// white ones).
const chipValues = <(int, Color)>[
  (1000, Toon.yellow),
  (500, Toon.purple),
  (100, Toon.inkLight),
  (25, Toon.green),
  (5, Toon.red),
  (1, Toon.cardFace),
];

/// [amount] as chips, biggest first, at most [cap] of them (the biggest).
List<Color> chipsFor(int amount, {int cap = 15}) {
  final out = <Color>[];
  var left = amount;
  for (final (value, color) in chipValues) {
    while (left >= value && out.length < cap) {
      out.add(color);
      left -= value;
    }
  }
  return out;
}

/// Stacks of round chips seen from a little above, with the amount in a
/// pill beside them. Up to [stacks] stacks of [perStack] chips.
///
/// [centered]: the pile alone is the widget's size, so whatever centres it
/// (a betting circle painted on the felt) centres the chips; the amount
/// hangs off to the right, outside the box.
class ChipPile extends StatelessWidget {
  const ChipPile({
    super.key,
    required this.amount,
    this.label = '',
    this.stacks = 1,
    this.perStack = 6,
    this.centered = false,
  });

  final int amount;
  final String label;
  final int stacks;
  final int perStack;
  final bool centered;

  /// The chips of [amount], stack by stack: filled evenly, the biggest at
  /// the bottom of each.
  static List<List<Color>> _piles(int amount, int stacks, int perStack) {
    final colors = chipsFor(amount, cap: stacks * perStack);
    final n = max(1, min(stacks, (colors.length / 3).ceil()));
    return [
      for (var s = 0; s < n; s++) [for (var i = s; i < colors.length; i += n) colors[i]],
    ];
  }

  static Size _pileSize(List<List<Color>> piles) => Size(
    chipWidth + (piles.length - 1) * chipWidth * 0.78,
    chipWidth * 0.5 + _thick * piles.map((p) => p.length).reduce(max) + 2,
  );

  /// Where the [i]th chip of stack [s] has its face, in a pile [size] big.
  static Offset _chipAt(Size size, int s, int i) => Offset(
    s * chipWidth * 0.78 + chipWidth / 2,
    // Back stacks a touch higher, so the front ones overlap them.
    size.height - chipWidth * 0.25 - 1 - (s.isOdd ? 2 : 0) - i * _thick,
  );

  static const chipWidth = 22.0;
  static const _thick = 3.6;

  @override
  Widget build(BuildContext context) {
    final piles = _piles(amount, stacks, perStack);
    final size = _pileSize(piles);
    final width = size.width;
    final pile = RepaintBoundary(
      child: CustomPaint(size: size, painter: _ChipsPainter(piles)),
    );
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Toon.inkLight.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text('$label${chips(amount)}', maxLines: 1, style: Toon.text(13, color: Colors.white)),
    );
    if (centered) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          pile,
          Positioned(
            left: width + 3,
            top: 0,
            bottom: 0,
            child: Center(widthFactor: 1, child: pill),
          ),
        ],
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [pile, const SizedBox(width: 3), pill]);
  }
}

/// One chip seen from a little above, its top face centred at [c]: [w]
/// wide, [t] thick (the poker table's size by default; Tabletop's chip bank
/// draws them bigger).
void paintChip(
  Canvas canvas,
  Offset c,
  Color color, {
  bool top = true,
  double w = ChipPile.chipWidth,
  double t = ChipPile._thick,
  ChipStyle? style,
}) => _ChipsPainter._chip(canvas, c, color, top: top, w: w, t: t, style: style);

class _ChipsPainter extends CustomPainter {
  _ChipsPainter(this.piles);

  final List<List<Color>> piles;
  final style = ChipStyle.chosen;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (s, pile) in piles.indexed) {
      for (final (i, color) in pile.indexed) {
        _chip(canvas, ChipPile._chipAt(size, s, i), color, top: i == pile.length - 1, style: style);
      }
    }
  }

  /// One chip whose top face is centred at [c], [w] wide and [t] thick.
  /// Stamped with [style] (null: your chips).
  static void _chip(
    Canvas canvas,
    Offset c,
    Color color, {
    required bool top,
    double w = ChipPile.chipWidth,
    double t = ChipPile._thick,
    ChipStyle? style,
  }) {
    final look = style ?? ChipStyle.chosen;
    final e = w * 0.5;
    final face = Rect.fromCenter(center: c, width: w, height: e);
    final ink = Paint()
      ..color = Toon.inkLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final light = color.computeLuminance() > 0.6;
    final stripe = look.ink(color);
    // The edge: a band below the face, darker.
    final side = Path()
      ..moveTo(face.left, c.dy)
      ..arcTo(face.shift(Offset(0, t)), pi, -pi, false)
      ..lineTo(face.right, c.dy)
      ..arcTo(face, 0, pi, false)
      ..close();
    canvas.drawPath(side, Paint()..color = Color.lerp(color, Colors.black, light ? 0.18 : 0.3)!);
    // Edge stripes, the casino way.
    final stripes = Paint()..color = stripe;
    final (n, wide) = look.edge;
    for (var k = 0; k < n; k++) {
      final a = 0.35 + k * 2.4 / (n - 1);
      final x = c.dx - cos(a) * w / 2 * 0.98;
      final y = c.dy + sin(a) * e / 2;
      canvas.drawRect(Rect.fromLTWH(x - w * wide / 2, y + 0.4, w * wide, t - 0.8), stripes);
    }
    canvas.drawPath(side, ink);
    // The face.
    canvas.drawOval(face, Paint()..color = color);
    if (top && look != ChipStyle.classic) {
      look.paintFace(canvas, c, w, color);
    } else if (top) {
      // Rim dashes and an inlay ring.
      for (var k = 0; k < 6; k++) {
        final a = k * pi / 3 + 0.3;
        final p = c + Offset(cos(a) * w * 0.4, sin(a) * e * 0.4);
        canvas.drawOval(Rect.fromCenter(center: p, width: w * 0.145, height: w * 0.082), stripes);
      }
      canvas.drawOval(
        face.deflate(w * 0.2),
        Paint()
          ..color = Colors.white.withValues(alpha: light ? 0.0 : 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      // A shine.
      canvas.drawArc(
        face.deflate(2),
        pi * 1.1,
        pi * 0.5,
        false,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
    canvas.drawOval(face, ink);
  }

  @override
  bool shouldRepaint(_ChipsPainter old) =>
      old.style != style ||
      old.piles.length != piles.length ||
      Iterable<int>.generate(piles.length).any((i) => !listEquals(old.piles[i], piles[i]));
}

/// A pile of chips on the table that others melt into: when [amount] goes
/// up, the new chips lift off one after another from where they were (the
/// piles in [from], or [pushedFrom]), arc over and land in their own places
/// in the bigger pile, changing colour on the way where small chips become
/// a big one, while the amount counts up. The last frame is the pile
/// exactly as it then lies still.
///
/// Fills its Stack; [at] is the pile's (and its amount's) centre.
class ChipMeld extends StatefulWidget {
  const ChipMeld({
    super.key,
    required this.at,
    required this.amount,
    this.label = '',
    this.stacks = 1,
    this.perStack = 6,
    this.from = const [],
    this.pushedFrom,
    this.fromLabel = '',
    this.fromStacks = 1,
    this.fromPerStack = 6,
    this.leaveTo,
    this.ms = 560,
  });

  final Offset at;
  final int amount;
  final String label;
  final int stacks, perStack;

  /// The piles the new chips come from, shown until they leave.
  final List<({Offset at, int amount})> from;

  /// They come from here instead (a player's stack: no pile to see).
  final Offset? pushedFrom;

  /// How the first pile in [from] was drawn ("Pot 160", three stacks); any
  /// others are plain bets.
  final String fromLabel;
  final int fromStacks, fromPerStack;

  /// Once together, the chips go on here and are gone (a winner's stack).
  final Offset? leaveTo;
  final int ms;

  @override
  State<ChipMeld> createState() => _ChipMeldState();
}

class _ChipMeldState extends State<ChipMeld> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this);
  _Meld? _meld;

  @override
  void initState() {
    super.initState();
    _a.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_meld == null) _start(0);
  }

  @override
  void didUpdateWidget(ChipMeld old) {
    super.didUpdateWidget(old);
    if (widget.amount > old.amount && widget.at == old.at) {
      _start(old.amount);
    } else if (widget.amount != old.amount || widget.at != old.at) {
      _a.value = 1;
    }
  }

  void _start(int before) {
    final added = widget.amount - before;
    final pushed = widget.pushedFrom;
    if (added <= 0 || (widget.from.isEmpty && pushed == null)) {
      _a.value = 1;
      return;
    }
    _meld = _Meld(
      at: widget.at,
      before: before,
      after: widget.amount,
      label: widget.label,
      stacks: widget.stacks,
      perStack: widget.perStack,
      from: pushed != null ? [(at: pushed, amount: added)] : widget.from,
      pushed: pushed != null,
      fromLabel: widget.fromLabel,
      fromStacks: widget.fromStacks,
      fromPerStack: widget.fromPerStack,
      leaveTo: widget.leaveTo,
      scaler: MediaQuery.textScalerOf(context),
    );
    _a
      ..duration = Motion.of(Duration(milliseconds: widget.ms))
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meld = _meld;
    final done = _a.isCompleted || meld == null;
    return Positioned.fill(
      child: IgnorePointer(
        child: !done
            ? RepaintBoundary(child: CustomPaint(painter: _MeldPainter(meld, _a)))
            : widget.leaveTo != null
            ? const SizedBox.shrink()
            : Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: widget.at.dx,
                    top: widget.at.dy,
                    child: FractionalTranslation(
                      translation: const Offset(-0.5, -0.5),
                      child: ChipPile(
                        amount: widget.amount,
                        label: widget.label,
                        stacks: widget.stacks,
                        perStack: widget.perStack,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A pile as [ChipPile] draws it, centred on a spot: its chips' places and
/// its amount's.
class _Laid {
  _Laid(Offset at, int amount, String label, int stacks, int perStack, TextScaler scaler) {
    final piles = ChipPile._piles(max(0, amount), stacks, perStack);
    final size = ChipPile._pileSize(piles);
    final pill = _pillSize('$label${chips(amount)}', scaler);
    final left = at.dx - (size.width + 3 + pill.width) / 2;
    final corner = Offset(left, at.dy - size.height / 2);
    chipsAt = [
      for (final (s, pile) in piles.indexed)
        for (final (i, color) in pile.indexed)
          (at: corner + ChipPile._chipAt(size, s, i), color: color, stack: s, up: i),
    ];
    pillLeft = left + size.width + 3;
  }

  late final List<({Offset at, Color color, int stack, int up})> chipsAt;
  late final double pillLeft;

  static TextPainter _text(String text, TextScaler scaler) => TextPainter(
    text: TextSpan(
      text: text,
      style: Toon.text(13, color: Colors.white),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();

  static Size _pillSize(String text, TextScaler scaler) {
    final p = _text(text, scaler);
    final size = Size(p.width + 14, p.height + 4);
    p.dispose();
    return size;
  }

  static void pill(Canvas canvas, Offset leftMiddle, String text, TextScaler scaler, double alpha) {
    if (alpha <= 0) return;
    final p = _text(text, scaler);
    final r = Rect.fromLTWH(leftMiddle.dx, leftMiddle.dy - p.height / 2 - 2, p.width + 14, p.height + 4);
    if (alpha < 1) canvas.saveLayer(r.inflate(2), Paint()..color = Colors.white.withValues(alpha: alpha));
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(10)),
      Paint()..color = Toon.inkLight.withValues(alpha: 0.8),
    );
    p.paint(canvas, Offset(r.left + 7, r.top + 2));
    if (alpha < 1) canvas.restore();
    p.dispose();
  }
}

/// One chip on its way: from where, to its place in the new pile, and when
/// (0..1 of the meld).
class _Mover {
  _Mover(this.from, this.color, this.to, this.toColor, this.start, this.end, {this.fresh = false});

  final Offset from, to;
  final Color color, toColor;
  final double start, end;

  /// New to the pile: it arcs over (the ones already there just make room).
  final bool fresh;
}

class _Meld {
  _Meld({
    required this.at,
    required this.before,
    required this.after,
    required this.label,
    required int stacks,
    required int perStack,
    required this.from,
    required this.pushed,
    required this.fromLabel,
    required int fromStacks,
    required int fromPerStack,
    required this.leaveTo,
    required this.scaler,
  }) : oldPile = _Laid(at, before, label, stacks, perStack, scaler),
       newPile = _Laid(at, after, label, stacks, perStack, scaler),
       sources = [
         for (final (k, f) in from.indexed)
           k == 0
               ? _Laid(f.at, f.amount, fromLabel, fromStacks, fromPerStack, scaler)
               : _Laid(f.at, f.amount, '', 1, 6, scaler),
       ] {
    // The new pile's places, the lowest first: that's how it's built.
    final free = [...newPile.chipsAt]..sort((a, b) => a.up != b.up ? a.up - b.up : a.stack - b.stack);
    final all = [...free];
    for (final c in before > 0 ? oldPile.chipsAt : const <({Offset at, Color color, int stack, int up})>[]) {
      // What's there makes room: each to the nearest place still free.
      final pool = free.isEmpty ? all : free;
      final to = pool.reduce((a, b) => (a.at - c.at).distance <= (b.at - c.at).distance ? a : b);
      free.remove(to);
      movers.add(_Mover(c.at, c.color, to.at, to.color, 0.35, 0.95));
    }
    // The newcomers leave from the top of each pile, the piles together.
    final leaving = <({Offset at, Color color, int stack, int up})>[
      for (final s in sources) ...s.chipsAt.reversed,
    ];
    final order = [
      for (final (k, s) in sources.indexed)
        for (var i = 0; i < s.chipsAt.length; i++) (pile: k, turn: i / max(1, s.chipsAt.length)),
    ];
    final indexed = [for (var i = 0; i < leaving.length; i++) (chip: leaving[i], turn: order[i].turn)]
      ..sort((a, b) => a.turn.compareTo(b.turn));
    // More places than chips (a big one changed for small): some of them
    // bring another along.
    final n = max(indexed.length, free.length);
    for (var i = 0; i < n && indexed.isNotEmpty; i++) {
      final c = indexed[i % indexed.length];
      final to = i < free.length ? free[i] : all[all.length - 1 - (i - free.length) % all.length];
      final start = 0.5 * c.turn;
      movers.add(_Mover(c.chip.at, c.chip.color, to.at, to.color, start, start + 0.5, fresh: true));
    }
  }

  final Offset at;
  final int before, after;
  final String label, fromLabel;
  final List<({Offset at, int amount})> from;
  final bool pushed;
  final Offset? leaveTo;
  final TextScaler scaler;
  final _Laid oldPile, newPile;
  final List<_Laid> sources;
  final movers = <_Mover>[];
}

class _MeldPainter extends CustomPainter {
  _MeldPainter(this.m, this.t) : super(repaint: t);

  final _Meld m;
  final Animation<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    // With somewhere to go on to: together by 60%, off again from 72%.
    final on = m.leaveTo != null;
    final v = on ? (t.value / 0.6).clamp(0.0, 1.0) : t.value;
    final off = on ? ((t.value - 0.72) / 0.28).clamp(0.0, 1.0) : 0.0;

    final resting = <(double, Offset, Color)>[];
    final flying = <(double, Offset, Color, double)>[];
    for (final c in m.movers) {
      final u = ((v - c.start) / (c.end - c.start)).clamp(0.0, 1.0);
      final e = c.fresh ? Curves.easeInOutCubic.transform(u) : Curves.easeInOut.transform(u);
      var p = Offset.lerp(c.from, c.to, e)!;
      final color = Color.lerp(c.color, c.toColor, ((e - 0.6) / 0.4).clamp(0.0, 1.0))!;
      if (c.fresh && u > 0 && u < 1) {
        final far = (c.to - c.from).distance;
        p -= Offset(0, sin(e * pi) * (8 + far * 0.09));
        // Out of a player's stack: not there until it's on its way.
        flying.add((u, p, color, m.pushed ? min(1, u * 4) : 1));
      } else if (!(m.pushed && c.fresh && u == 0)) {
        // Landed: a last little settle onto the pile.
        final since = c.fresh ? ((v - c.end) / 0.1).clamp(0.0, 1.0) : 1.0;
        if (u == 1 && since < 1) p -= Offset(0, sin(since * pi) * 1.6);
        resting.add((c.from == p ? c.from.dy : p.dy, p, color));
      }
    }
    // Piles from the bottom up (each stack's lower chips first).
    resting.sort((a, b) => b.$1.compareTo(a.$1));

    void chip(Offset p, Color color, double alpha) {
      if (off > 0) {
        // Off to the winner, the top ones first, smaller as they go.
        final k = Curves.easeInCubic.transform(off);
        p = Offset.lerp(p, m.leaveTo!, k)!;
        final w = ChipPile.chipWidth * (1 - 0.5 * k);
        paintChip(
          canvas,
          p,
          color.withValues(alpha: 1 - Curves.easeInQuint.transform(off)),
          w: w,
          t: ChipPile._thick * (1 - 0.5 * k),
        );
        return;
      }
      if (alpha < 1) {
        final w = ChipPile.chipWidth * (0.6 + 0.4 * alpha);
        paintChip(canvas, p, color, w: w);
      } else {
        paintChip(canvas, p, color);
      }
    }

    if (off < 1) {
      for (final (_, p, color) in resting) {
        chip(p, color, 1);
      }
      flying.sort((a, b) => b.$2.dy.compareTo(a.$2.dy));
      for (final (_, p, color, alpha) in flying) {
        chip(p, color, alpha);
      }
    }

    // The amounts: the old piles' fade as their chips leave, the new one
    // counts up as they land.
    if (!m.pushed) {
      for (final (k, s) in m.sources.indexed) {
        final f = m.from[k];
        _Laid.pill(
          canvas,
          Offset(s.pillLeft, f.at.dy),
          '${k == 0 ? m.fromLabel : ''}${chips(f.amount)}',
          m.scaler,
          1 - (v / 0.3).clamp(0.0, 1.0),
        );
      }
    }
    final count = Curves.easeOut.transform(((v - 0.4) / 0.55).clamp(0.0, 1.0));
    final amount = (m.before + (m.after - m.before) * count).round();
    final left = m.before > 0
        ? m.oldPile.pillLeft + (m.newPile.pillLeft - m.oldPile.pillLeft) * Curves.easeInOut.transform(v)
        : m.newPile.pillLeft;
    final alpha = (m.before > 0 ? 1.0 : ((v - 0.3) / 0.25).clamp(0.0, 1.0)) * (1 - (off * 2).clamp(0.0, 1.0));
    _Laid.pill(canvas, Offset(left, m.at.dy), '${m.label}${chips(amount)}', m.scaler, alpha);
  }

  @override
  bool shouldRepaint(_MeldPainter old) => old.m != m;
}
