import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/store/cosmetics.dart';
import '../../core/store/shop.dart';
import '../../core/theme/sleeve.dart';
import '../../core/theme/toon.dart';
import '../../games/bank/dice.dart';
import '../../games/poker/ui/chips.dart' show paintChip;

/// One of [SlotTabs].
class SlotTab<T> {
  const SlotTab(this.value, this.label, {this.icon, this.badge = 0, required this.key});

  final T value;
  final String label;
  final IconData? icon;
  final int badge;
  final Key key;
}

/// A single row of tabs that always fits, the picked one marked by a plate
/// that glides across: the store's shelves (icon over word), a face's
/// parts (words only). It stays put while what's below scrolls.
class SlotTabs<T> extends StatelessWidget {
  const SlotTabs({
    super.key,
    required this.tabs,
    required this.value,
    required this.onChanged,
    this.color = Toon.picked,
  });

  final List<SlotTab<T>> tabs;
  final T value;
  final ValueChanged<T> onChanged;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final icons = tabs.first.icon != null;
    // Longer words get more room, so they're all set the same size.
    final weights = [for (final t in tabs) (t.label.length + (icons ? 2.6 : 2.2))];
    final all = weights.fold(0.0, (a, b) => a + b);
    final at = tabs.indexWhere((t) => t.value == value);
    return Container(
      height: icons ? 58 : 40,
      padding: const EdgeInsets.all(3),
      decoration: Toon.box(Toon.card, radius: 16, shadow: 3),
      child: LayoutBuilder(
        builder: (context, box) {
          double x(int n) => box.maxWidth * weights.take(n).fold(0.0, (a, b) => a + b) / all;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedPositioned(
                duration: Motion.of(Motion.slow),
                curve: Motion.ease,
                left: x(at),
                width: box.maxWidth * weights[at] / all,
                top: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: Toon.ink, width: 2),
                  ),
                ),
              ),
              for (final (i, t) in tabs.indexed)
                Positioned(
                  left: x(i),
                  width: box.maxWidth * weights[i] / all,
                  top: 0,
                  bottom: 0,
                  child: _slot(t, i == at),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _slot(SlotTab<T> t, bool on) {
    final fg = on ? Toon.on(color) : Toon.fg;
    return Tappable(
      key: t.key,
      selected: on,
      label: t.label,
      radius: 11,
      onTap: () {
        if (!on) Haptics.tick();
        onChanged(t.value);
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (t.icon != null) Icon(t.icon, size: 21, color: fg),
                      Text(
                        t.label,
                        maxLines: 1,
                        style: Toon.text(t.icon != null ? 11.5 : 14, weight: FontWeight.w700, color: fg),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (t.badge > 0) Positioned(right: -2, top: -6, child: CountDot(t.badge)),
        ],
      ),
    );
  }
}

/// Face parts being tried on, any number at once: your own face with those
/// on top, nothing bought or saved until you say so.
class TryOn {
  final Map<FacePart, ShopItem> _on = {};

  Iterable<ShopItem> get items => _on.values;
  bool get isEmpty => _on.isEmpty;

  bool has(ShopItem i) => _on[i.part] == i;
  void add(ShopItem i) => _on[i.part!] = i;
  void remove(FacePart part) => _on.remove(part);
  void clear() => _on.clear();

  /// [account]'s face with everything tried on.
  Avatar over(Account account) {
    var a = account.avatar;
    for (final i in _on.values) {
      a = a.withPart(i.part!, i.value!);
    }
    return a;
  }

  /// The parts in it still to be bought.
  List<ShopItem> toBuy(Account account) => [
    for (final i in _on.values)
      if (!account.owns(i)) i,
  ];
}

/// What each face part is called.
const partNames = {
  FacePart.color: 'Skin',
  FacePart.shape: 'Head',
  FacePart.eyes: 'Eyes',
  FacePart.nose: 'Nose',
  FacePart.mouth: 'Mouth',
  FacePart.hat: 'Hats',
  FacePart.extra: 'Extras',
};

/// Anything the store sells, drawn in a square [size] wide: a face part on
/// [face], a felt with a card in [back] on it.
class ItemArt extends StatelessWidget {
  const ItemArt({super.key, required this.item, required this.size, required this.face, required this.back});

  final ShopItem item;
  final double size;
  final Avatar face;
  final CardBack back;

  @override
  Widget build(BuildContext context) => switch (item.kind) {
    ItemKind.face => PartArt(on: face, part: item.part!, value: item.value!, size: size * 0.86),
    ItemKind.back => BackFan(back: item.back!, width: size * 0.46),
    ItemKind.felt => SizedBox(
      width: size,
      height: size * 0.82,
      child: FeltSwatch(
        felt: item.felt!,
        radius: size * 0.3,
        rail: max(3, size * 0.07),
        child: Center(
          child: BackSwatch(back: back, width: size * 0.2),
        ),
      ),
    ),
    ItemKind.dice => DicePair(style: item.dice!, size: size * 0.42),
    ItemKind.chips => ChipStacks(style: item.chips!, width: size * 0.44),
    ItemKind.music => Sleeve(track: item.track!, size: size * 0.86),
  };
}

/// Two dice in [style], as they'd land.
class DicePair extends StatelessWidget {
  const DicePair({super.key, required this.style, required this.size});

  final DiceStyle style;

