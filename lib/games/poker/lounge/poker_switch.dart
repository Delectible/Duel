import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/sound/sound.dart';
import '../../../core/theme/poker_room.dart';
import '../../../core/theme/toon.dart';
import 'lounge_modes.dart';

/// Hold'em or five-card draw, for the whole Poker Lounge: the gold plate
/// glides across, the cards on it fan out to five, and the room's light
/// goes from blue to red (inside a [PokerRoomLight]). Remembered.
class PokerSwitch extends StatelessWidget {
  const PokerSwitch({super.key});

  static const _names = {
    PokerVariant.holdem: ("Hold'em", 'Two cards each, five to share'),
    PokerVariant.draw: ('Five-card draw', 'Five cards each, one swap'),
  };

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final now = account.poker;
    final d = Motion.of(const Duration(milliseconds: 360));
    void pick(PokerVariant v) {
      if (v == now) return;
      Haptics.tick();
      Sound.play(Sfx.deal, gain: 0.6);
      void change() => account.poker = v;
      final light = PokerRoomLightState.of(context);
      light == null ? change() : light.go(change);
    }

    Widget half(PokerVariant v) {
      final on = v == now;
      final (name, line) = _names[v]!;
      final color = on ? Lounge.night : Lounge.dim;
      return Expanded(
        child: Tappable(
          key: Key('poker ${v.name}'),
          radius: 13,
          selected: on,
          onTap: on ? null : () => pick(v),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: Row(
              children: [
                _Fan(cards: v == PokerVariant.draw ? 5 : 2, on: on),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          name,
                          maxLines: 1,
                          style: Toon.text(16, weight: FontWeight.w700, color: color),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          line,
                          maxLines: 1,
                          style: Toon.text(11, weight: FontWeight.w600, color: color),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      key: const Key('poker switch'),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Lounge.night,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Lounge.gold, width: 2),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: d,
              curve: Motion.ease,
              alignment: Alignment(now == PokerVariant.draw ? 1 : -1, 0),
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Lounge.gold, borderRadius: BorderRadius.circular(13)),
                ),
              ),
            ),
          ),
          Row(children: [half(PokerVariant.holdem), half(PokerVariant.draw)]),
        ],
      ),
    );
  }
}

/// A little hand of [cards], fanned out while it's the one picked.
class _Fan extends StatelessWidget {
  const _Fan({required this.cards, required this.on});

  final int cards;
  final bool on;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: on ? 1 : 0.35),
    duration: Motion.of(const Duration(milliseconds: 420)),
    curve: Curves.easeOutBack,
    builder: (context, open, _) => SizedBox(
      width: cards == 5 ? 36 : 28,
      height: 28,
      child: CustomPaint(painter: _FanPainter(cards, open, on ? Toon.cardFace : Lounge.dim)),
    ),
  );
}

class _FanPainter extends CustomPainter {
  _FanPainter(this.cards, this.open, this.face);

  final int cards;
  final double open;
  final Color face;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = const Color(0xFF1C1520)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (var i = 0; i < cards; i++) {
      final a = (i - (cards - 1) / 2) * (cards == 5 ? 0.3 : 0.42) * open;
      canvas
        ..save()
        ..translate(size.width / 2, size.height + 2)
        ..rotate(a);
      final card = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-6.5, -27, 13, 19),
        const Radius.circular(2.6),
      );
      canvas
        ..drawRRect(card, Paint()..color = face)
        ..drawRRect(card, ink)
        ..drawCircle(const Offset(0, -20), 2.4, Paint()..color = i.isEven ? Toon.red : Toon.inkLight)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_FanPainter old) => old.open != open || old.face != face;
}
