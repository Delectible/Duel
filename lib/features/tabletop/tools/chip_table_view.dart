import 'dart:math';

import 'package:duel_engine/chip_table/chip_table.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/online/screen_kind.dart';
import '../../../core/table/table_bits.dart';
import '../../../core/store/cosmetics.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import '../../../games/poker/ui/chips.dart';
import '../scorer/presets.dart';

/// A chip colour's paint.
Color chipColor(String name) => switch (name) {
  'white' => Toon.cardFace,
  'red' => Toon.red,
  'blue' => Toon.blue,
  'green' => Toon.green,
  'black' => const Color(0xFF34364A),
  'purple' => Toon.purple,
  'yellow' => Toon.yellow,
  'orange' => Toon.orange,
  'pink' => const Color(0xFFFF7EB6),
  'grey' => const Color(0xFF9AA0A6),
  _ => Toon.cardFace,
};

/// 1,250 (amounts in full).
String chipAmount(int v) =>
    '${v < 0 ? '−' : ''}${'${v.abs()}'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')}';

/// 5, 25, 1K, 2.5K (what's printed on a chip).
String chipLabel(int v) {
  if (v < 1000) return '$v';
  if (v % 1000 == 0) return '${v ~/ 1000}K';
  return '${(v / 1000).toStringAsFixed(1)}K';
}

/// What can be dragged around the table: chips of one value from a seat,
/// a seat's bet, or the pot.
class ChipDrag {
  const ChipDrag.chip(this.seat, this.value) : kind = 'chip';
  const ChipDrag.bet(this.seat) : kind = 'bet', value = 0;
  const ChipDrag.pot() : kind = 'pot', seat = null, value = 0;

  final String kind;
  final String? seat;
  final int value;
}

// --- Painting -----------------------------------------------------------------

/// Columns of chips side by side (one colour each, biggest first), as bets
/// and the pot sit on the felt.
class ChipPilePainter extends CustomPainter {
  ChipPilePainter(this.columns, {this.chipWidth = 26});

  final List<(Color, int)> columns;
  final double chipWidth;
  final style = ChipStyle.chosen;

  double get thick => chipWidth * 0.17;

  static Size sizeFor(List<(Color, int)> columns, double w) {
    final n = max(1, columns.length);
    final tallest = columns.fold(1, (a, c) => max(a, c.$2));
    return Size(w + (n - 1) * w * 0.8, w * 0.5 + w * 0.17 * tallest + 4);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = chipWidth;
    for (final (i, (color, count)) in columns.indexed) {
      final x = w / 2 + i * w * 0.8;
      final base = size.height - w * 0.25 - 1 - (i.isOdd ? 2 : 0);
      for (var k = 0; k < count; k++) {
        paintChip(canvas, Offset(x, base - k * thick), color, top: k == count - 1, w: w, t: thick);
      }
    }
  }

  // Compared as values, not as text: a release build drops Color's
  // toString, so every pile would read the same and a recoloured chip
  // wouldn't repaint.
  @override
  bool shouldRepaint(ChipPilePainter old) =>
      !listEquals(old.columns, columns) || old.chipWidth != chipWidth || old.style != style;
}

/// [amount] as up to [maxColumns] columns of chips, at most [perColumn]
/// high.
List<(Color, int)> pileFor(int amount, List<ChipKind> kinds, {int maxColumns = 4, int perColumn = 8}) {
  final (parts, left) = breakDown(amount, kinds);
  final out = [
    for (final (k, n) in parts)
      if (n > 0) (chipColor(k.color), min(perColumn, n)),
  ];
  if (out.isEmpty && left > 0 && kinds.isNotEmpty) {
    out.add((chipColor(kinds.first.color), 1));
  }
  return out.take(maxColumns).toList();
}

/// A pile of chips for [amount] with the amount under it.
class ChipPileView extends StatelessWidget {
  const ChipPileView({
    super.key,
    required this.amount,
    required this.kinds,
    this.chipWidth = 26,
    this.maxColumns = 4,
    this.perColumn = 8,
    this.label,
  });

  final int amount;
  final List<ChipKind> kinds;
  final double chipWidth;
  final int maxColumns, perColumn;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final cols = pileFor(amount, kinds, maxColumns: maxColumns, perColumn: perColumn);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            size: ChipPilePainter.sizeFor(cols, chipWidth),
            painter: ChipPilePainter(cols, chipWidth: chipWidth),
          ),
        ),
        const SizedBox(height: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(
            color: Toon.inkLight.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '${label ?? ''}${chipAmount(amount)}',
            maxLines: 1,
            style: Toon.text(chipWidth * 0.5, weight: FontWeight.w700, color: Colors.white),
          ),
        ),
      ],
    );
  }
}

