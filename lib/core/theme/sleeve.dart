import 'dart:math';

import 'package:flutter/material.dart';

import '../sound/sound.dart';
import 'ghost_mark.dart';
import 'record.dart';
import 'toon.dart';

/// What's behind a sleeve's picture.
enum _Print { rays, rings, waves, stripes, sun, skyline, diamonds, dots, curtain, plain }

/// Every track's record sleeve: a print, a picture (a glyph, a ghost or a
/// spade) and where it sits.
const Map<Track, (_Print, IconData?)> _covers = {
  Track.lounge: (_Print.diamonds, Icons.local_bar_rounded),
  Track.lofi: (_Print.dots, Icons.headphones_rounded),
  Track.tavern: (_Print.stripes, Icons.sports_bar_rounded),
  Track.tiki: (_Print.sun, Icons.beach_access_rounded),
  Track.arcade: (_Print.dots, Icons.sports_esports_rounded),
  Track.lateDeal: (_Print.rays, Icons.style_rounded),
  Track.nylonSunday: (_Print.sun, Icons.wb_sunny_rounded),
  Track.ghostLight: (_Print.rings, null),
  Track.smallBlind: (_Print.dots, Icons.toll_rounded),
  Track.riverboat: (_Print.waves, Icons.directions_boat_rounded),
  Track.goldenHour: (_Print.sun, null),
  Track.smokeRings: (_Print.rings, Icons.smoking_rooms_rounded),
  Track.coolHand: (_Print.stripes, Icons.back_hand_rounded),
  Track.nightOwl: (_Print.skyline, Icons.nightlight_round),
  Track.velvetRoom: (_Print.curtain, Icons.mic_external_on_rounded),
  Track.blueFelt: (_Print.diamonds, Icons.piano_rounded),
  Track.secondHand: (_Print.rays, Icons.schedule_rounded),
  Track.pocketAces: (_Print.diamonds, null),
  Track.cityLights: (_Print.skyline, null),
  Track.softShuffle: (_Print.waves, Icons.shuffle_rounded),
  Track.penthouse: (_Print.skyline, Icons.star_rounded),
};

/// A track's cardboard sleeve, with its own cover.
class Sleeve extends StatelessWidget {
  const Sleeve({super.key, required this.track, required this.size});

  final Track track;
  final double size;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.square(size), painter: _SleevePainter(track)),
  );
}

class _SleevePainter extends CustomPainter {
  _SleevePainter(this.track);

  final Track track;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.shortestSide;
    final box = RRect.fromRectAndRadius(Offset.zero & Size.square(w), Radius.circular(w * 0.05));
    final base = Color(track.color);
    final deep = Color.lerp(base, const Color(0xFF17131F), 0.62)!;
    final pale = Color.lerp(base, const Color(0xFFFFF6E5), 0.72)!;
    canvas.drawRRect(box.shift(Offset(0, w * 0.03)), Paint()..color = Toon.inkLight);
    canvas.save();
    canvas.clipRRect(box);
    canvas.drawRect(Offset.zero & Size.square(w), Paint()..color = base);
    final (print, glyph) = _covers[track]!;
    _back(canvas, w, print, deep, pale);

