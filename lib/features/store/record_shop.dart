import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/sound/sound.dart';
import '../../core/store/shop.dart';
import '../../core/theme/context_menu.dart';
import '../../core/theme/sleeve.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import 'store_bits.dart';

/// The music shelf as a small record shop: sleeves standing on wooden
/// shelves, each with its own cover and its record peeking out. Pick one
/// and it slides out of its sleeve; Listen (or a second tap) spins it.
class RecordShop extends StatelessWidget {
  const RecordShop({
    super.key,
    required this.account,
    required this.picked,
    required this.hearing,
    required this.onPick,
    required this.onListen,
    this.menu,
  });

  final Account account;
  final ShopItem? picked;
  final Track? hearing;
  final ValueChanged<ShopItem> onPick;
  final ValueChanged<Track> onListen;
  final List<ContextItem> Function(ShopItem)? menu;

  static Color get _wall => Toon.dark ? const Color(0xFF6A5663) : const Color(0xFFF3D9B1);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final inner = box.maxWidth - 2 * Toon.outline;
      final cols = inner < 440 ? 2 : (inner / 176).floor().clamp(3, 5);
      final sale = Shop.forSale(ItemKind.music);
      final house = [
        for (final i in Shop.all)
          if (i.kind == ItemKind.music && i.free) i,
      ];
      return Container(
        key: const Key('record shop'),
        margin: const EdgeInsets.only(bottom: 4),
        decoration: Toon.box(_wall, radius: 18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Sign(),
            ..._shelves(sale, cols, inner / cols),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: Text(
                'On the house',
                style: Toon.text(16, weight: FontWeight.w700, color: Toon.on(_wall)),
              ),
            ),
            ..._shelves(house, cols, inner / cols),
            const SizedBox(height: 10),
          ],
        ),
      );
    },
  );

  Iterable<Widget> _shelves(List<ShopItem> items, int cols, double width) sync* {
    for (var i = 0; i < items.length; i += cols) {
      final row = items.skip(i).take(cols).toList();
      yield Stack(
        children: [
          // The plank they stand on, its front edge carrying the names.
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 43,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Toon.woodBrown,
                border: Border.symmetric(horizontal: BorderSide(color: Toon.ink, width: 2.5)),
              ),
              child: const Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: 4,
                  width: double.infinity,
                  child: ColoredBox(color: Color(0xFFCB8C54)),
                ),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final r in row)
                SizedBox(
                  width: width,
                  child: _RecordOnShelf(
                    account: account,
                    item: r,
                    width: width,
                    on: r == picked,
                    playing: hearing == r.track,
                    onTap: () => r == picked ? onListen(r.track!) : onPick(r),
                    menu: menu,
                  ),
                ),
            ],
          ),
        ],
      );
    }
  }
}

/// The shop's sign, its awning over the shelves.
class _Sign extends StatelessWidget {
  const _Sign();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        color: Toon.red,
        padding: const EdgeInsets.fromLTRB(14, 9, 14, 7),
        child: Row(
          children: [
            const Icon(Icons.album_rounded, size: 26, color: Toon.cardFace),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'The record shop',
                    style: Toon.text(18, weight: FontWeight.w700, color: Toon.cardFace),
                  ),
                  Text(
                    Desktop.words('Written for Duel. Tap one twice to hear it.'),
                    style: Toon.text(13, weight: FontWeight.w600, color: Toon.cardFace),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 15, child: CustomPaint(painter: _Awning())),
    ],
  );
}

class _Awning extends CustomPainter {
  const _Awning();

  @override
  void paint(Canvas canvas, Size size) {
    final n = (size.width / 24).round();
    final w = size.width / n;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Toon.inkLight;
    for (var i = 0; i < n; i++) {
      final flap = RRect.fromRectAndCorners(
        Rect.fromLTWH(i * w, -2, w, size.height),
        bottomLeft: Radius.circular(w / 2),
        bottomRight: Radius.circular(w / 2),
      );
      canvas.drawRRect(flap, Paint()..color = i.isEven ? Toon.red : Toon.cardFace);
      canvas.drawRRect(flap, line);
    }
  }

  @override
  bool shouldRepaint(_Awning old) => false;
}

class _RecordOnShelf extends StatelessWidget {
  const _RecordOnShelf({
    required this.account,
    required this.item,
    required this.width,
    required this.on,
    required this.playing,
    required this.onTap,
    this.menu,
  });

  final Account account;
  final ShopItem item;
  final double width;
  final bool on, playing;
  final VoidCallback onTap;
  final List<ContextItem> Function(ShopItem)? menu;