/// One colour's column in a seat's rack: [count] chips with the value
/// printed on top; faded when the stack can't pay one.
class _RackPainter extends CustomPainter {
  _RackPainter(this.color, this.count, this.value, {required this.faded});

  final Color color;
  final int count, value;
  final bool faded;

  @override
  void paint(Canvas canvas, Size size) {
    final w = min(size.width - 2, 30.0);
    final t = w * 0.17;
    final base = size.height - w * 0.25 - 1;
    if (faded) canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: 0.35));
    final n = max(1, count);
    for (var k = 0; k < n; k++) {
      paintChip(canvas, Offset(size.width / 2, base - k * t), color, top: k == n - 1, w: w, t: t);
    }
    final top = Offset(size.width / 2, base - (n - 1) * t);
    final text = TextPainter(
      text: TextSpan(
        text: chipLabel(value),
        style: Toon.text(
          w * 0.3,
          weight: FontWeight.w800,
          color: color.computeLuminance() > 0.5 ? Toon.inkLight : Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, top - Offset(text.width / 2, text.height / 2));
    if (faded) canvas.restore();
  }

  @override
  bool shouldRepaint(_RackPainter old) =>
      old.color != color || old.count != count || old.value != value || old.faded != faded;
}

// --- Seats around the table ------------------------------------------------------

/// A seat's panel as its player sees it (turned to face them on a phone
/// lying flat), before scaling to its slot.
const seatWidth = 184.0, seatDepth = 142.0;

/// Where a seat sits: its box on screen and how far it's turned (quarter
/// turns clockwise: 0 faces the bottom edge, 2 the top).
class SeatSlot {
  const SeatSlot(this.rect, this.turns, {this.betBelow = false});
  final Rect rect;
  final int turns;

  /// Upright seats along the top: the bet sits below the name (toward the
  /// middle).
  final bool betBelow;
}

/// Seats around a table of [size], clockwise from the bottom (seat 0), and
/// the middle that's left. [face]: side and top seats turn to face their
/// players (a phone lying flat); otherwise everything stays upright.
(List<SeatSlot>, Rect) seatSlots(Size size, int n, {required bool face, double maxScale = 1}) {
  final w = size.width, h = size.height;
  const l = seatWidth, d = seatDepth, cw = 150.0, ch = 116.0;
  final sa = face ? l : d, sd = face ? d : l;
  double scale(int b, int t, int lft, int r) {
    var s = maxScale;
    final bands = (b > 0 ? d : 0) + (t > 0 ? d : 0);
    if (b > 0) s = min(s, w / (b * l));
    if (t > 0) s = min(s, w / (t * l));
    if (lft > 0) s = min(s, h / (lft * sa + bands));
    final sides = (lft > 0 ? sd : 0) + (r > 0 ? sd : 0);
    if (sides > 0) s = min(s, (w - cw) / sides);
    if (bands > 0) s = min(s, (h - ch) / bands);
    return s;
  }

  var best = (max(1, n), 0, 0, 0);
  var bestScore = double.negativeInfinity;
  for (var b = 1; b <= max(1, n); b++) {
    for (var t = 0; t <= n - b; t++) {
      for (var lft = 0; lft <= n - b - t; lft++) {
        final r = n - b - t - lft;
        if (b < t || lft < r || lft - r > 1) continue;
        // Big seats, but round the table: every seat more on the bottom
        // than the top costs some size, seats on the ends a little.
        final score = scale(b, t, lft, r) - 0.12 * (b - t) - 0.03 * (lft + r) + (lft == r ? 0.01 : 0);
        if (score > bestScore) {
          bestScore = score;
          best = (b, t, lft, r);
        }
      }
    }
  }
  final (b, t, lft, r) = best;
  final s = max(0.3, scale(b, t, lft, r));
  final top = t > 0 ? d * s : 0.0, bottom = b > 0 ? d * s : 0.0;
  final out = <SeatSlot>[];
  // Clockwise from the bottom: along the bottom to the left, up the left,
  // along the top to the right, down the right.
  for (var i = b - 1; i >= 0; i--) {
    out.add(
      SeatSlot(
        Rect.fromCenter(center: Offset(w * (i + 0.5) / b, h - bottom / 2), width: l * s, height: d * s),
        0,
      ),
    );
  }
  final span = h - top - bottom;
  for (var i = lft - 1; i >= 0; i--) {
    out.add(
      SeatSlot(
        Rect.fromCenter(
          center: Offset(sd * s / 2, top + span * (i + 0.5) / lft),
          width: sd * s,
          height: sa * s,
        ),
        face ? 1 : 0,
      ),
    );
  }
  for (var i = 0; i < t; i++) {
    out.add(
      SeatSlot(
        Rect.fromCenter(center: Offset(w * (i + 0.5) / t, top / 2), width: l * s, height: d * s),
        face ? 2 : 0,
        betBelow: !face,
      ),
    );
  }
  for (var i = 0; i < r; i++) {
    out.add(
      SeatSlot(
        Rect.fromCenter(
          center: Offset(w - sd * s / 2, top + span * (i + 0.5) / r),
          width: sd * s,
          height: sa * s,
        ),
        face ? 3 : 0,
      ),
    );
  }
  final middle = Rect.fromLTRB(lft > 0 ? sd * s : 0, top, w - (r > 0 ? sd * s : 0), h - bottom);
  return (out, middle);
}

