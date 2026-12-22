import 'dart:math';

import 'package:duel_engine/deck_table/deck_table.dart';
import 'package:flutter/material.dart';

import '../../../../core/cards/card_view.dart';
import '../../../../core/table/table_bits.dart';
import '../../../../core/theme/toon.dart';
import '../../../../core/web/desktop.dart';
import '../../../../games/poker/ui/shuffle_deck.dart';

/// A card on the dealer's table: [CardView] for a playing card, the same
/// card drawn as a joker for a joker; null or [faceUp] false: its back.
class TableCardView extends StatelessWidget {
  const TableCardView({
    super.key,
    required this.card,
    required this.width,
    this.faceUp = true,
    this.glow = false,
    this.dim = false,
  });

  final TableCard? card;
  final double width;
  final bool faceUp, glow, dim;

  @override
  Widget build(BuildContext context) {
    final c = card;
    if (c == null || !faceUp || !c.joker) {
      return CardView(card: c?.card, width: width, faceUp: faceUp && c != null, glow: glow, dim: dim);
    }
    final w = width, h = width * 1.4, r = w * 0.14;
    final color = c.red ? cardRed : cardBlack;
    final gap = (w * 0.07).clamp(2.0, 4.0);
    return RepaintBoundary(
      child: Opacity(
        opacity: dim ? 0.45 : 1,
        child: SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: Toon.cardFace,
                    borderRadius: BorderRadius.circular(r),
                    border: Border.all(color: Toon.inkLight, width: (w * 0.05).clamp(1.5, 2.5)),
                    boxShadow: [
                      BoxShadow(color: Toon.ink.withValues(alpha: 0.35), offset: Offset(0, w * 0.05)),
                    ],
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        left: w * 0.08,
                        top: w * 0.06,
                        child: Column(
                          children: [
                            for (final l in 'JOKER'.split(''))
                              Text(
                                l,
                                style: Toon.text(
                                  w * 0.15,
                                  weight: FontWeight.w700,
                                  color: color,
                                ).copyWith(height: 1),
                              ),
                          ],
                        ),
                      ),
                      Positioned(
                        right: w * 0.06,
                        bottom: w * 0.06,
                        child: Icon(Icons.star_rounded, size: w * 0.62, color: color),
                      ),
                    ],
                  ),
                ),
              ),
              if (glow)
                Positioned(
                  left: -gap,
                  top: -gap,
                  right: -gap,
                  bottom: -gap,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(r + gap),
                        border: Border.all(color: Toon.yellow, width: gap),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A card that, when it first shows up, may be dealt in ([DealCard]):
/// decided once, so later rebuilds never replay or cut it short.
class _Arrive extends StatefulWidget {
  const _Arrive({
    required this.delay,
    required this.from,
    required this.width,
    required this.flip,
    required this.child,
  });

  /// Null: it was already here (no deal).
  final int? delay;
  final Offset from;
  final double width;
  final bool flip;
  final Widget child;

  @override
  State<_Arrive> createState() => _ArriveState();
}

class _ArriveState extends State<_Arrive> {
  late final int? _delay = widget.delay;

  @override
  Widget build(BuildContext context) => _delay == null
      ? widget.child
      : DealCard(
          from: widget.from,
          delay: _delay,
          width: widget.width,
          flip: widget.flip,
          child: widget.child,
        );
}

/// A hand fanned out to fit its box, in one row or (many cards) up to
/// three overlapping ones. Tap a card to pick it (it rises and glows).
/// [fresh] cards (token: delay in ms) are dealt in from [from].
class FannedHand extends StatelessWidget {
  const FannedHand({
    super.key,
    required this.cards,
    required this.maxCard,
    this.faceUp = true,
    this.picked = const {},
    this.onTap,
    this.fresh = const {},
    this.from = const Offset(0, -260),
  });

  final List<TableCard> cards;

  /// The widest a card may be.
  final double maxCard;
  final bool faceUp;
  final Set<String> picked;
  final ValueChanged<TableCard>? onTap;
  final Map<String, int> fresh;
  final Offset from;

  /// How a hand of [n] fits [box]: card width, rows, cards per row, step.
  static (double, int, int, double) fit(int n, Size box, double maxCard) {
    final lift = (box.height * 0.1).clamp(6.0, 18.0);
    var w = maxCard;
    var rows = 1, per = n, step = 0.0;
    for (rows = 1; rows <= 3; rows++) {
      final cardH = (box.height - lift) / (1 + (rows - 1) * 0.5);
      w = min(maxCard, cardH / 1.4);
      per = (n / rows).ceil();
      step = per <= 1 ? 0 : min(w * 0.62, (box.width - w) / (per - 1));
      if (step >= max(24.0, w * 0.32) || rows == 3 || per <= 1) break;
    }
    return (w, rows, per, step);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n = cards.length;
      if (n == 0) return const SizedBox.shrink();
      final lift = (box.maxHeight * 0.1).clamp(6.0, 18.0);
      final (w, rows, per, step) = fit(n, box.biggest, maxCard);
      final h = w * 1.4, rowStep = h * 0.5;
      final wide = w + step * (min(per, n) - 1);
      return Center(
        child: SizedBox(
          width: wide,
          height: h + rowStep * (rows - 1) + lift,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (i, c) in cards.indexed)
                AnimatedPositioned(
                  key: ValueKey('fan ${c.token}'),
                  duration: Motion.of(const Duration(milliseconds: 160)),
                  left: (wide - w - step * (min(per, n - (i ~/ per) * per) - 1)) / 2 + (i % per) * step,
                  top: (i ~/ per) * rowStep + (picked.contains(c.token) ? 0 : lift),
                  child: GestureDetector(
                    key: Key('card ${c.token}'),
                    onTap: onTap == null ? null : () => onTap!(c),
                    child: _Arrive(
                      delay: fresh[c.token],
                      from: from,
                      width: w,
                      flip: faceUp,
                      child: TableCardView(card: c, width: w, faceUp: faceUp, glow: picked.contains(c.token)),
                    ),
                  ).clickable,
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// The deck on the table: a few backs, more the more cards it holds; it
/// riffles (poker's shuffle) whenever [shuffles] goes up.
class RiffleDeck extends StatefulWidget {
  const RiffleDeck({super.key, required this.count, required this.shuffles, required this.width});

  final int count, shuffles;
  final double width;

  @override
  State<RiffleDeck> createState() => _RiffleDeckState();
}

class _RiffleDeckState extends State<RiffleDeck> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 750));

  @override
  void didUpdateWidget(RiffleDeck old) {
    super.didUpdateWidget(old);
    if (widget.shuffles > old.shuffles) _a.forward(from: 0);
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    return RepaintBoundary(
      child: SizedBox(
        width: w + 6,
        height: w * 1.4 + 6,
        child: AnimatedBuilder(
          animation: _a,
          builder: (context, _) {
            if (_a.isAnimating) {
              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [for (var i = 0; i < 12; i++) riffleCard(_a.value, i, w)],
              );
            }
            if (widget.count == 0) return EmptySlot(width: w);
            return BackStack(count: widget.count, width: w);
          },
        ),
      ),
    );
  }
}

/// A pile of cards face down: a few backs, offset a little.
class BackStack extends StatelessWidget {
  const BackStack({super.key, required this.count, required this.width});

  final int count;
  final double width;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      for (var i = 0; i < min(4, (count / 10).ceil()); i++)
        Padding(
          padding: EdgeInsets.only(left: i * 2.0, top: i * 1.5),
          child: CardView(card: null, width: width, faceUp: false),
        ),
    ],
  );
}

/// Where a pile goes when there's nothing in it.
class EmptySlot extends StatelessWidget {
  const EmptySlot({super.key, required this.width, this.label});

  final double width;
  final String? label;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: width * 1.4,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(width * 0.14),
      border: Border.all(color: Colors.white38, width: 2),
    ),
    child: label == null
        ? null
        : Padding(
            padding: const EdgeInsets.all(4),
            child: Text(
              label!,
              textAlign: TextAlign.center,
              style: Toon.text(min(13, width * 0.2), color: Colors.white60),
            ),
          ),
  );
}

/// Cards laid face up in a little overlapping row (a meld, a shown hand).
class CardRow extends StatelessWidget {
  const CardRow({super.key, required this.cards, required this.width, this.overlap = 0.42});

  final List<TableCard?> cards;
  final double width, overlap;

  @override
  Widget build(BuildContext context) {
    final step = width * overlap;
    return SizedBox(
      width: width + step * max(0, cards.length - 1),
      height: width * 1.4,
      child: Stack(
        children: [
          for (final (i, c) in cards.indexed)
            Positioned(
              left: i * step,
              child: TableCardView(card: c, width: width, faceUp: c != null),
            ),
        ],
      ),
    );
  }
}