  @override
  Widget build(BuildContext context) {
    final track = item.track!;
    final owned = account.owns(item);
    final s = width * 0.62;
    // Out of its sleeve when picked: the same room either way.
    final left = (width - s * 1.36) / 2;
    final d = Motion.of(Motion.slow);
    final tile =
        GestureDetector(
          key: Key('item ${item.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: s + 20,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AnimatedPositioned(
                      duration: d,
                      curve: Motion.ease,
                      left: left + s * (on ? 0.42 : 0.17),
                      bottom: s * 0.03,
                      child: SpinningRecord(color: Color(track.color), size: s * 0.94, playing: playing),
                    ),
                    AnimatedPositioned(
                      duration: d,
                      curve: Motion.ease,
                      left: left,
                      bottom: on ? 3 : 0,
                      child: AnimatedContainer(
                        duration: d,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(s * 0.05 + 3),
                          border: Border.all(
                            color: on ? Toon.yellow : Toon.yellow.withValues(alpha: 0),
                            width: 3,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          ),
                        ),
                        child: Sleeve(track: track, size: s),
                      ),
                    ),
                    Positioned(
                      left: left - 7,
                      bottom: s - 13,
                      child: Transform.rotate(
                        angle: -0.09,
                        child: account.wearing(item)
                            ? const PriceTag(text: 'Playing', icon: Icons.volume_up_rounded, owned: true)
                            : PriceTag(
                                text: owned ? 'Yours' : account.money(account.priceOf(item)),
                                owned: owned,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 43,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _line(item.name, 14, FontWeight.w700, on ? Toon.yellow : Toon.cardFace),
                      _line(track.blurb, 11, FontWeight.w600, Toon.cardFace),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ).clickable.named(
          owned ? '${item.name}, yours' : '${item.name}, ${account.money(account.priceOf(item))}',
        );
    final m = menu;
    return m == null ? tile : ContextMenuRegion(items: () => m(item), child: tile);
  }

  Widget _line(String t, double size, FontWeight weight, Color color) => Flexible(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        t,
        maxLines: 1,
        style: Toon.text(size, weight: weight, color: color),
      ),
    ),
  );
}

/// A track tried out: its sleeve beside the turntable, the arm coming down
/// on the record while it plays.
class Turntable extends StatelessWidget {
  const Turntable({super.key, required this.track, required this.height, required this.playing});

  final Track track;
  final double height;
  final bool playing;

  /// The arm, all of it in heights of the deck: where it turns, from the
  /// record's middle; how long it is; and how far out the needle sits (the
  /// record itself goes out to 0.39, its label to about 0.15).
  static const _pivot = Offset(0.6, -0.33), _arm = 0.585, _groove = 0.28;

  /// How far it swings in from hanging straight down, so the needle lands
  /// on that groove.
  static final double _swing = () {
    final d = _pivot.distance;
    final inner = acos((d * d + _arm * _arm - _groove * _groove) / (2 * d * _arm));
    return (atan2(_pivot.dx, -_pivot.dy) - inner) / (2 * pi);
  }();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final deckW = (box.maxWidth - height - 12).clamp(height * 1.3, height * 2.2);
      final platter = height * 0.84;
      // The record and its arm together in the middle.
      final cx = (deckW - height * 0.24) / 2;
      final arm = Size(height * 0.2, height * _arm / 0.77);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Sleeve(track: track, size: height - 4),
          const SizedBox(width: 12),
          Container(
            width: deckW,
            height: height,
            decoration: BoxDecoration(
              color: Toon.woodBrown,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Toon.inkLight, width: 2.5),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: cx - platter / 2 - 2.5,
                  top: (height - platter) / 2 - 2.5,
                  child: Container(
                    width: platter,
                    height: platter,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: Color(0xFFD9D4C8), shape: BoxShape.circle),
                    child: SpinningRecord(color: Color(track.color), size: platter * 0.93, playing: playing),
                  ),
                ),
                // The arm, turning on its pivot in the corner.
                Positioned(
                  left: cx - 2.5 + height * _pivot.dx - arm.width / 2,
                  top: height * (0.5 + _pivot.dy) - 2.5 - arm.height * 0.11,
                  child: AnimatedRotation(
                    key: const Key('arm'),
                    turns: playing ? _swing : 0,
                    alignment: const Alignment(0, -0.78),
                    duration: Motion.of(const Duration(milliseconds: 420)),
                    curve: Motion.ease,
                    child: CustomPaint(size: arm, painter: const _ArmPainter()),
                  ),
                ),
                Positioned(
                  right: 8,
                  bottom: 6,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: playing ? Toon.green : Toon.woodDark,
                      shape: BoxShape.circle,
                      border: Border.all(color: Toon.inkLight, width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _ArmPainter extends CustomPainter {
  const _ArmPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final pivot = Offset(w / 2, h * 0.11);
    final tip = Offset(w / 2, h * 0.88);
    void bar(Offset a, Offset b, double t) {
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = t + 3.5
          ..strokeCap = StrokeCap.round
          ..color = Toon.inkLight,
      );
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = t
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFEDE8DC),
      );
    }

    bar(pivot, tip, w * 0.13);
    bar(tip - Offset(0, h * 0.05), tip + Offset(0, h * 0.06), w * 0.32);
    canvas.drawCircle(pivot, w * 0.42, Paint()..color = Toon.inkLight);
    canvas.drawCircle(pivot, w * 0.42 - 2, Paint()..color = const Color(0xFFB9B3A6));
    canvas.drawCircle(pivot, w * 0.14, Paint()..color = Toon.inkLight);
  }

  @override
  bool shouldRepaint(_ArmPainter old) => false;
}
