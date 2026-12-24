import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../core/web/web_engine.dart';

/// The games' pictures, each drawn once and then kept as an image.
///
/// A picture is dozens of outlined shapes and clips. The graphics engine
/// works all of them out again on every frame it draws them, even when
/// nothing about them changed (a repaint boundary only saves writing the
/// list down), and home shows eight at a time: scrolling it, or sliding a
/// screen over it, cost twice what any other menu did. As images they're
/// one rectangle each. (Not in Safari and Firefox: [plainWebEngine].)
abstract final class StillArt {
  /// Newest use last; at most [_most] bytes of them.
  static final _kept = <(void Function(Canvas), int), ui.Image>{};
  static const _most = 32 * 1024 * 1024;
  static var _bytes = 0;

  /// Pictures reach a little past their box (sparkles, a line going up).
  static const margin = 6.0;

  static final _again = _Again();

  /// [draw]'s picture ([size] with [margin] all round), [scale] pixels to a
  /// unit.
  static ui.Image of(void Function(Canvas) draw, Size size, double scale) {
    final wide = max(1, ((size.width + margin * 2) * scale).ceil());
    final key = (draw, wide);
    if (_kept.remove(key) case final image?) return _kept[key] = image;
    final k = wide / (size.width + margin * 2);
    final high = max(1, ((size.height + margin * 2) * k).ceil());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(k)
      ..translate(margin, margin);
    draw(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(wide, high);
    picture.dispose();
    _kept[key] = image;
    _bytes += wide * high * 4;
    while (_bytes > _most && _kept.length > 1) {
      _drop(_kept.keys.first);
    }
    return image;
  }

  static void _drop((void Function(Canvas), int) key) {
    final image = _kept.remove(key)!;
    _bytes -= image.width * image.height * 4;
    // (A frame already drawn with it keeps its own hold.)
    image.dispose();
  }

  /// Back from the background: the phone may have taken the graphics
  /// memory, so they're drawn afresh.
  static void _afresh() {
    [..._kept.keys].forEach(_drop);
    _again.tell();
  }

  @visibleForTesting
  static int get kept => _kept.length;
}

class _Again extends ChangeNotifier {
  _Again() {
    AppLifecycleListener(onShow: StillArt._afresh);
  }

  void tell() => notifyListeners();
}

/// [draw]'s picture, [size] big, sharp at whatever size a [FittedBox]
/// makes it.
class StillPicture extends LeafRenderObjectWidget {
  const StillPicture(this.draw, {super.key, required this.size});

  final void Function(Canvas) draw;
  final Size size;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderStill(draw, size, MediaQuery.maybeDevicePixelRatioOf(context) ?? 1);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) => (renderObject as _RenderStill)
    ..draw = draw
    ..pixels = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
}

class _RenderStill extends RenderBox {
  _RenderStill(this._draw, this._size, this._pixels);

  void Function(Canvas) _draw;
  set draw(void Function(Canvas) v) {
    if (v == _draw) return;
    _draw = v;
    markNeedsPaint();
  }

  double _pixels;
  set pixels(double v) {
    if (v == _pixels) return;
    _pixels = v;
    markNeedsPaint();
  }

  final Size _size;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    StillArt._again.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    StillArt._again.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(_size);

  @override
  void performLayout() => size = computeDryLayout(constraints);

  /// How much the box it's fitted into scales it (not what's further out:
  /// a tile squashed under a finger needn't be drawn again).
  double get _fitted {
    RenderObject? up = parent;
    for (var i = 0; i < 6 && up != null; i++, up = up.parent) {
      if (up is RenderFittedBox) return getTransformTo(up).getMaxScaleOnAxis();
    }
    return 1;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (plainWebEngine) {
      context.canvas
        ..save()
        ..translate(offset.dx, offset.dy);
      _draw(context.canvas);
      context.canvas.restore();
      return;
    }
    final scale = _fitted * _pixels;
    if (!scale.isFinite || scale <= 0) return;
    const m = StillArt.margin;
    final image = StillArt.of(_draw, _size, scale);
    final k = image.width / (_size.width + m * 2);
    context.canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      (offset - const Offset(m, m)) & Size(image.width / k, image.height / k),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }
}