/// One player's place at the table: their bet (toward the middle), their
/// name and stack, a rack of chips by colour to tap or drag in, and quick
/// Call / All in.
class SeatPanel extends StatelessWidget {
  const SeatPanel({
    super.key,
    required this.table,
    required this.seat,
    required this.color,
    required this.canMove,
    required this.onBet,
    required this.onBack,
    required this.onMenu,
    required this.onDrop,
    this.paying = false,
    this.chosen = false,
    this.onChoose,
    this.betBelow = false,
    this.me = false,
    this.screen,
  });

  final ChipTable table;
  final ChipSeat seat;

  /// What the seat's player is on (a phone, a tablet, a computer), if the
  /// seat is a party member's.
  final ScreenKind? screen;
  final Color color;

  /// This phone may move this seat's chips.
  final bool canMove;
  final void Function(int amount) onBet;
  final VoidCallback onBack, onMenu;

  /// Something dropped on this seat (the pot: they won it).
  final void Function(ChipDrag) onDrop;

  /// Choosing who won: tap to pick.
  final bool paying, chosen;
  final VoidCallback? onChoose;
  final bool betBelow;

  /// Your own seat (on everyone's phones).
  final bool me;

  @override
  Widget build(BuildContext context) {
    final kinds = table.chips;
    final (parts, _) = breakDown(seat.stack, kinds);
    final counts = {for (final (k, n) in parts) k.value: n};
    final out = seat.stack == 0 && seat.bet == 0;
    final call = table.toCall(seat);
    final dealer = table.button == seat.id;

    final bet = SizedBox(
      height: 36,
      child: DragTarget<ChipDrag>(
        onWillAcceptWithDetails: (d) => d.data.kind == 'chip' && d.data.seat == seat.id,
        onAcceptWithDetails: (d) => onBet(d.data.value),
        builder: (context, hover, _) => Center(
          child: seat.bet > 0
              ? MouseRegion(
                  cursor: canMove && !paying ? SystemMouseCursors.click : MouseCursor.defer,
                  child: Draggable<ChipDrag>(
                    data: ChipDrag.bet(seat.id),
                    maxSimultaneousDrags: canMove && !paying ? 1 : 0,
                    feedback: Material(
                      type: MaterialType.transparency,
                      child: ChipPileView(amount: seat.bet, kinds: kinds, chipWidth: 22),
                    ),
                    childWhenDragging: const SizedBox(height: 30),
                    child: GestureDetector(
                      key: Key('bet ${seat.name}'),
                      onTap: canMove && !paying ? onBack : null,
                      child: SizedBox(
                        height: 36,
                        child: FittedBox(
                          child: Pop(
                            key: ValueKey('bet ${seat.bet}'),
                            child: ChipPileView(amount: seat.bet, kinds: kinds, chipWidth: 20, perColumn: 6),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : Container(
                  width: 34,
                  height: 22,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    color: hover.isNotEmpty ? Colors.white24 : null,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: canMove ? 0.35 : 0.15),
                      width: 1.5,
                    ),
                  ),
                ),
        ),
      ),
    );

    final rack = SizedBox(
      height: 42,
      child: Row(
        children: [
          for (final k in kinds)
            Expanded(
              child: _RackChip(
                key: Key('chip ${seat.name} ${k.value}'),
                seat: seat.id,
                kind: k,
                count: min(7, counts[k.value] ?? 0),
                enabled: canMove && !paying && seat.stack >= k.value,
                faded: seat.stack < k.value,
                onTap: () => onBet(k.value),
              ),
            ),
        ],
      ),
    );

    final quick = SizedBox(
      height: 24,
      child: Row(
        children: [
          Expanded(
            child: _Quick(
              key: Key('call ${seat.name}'),
              label: call > 0 ? (call == seat.stack ? 'Call all in' : 'Call ${chipAmount(call)}') : 'Bet…',
              color: call > 0 ? Toon.green : Toon.card,
              onTap: !canMove || paying || seat.stack == 0 ? null : (call > 0 ? () => onBet(call) : onMenu),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _Quick(
              key: Key('all in ${seat.name}'),
              label: 'All in',
              color: Toon.red,
              onTap: !canMove || paying || seat.stack == 0 ? null : () => onBet(seat.stack),
            ),
          ),
        ],
      ),
    );

    final plate = Container(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 5),
      decoration: BoxDecoration(
        color: Color.lerp(Toon.inkLight, color, 0.22)!.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: chosen ? Toon.yellow : (me ? Colors.white : Toon.inkLight),
          width: chosen ? 3 : (me ? 2 : 1.5),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            key: Key('seat ${seat.name}'),
            behavior: HitTestBehavior.opaque,
            onTap: paying ? null : onMenu,
            child: SizedBox(
              height: 20,
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 4),
                  if (dealer) ...[
                    Container(
                      width: 16,
                      height: 16,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: Toon.inkLight, width: 1.2),
                      ),
                      child: Text(
                        'D',
                        style: Toon.text(10, weight: FontWeight.w800, color: Toon.inkLight),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            seat.gone ? '${seat.name} (left)' : seat.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Toon.text(14, weight: FontWeight.w700, color: Colors.white),
                          ),
                        ),
                        if (screen != null) ...[
                          const SizedBox(width: 3),
                          ScreenIcon(screen, size: 12, color: Colors.white70),
                        ],
                      ],
                    ),
                  ),
                  Pop(
                    key: ValueKey('stack ${seat.stack}'),
                    child: Text(
                      out ? 'Out' : chipAmount(seat.stack),
                      key: Key('stack ${seat.name}'),
                      style: Toon.text(
                        15,
                        weight: FontWeight.w800,
                        color: out ? Colors.white54 : Toon.yellow,
                      ),
                    ),
                  ),
                  if (canMove && !paying)
                    const Icon(Icons.more_vert_rounded, size: 16, color: Colors.white70),
                ],
              ),
            ),
          ).clickable,
          rack,
          const SizedBox(height: 3),
          quick,
        ],
      ),
    );

    final body = Opacity(
      opacity: seat.gone ? 0.55 : 1,
      child: SizedBox(
        width: seatWidth,
        height: seatDepth,
        child: Column(
          children: betBelow ? [Expanded(child: plate), bet] : [bet, Expanded(child: plate)],
        ),
      ),
    );
    // The pot dropped here: they won it. Choosing winners: tap anywhere.
    return DragTarget<ChipDrag>(
      onWillAcceptWithDetails: (d) => d.data.kind == 'pot',
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, hover, _) => AnimatedScale(
        scale: hover.isNotEmpty ? 1.06 : 1,
        duration: const Duration(milliseconds: 120),
        child: Stack(
          children: [
            body,
            if (paying)
              Positioned.fill(
                child: GestureDetector(
                  key: Key('choose ${seat.name}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onChoose,
                  child: chosen
                      ? Align(
                          alignment: Alignment.topCenter,
                          child: Container(
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.all(3),
                            decoration: const BoxDecoration(color: Toon.yellow, shape: BoxShape.circle),
                            child: const Icon(Icons.emoji_events_rounded, size: 22, color: Toon.inkLight),
                          ),
                        )
                      : const SizedBox.expand(),
                ).clickable,
              ),
          ],
        ),
      ),
    );
  }
}

