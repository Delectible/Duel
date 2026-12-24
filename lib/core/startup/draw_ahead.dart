import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../theme/toon.dart';
import '../web/web_engine.dart';

/// One of every kind of drawing Duel does, on a small sheet.
///
/// A browser builds a little program (a shader) for each kind the first
/// time it's asked for: a rounded box is one, the same box cut off by a
/// round corner another. On a phone each takes long enough to miss frames,
/// so the first scroll, the first Settings, the first deal each stuttered
/// once. The launch asks for them all in its very first frames, while the
/// page is still plain yellow and nothing moves.
///
/// Only what the screens and games were seen to need (Dec 2026, every one
/// opened in turn): each costs the launch a little too, and most cuts of
/// most kinds never come up. `tool/web/draws.cjs` counts what's still built
/// late, screen by screen.
abstract final class DrawAhead {
  static const _cell = 24.0, _across = 8;

  static ui.Image sheet() {
    final recorder = ui.PictureRecorder();
    final n = draw(Canvas(recorder));
    final picture = recorder.endRecording();
    final high = (n / _across).ceil() * _cell;
    final image = picture.toImageSync((_across * _cell).round(), high.round());
    picture.dispose();
    return image;
  }

  /// The sheet straight onto [canvas] (for [plainWebEngine], under
  /// something that hides it); how many cells it has.
  static int draw(Canvas canvas) {
    final stamp = plainWebEngine ? null : _stamp(), word = _word('Duel 7', 13);
    var n = 0;
    for (final (cut, kinds) in _cells(canvas, stamp, word)) {
      for (final kind in kinds) {
        // (Each kind to a cell of its own, over its cut's edge: one that
        // fits inside isn't cut, and is the plain kind again.)
        canvas.save();
        canvas.translate((n % _across) * _cell + _cell / 2, (n ~/ _across) * _cell + _cell / 2);
        n++;
        cut();
        kind();
        canvas.restore();
      }
    }
    stamp?.dispose();
    word.dispose();
    return n;
  }

  /// Each cut (clip), with the kinds of drawing seen under it.
  static List<(void Function(), List<void Function()>)> _cells(
    Canvas canvas,
    ui.Image? stamp,
    TextPainter word,
  ) {
    final fill = Paint()..color = Toon.green;
    Paint line(double width) => Paint()
      ..color = Toon.red
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    Paint blend(Gradient colours) => Paint()..shader = colours.createShader(_box(10));
    final box = RRect.fromRectAndRadius(_box(10), const Radius.circular(4));
    void turned(void Function() draw) {
      canvas
        ..save()
        ..rotate(0.3);
      draw();
      canvas.restore();
    }

    void round() => canvas.drawRRect(box, fill);
    void odd() =>
        canvas.drawRRect(RRect.fromRectAndCorners(_box(10), topLeft: const Radius.circular(6)), fill);
    void ring() => canvas.drawDRRect(box, box.deflate(2), fill);
    void disc() => canvas.drawCircle(Offset.zero, 10, fill);
    void oval() => canvas.drawOval(_box(10, 7), fill);
    void ovalLine() => canvas.drawOval(_box(9, 6), line(2));
    void flat() => canvas.drawRect(_box(10), fill);
    void flatTurned() => turned(flat);
    void stroke() => canvas.drawLine(const Offset(-10, -7), const Offset(10, 8), line(2));
    void strokeFlatEnds() =>
        canvas.drawLine(const Offset(-10, -7), const Offset(10, 8), line(3)..strokeCap = StrokeCap.butt);
    void hair() => canvas.drawPath(_blob(9), line(0));
    void thin() => canvas.drawPath(_blob(9), line(0.6));
    void thinArc() => canvas.drawArc(_box(9, 6), 0.3, 4, false, line(0.6));
    void letters() => word.paint(canvas, Offset(-word.width / 2, -word.height / 2));
    void photo() => turned(
      () => canvas.drawImageRect(
        stamp!,
        Offset.zero & const Size(8, 8),
        _box(10),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = const Color(0x80FFFFFF),
      ),
    );
    final shade = blend(const LinearGradient(colors: [Toon.yellow, Color(0x00FFC745)], stops: [0.35, 1]));
    final three = blend(const LinearGradient(colors: [Toon.yellow, Toon.red, Toon.blue]));
    final glow = blend(const RadialGradient(colors: [Toon.yellow, Toon.red]));

    return [
      // Whole.
      (
        () {},
        [
          round, odd, ring, disc, oval, ovalLine, flat, flatTurned, stroke, strokeFlatEnds, //
          hair, thin, thinArc, letters, if (stamp != null) photo,
          for (final paint in [shade, three, glow]) () => canvas.drawRRect(box, paint),
        ],
      ),
      // A box with round corners, all the same.
      (
        () => canvas.clipRRect(RRect.fromRectAndRadius(_box(9), const Radius.circular(5))),
        [round, odd, flatTurned, stroke, strokeFlatEnds, thin],
      ),
      // A turned box.
      (
        () => canvas
          ..rotate(0.2)
          ..clipRect(_box(8)),
        [round, disc],
      ),
      // Any other shape.
      (() => canvas.clipPath(_blob(9)), [odd, flat, stroke, strokeFlatEnds]),
      // Corners that differ side to side.
      (
        () => canvas.clipRRect(
          RRect.fromRectAndCorners(
            _box(9),
            topLeft: const Radius.elliptical(6, 3),
            topRight: const Radius.elliptical(4, 3),
            bottomLeft: const Radius.elliptical(6, 5),
            bottomRight: const Radius.elliptical(4, 5),
          ),
        ),
        [round, odd, stroke, strokeFlatEnds, thin],
      ),
    ];
  }

  static Rect _box(double w, [double? h]) =>
      Rect.fromCenter(center: Offset.zero, width: w * 2, height: (h ?? w) * 2);

  /// Curves of both kinds, in and out: nothing simpler to draw it as.
  static Path _blob(double r) {
    final path = Path()..moveTo(r, 0);
    for (var i = 1; i <= 5; i++) {
      final a = i * 2 * pi / 5, b = a - pi / 5;
      final to = Offset(cos(a), sin(a)) * r, by = Offset(cos(b), sin(b)) * (r * 0.45);
      i.isOdd
          ? path.quadraticBezierTo(by.dx, by.dy, to.dx, to.dy)
          : path.cubicTo(by.dx, by.dy, by.dx * 2, by.dy * 1.5, to.dx, to.dy);
    }
    return path..close();
  }

  static ui.Image _stamp() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 8, 8), Paint()..color = Toon.blue);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(8, 8);
    picture.dispose();
    return image;
  }

  static TextPainter _word(String text, double size) => TextPainter(
    text: TextSpan(
      text: text,
      style: Toon.text(size, weight: FontWeight.w700, color: Toon.inkLight),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
}