  /// One die's size.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size * 2.15,
    height: size * 1.5,
    child: Stack(
      children: [
        Align(
          alignment: Alignment.topLeft,
          child: Die(1, size: size, angle: -0.35, style: style),
        ),
        Align(
          alignment: Alignment.bottomRight,
          child: Die(5, size: size, angle: 0.2, style: style),
        ),
      ],
    ),
  );
}

/// Three stacks of chips stamped with [style].
class ChipStacks extends StatelessWidget {
  const ChipStacks({super.key, required this.style, required this.width});

  final ChipStyle style;

  /// One chip's width.
  final double width;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(width * 2, width * 1.55), painter: _StacksPainter(style, width));
}

class _StacksPainter extends CustomPainter {
  const _StacksPainter(this.style, this.w);

  final ChipStyle style;
  final double w;

  @override
  void paint(Canvas canvas, Size size) {
    final t = w * 0.17;
    void stack(double x, double y, Color color, int n) {
      for (var i = 0; i < n; i++) {
        paintChip(canvas, Offset(x, y - i * t), color, top: i == n - 1, w: w, t: t, style: style);
      }
    }

    // The two behind, then the one in front.
    stack(w * 0.52, size.height - w * 0.62, Toon.blue, 4);
    stack(size.width - w * 0.52, size.height - w * 0.62, Toon.cardFace, 3);
    stack(size.width / 2, size.height - w * 0.25 - t - 1, Toon.red, 2);
  }

  @override
  bool shouldRepaint(_StacksPainter old) => old.style != style || old.w != w;
}

/// A face part drawn on [on]'s face: a close-up for the small ones.
class PartArt extends StatelessWidget {
  const PartArt({super.key, required this.on, required this.part, required this.value, required this.size});

  final Avatar on;
  final FacePart part;
  final Enum value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final option = on.withPart(part, value);
    return const {FacePart.eyes, FacePart.nose, FacePart.mouth}.contains(part)
        ? ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Face.part(option, part, size: size),
          )
        : Face.of(option, size: size);
  }
}

/// Your face in a round frame; a new part makes it hop.
class FaceFrame extends StatelessWidget {
  const FaceFrame({super.key, required this.avatar, required this.size});

  final Avatar avatar;
  final double size;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(avatar),
    tween: Tween(begin: Motion.reduce ? 1 : 0.88, end: 1),
    duration: const Duration(milliseconds: 380),
    curve: Curves.elasticOut,
    builder: (context, t, child) => Transform.scale(scale: t, child: child),
    child: Container(
      padding: EdgeInsets.all(size * 0.045),
      decoration: BoxDecoration(
        color: Toon.cardFace,
        shape: BoxShape.circle,
        border: Border.all(color: Toon.inkLight, width: 3),
        boxShadow: const [BoxShadow(color: Toon.inkLight, offset: Offset(0, 4))],
      ),
      child: Face.of(avatar, size: size),
    ),
  );
}

/// A face-down card in [back].
class BackSwatch extends StatelessWidget {
  const BackSwatch({super.key, required this.back, required this.width});

  final CardBack back;
  final double width;

  @override
  Widget build(BuildContext context) {
    final r = width * 0.14;
    return Container(
      width: width,
      height: width * 1.4,
      padding: EdgeInsets.all(width * 0.08),
      decoration: BoxDecoration(
        color: back.color,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: Toon.inkLight, width: 2),
        boxShadow: [BoxShadow(color: Toon.inkLight.withValues(alpha: 0.35), offset: const Offset(0, 2))],
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r * 0.6),
          border: Border.all(color: back.ink.withValues(alpha: 0.9), width: 1.5),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(r * 0.6),
          child: CustomPaint(painter: BackPatternPainter(back), child: const SizedBox.expand()),
        ),
      ),
    );
  }
}

/// Two cards fanned, in [back].
class BackFan extends StatelessWidget {
  const BackFan({super.key, required this.back, required this.width});

  final CardBack back;

  /// One card's width.
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width * 1.75,
    height: width * 1.6,
    child: Stack(
      alignment: Alignment.center,
      children: [
        for (final s in const [-1, 1])
          Transform.translate(
            offset: Offset(s * width * 0.26, 0),
            child: Transform.rotate(
              angle: s * 0.14,
              child: BackSwatch(back: back, width: width),
            ),
          ),
      ],
    ),
  );
}

/// A patch of table in [felt], with its rail.
class FeltSwatch extends StatelessWidget {
  const FeltSwatch({super.key, required this.felt, required this.radius, this.rail = 7, this.child});

  final TableFelt felt;
  final double radius, rail;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: felt.felt,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: felt.rail, width: rail),
    ),
    foregroundDecoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Toon.inkLight, width: 2),
    ),
    child: child,
  );
}

/// A little yellow price tag; a green tick once it's yours.
class PriceTag extends StatelessWidget {
  const PriceTag({super.key, required this.text, this.owned = false, this.icon, this.size = 12});

  final String text;
  final bool owned;
  final IconData? icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fill = owned ? Toon.green : Toon.yellow;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: size * 0.5, vertical: 1),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Toon.inkLight, width: 1.5),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null || owned) ...[
              Icon(icon ?? Icons.check_rounded, size: size + 2, color: Toon.inkLight),
              const SizedBox(width: 2),
            ],
            Text(
              text,
              maxLines: 1,
              style: Toon.text(size, weight: FontWeight.w700, color: Toon.inkLight),
            ),
          ],
        ),
      ),
    );
  }
}