class _RackChip extends StatelessWidget {
  const _RackChip({
    super.key,
    required this.seat,
    required this.kind,
    required this.count,
    required this.enabled,
    required this.faded,
    required this.onTap,
  });

  final String seat;
  final ChipKind kind;
  final int count;
  final bool enabled, faded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final paint = CustomPaint(
      size: const Size(34, 42),
      painter: _RackPainter(chipColor(kind.color), count, kind.value, faded: faded),
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.grab : MouseCursor.defer,
      child: Draggable<ChipDrag>(
        data: ChipDrag.chip(seat, kind.value),
        maxSimultaneousDrags: enabled ? 1 : 0,
        feedback: CustomPaint(
          size: const Size(44, 30),
          painter: _RackPainter(chipColor(kind.color), 1, kind.value, faded: false),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Center(child: RepaintBoundary(child: paint)),
        ),
      ),
    );
  }
}

class _Quick extends StatelessWidget {
  const _Quick({super.key, required this.label, required this.color, this.onTap});

  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: Toon.inkLight, width: 1.5),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              label,
              maxLines: 1,
              style: Toon.text(12, weight: FontWeight.w700, color: Toon.on(color)),
            ),
          ),
        ),
      ),
    ),
  ).clickable;
}

/// Seat [i]'s colour.
Color seatColor(int i) => scoreColor(i);