    // The picture.
    final c = Offset(w * 0.5, w * 0.46);
    switch (track) {
      case Track.ghostLight:
        _ghost(canvas, c, w * 0.46);
      case Track.pocketAces:
        for (final (x, angle) in [(-0.13, -0.16), (0.13, 0.16)]) {
          canvas.save();
          canvas.translate(c.dx + x * w, c.dy);
          canvas.rotate(angle);
          final card = RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: w * 0.34, height: w * 0.48),
            Radius.circular(w * 0.04),
          );
          canvas.drawRRect(card, Paint()..color = Toon.cardFace);
          canvas.drawRRect(card, _line(w, Toon.inkLight));
          canvas.drawPath(GhostPainter.spade(0, 0, w * 0.12), Paint()..color = Toon.inkLight);
          canvas.restore();
        }
      case _:
        if (glyph != null) {
          final small = print == _Print.skyline;
          final at = small ? Offset(w * 0.7, w * 0.27) : c;
          _glyph(canvas, glyph, at + Offset(0, w * 0.025), w * (small ? 0.24 : 0.46), deep);
          _glyph(canvas, glyph, at, w * (small ? 0.24 : 0.46), pale);
        }
    }

    // The label's strip along the bottom, and the spine's worn edge.
    canvas.drawRect(Rect.fromLTWH(0, w * 0.86, w, w * 0.14), Paint()..color = pale);
    final ink = Paint()..color = deep;
    canvas.drawRect(Rect.fromLTWH(w * 0.08, w * 0.905, w * 0.4, w * 0.045), ink);
    canvas.drawCircle(Offset(w * 0.89, w * 0.93), w * 0.03, ink);
    canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.035, w), Paint()..color = Colors.black.withValues(alpha: 0.18));
    canvas.restore();
    canvas.drawRRect(box, _line(w, Toon.inkLight));
  }

  static Paint _line(double w, Color color) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = max(1.6, w * 0.022)
    ..color = color;

  void _back(Canvas canvas, double w, _Print print, Color deep, Color pale) {
    final fill = Paint()..color = deep.withValues(alpha: 0.3);
    final light = Paint()..color = pale.withValues(alpha: 0.4);
    final c = Offset(w / 2, w * 0.46);
    switch (print) {
      case _Print.rays:
        for (var i = 0; i < 12; i++) {
          final a = i * pi / 6;
          canvas.drawPath(
            Path()..addPolygon([
              c,
              c + Offset.fromDirection(a, w),
              c + Offset.fromDirection(a + pi / 12, w),
            ], true),
            fill,
          );
        }
      case _Print.rings:
        for (final (i, r) in [0.62, 0.48, 0.34].indexed) {
          canvas.drawCircle(c, w * r, i.isEven ? fill : (Paint()..color = pale.withValues(alpha: 0.25)));
        }
      case _Print.waves:
        for (var row = 0; row < 4; row++) {
          final y = w * (0.5 + row * 0.12);
          final p = Path()..moveTo(-w * 0.1, y);
          for (var x = 0; x < 6; x++) {
            p.relativeQuadraticBezierTo(w * 0.1, x.isEven ? -w * 0.09 : w * 0.09, w * 0.2, 0);
          }
          p
            ..lineTo(w * 1.2, w)
            ..lineTo(-w * 0.1, w)
            ..close();
          canvas.drawPath(p, fill);
        }
        canvas.drawCircle(Offset(w * 0.76, w * 0.22), w * 0.1, light);
      case _Print.stripes:
        for (var x = -1.0; x < 1; x += 0.24) {
          canvas.drawPath(
            Path()..addPolygon([
              Offset(w * x, w),
              Offset(w * (x + 0.12), w),
              Offset(w * (x + 1.12), 0),
              Offset(w * (x + 1), 0),
            ], true),
            fill,
          );
        }
      case _Print.sun:
        final low = track == Track.goldenHour;
        final s = Offset(w / 2, w * (low ? 0.62 : 0.5));
        canvas.drawCircle(
          s,
          w * (low ? 0.33 : 0.36),
          Paint()..color = low ? pale : pale.withValues(alpha: 0.35),
        );
        // Slats of sunset across it, and the ground.
        for (var i = 0; i < 4; i++) {
          canvas.drawRect(
            Rect.fromLTWH(0, w * (0.56 + i * 0.075), w, w * (0.018 + i * 0.012)),
            Paint()..color = Color(track.color),
          );
        }
        canvas.drawRect(Rect.fromLTWH(0, w * 0.76, w, w), Paint()..color = deep.withValues(alpha: 0.75));
      case _Print.skyline:
        canvas.drawRect(Offset.zero & Size.square(w), Paint()..color = deep.withValues(alpha: 0.7));
        final wall = Paint()..color = Color.lerp(Color(track.color), deep, 0.25)!;
        final lamp = Paint()..color = pale;
        for (final (i, (x, h, b)) in const [
          (0.05, 0.36, 0.16),
          (0.23, 0.56, 0.15),
          (0.4, 0.42, 0.18),
          (0.6, 0.3, 0.14),
          (0.76, 0.48, 0.18),
        ].indexed) {
          canvas.drawRect(Rect.fromLTWH(w * x, w * (0.88 - h), w * b, w * h), wall);
          for (var y = 0; y < h ~/ 0.1; y++) {
            for (var k = 0; k < 2; k++) {
              if ((i * 3 + y * 5 + k * 7) % 4 == 0) continue;
              canvas.drawRect(
                Rect.fromLTWH(w * (x + 0.035 + k * 0.06), w * (0.92 - h + y * 0.09), w * 0.03, w * 0.04),
                lamp,
              );
            }
          }
        }
      case _Print.diamonds:
        for (var y = 0; y < 5; y++) {
          for (var x = 0; x < 5; x++) {
            if ((x + y).isOdd) continue;
            final o = Offset(w * (x * 0.25), w * (y * 0.23));
            canvas.drawPath(
              Path()..addPolygon([
                o + Offset(0, -w * 0.2),
                o + Offset(w * 0.2, 0),
                o + Offset(0, w * 0.2),
                o + Offset(-w * 0.2, 0),
              ], true),
              fill,
            );
          }
        }
      case _Print.dots:
        for (var y = 0; y < 7; y++) {
          for (var x = 0; x < 7; x++) {
            canvas.drawCircle(
              Offset(w * (x * 0.17 + (y.isOdd ? 0.085 : 0)), w * (y * 0.15)),
              w * (0.018 + y * 0.006),
              light,
            );
          }
        }
      case _Print.curtain:
        for (var i = 0; i < 8; i++) {
          canvas.drawRect(Rect.fromLTWH(w * i / 8, 0, w / 16, w), fill);
        }
        canvas.drawOval(
          Rect.fromCenter(center: Offset(w / 2, w * 0.8), width: w * 0.7, height: w * 0.16),
          light,
        );
      case _Print.plain:
        break;
    }
  }

  void _ghost(Canvas canvas, Offset c, double w) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(w / 112);
    canvas.translate(-96, -100);
    canvas.drawPath(GhostPainter.body(), Paint()..color = Colors.white);
    final eye = Paint()..color = Toon.inkLight;
    for (final x in const [72.0, 108.0]) {
      canvas.drawOval(Rect.fromCenter(center: Offset(x, 94), width: 18, height: 26), eye);
    }
    canvas.restore();
  }

  static void _glyph(Canvas canvas, IconData icon, Offset at, double size, Color color) {
    final p = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
    p.dispose();
  }

  @override
  bool shouldRepaint(_SleevePainter old) => old.track != track;
}

/// A record that turns while [playing].
class SpinningRecord extends StatefulWidget {
  const SpinningRecord({super.key, required this.color, required this.size, required this.playing});

  final Color color;
  final double size;
  final bool playing;

  @override
  State<SpinningRecord> createState() => _SpinningRecordState();
}

class _SpinningRecordState extends State<SpinningRecord> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    _turn();
  }

  @override
  void didUpdateWidget(SpinningRecord old) {
    super.didUpdateWidget(old);
    _turn();
  }

  void _turn() {
    final go = widget.playing && !Motion.reduce;
    if (go && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!go && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: RotationTransition(
      turns: _spin,
      child: Record(color: widget.color, size: widget.size),
    ),
  );
}
