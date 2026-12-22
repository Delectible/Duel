import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// How one screen gives way to the next on Android and in the browser:
/// Android's own look (the old page fades and slides off to the left, the
/// new one comes in from the right), in 280 ms there and 220 back, and
/// Android's predictive back (hold the swipe and the screen behind shows).
///
/// Flutter's own version of it fades two whole screens at once, each through
/// a picture of its own off to the side: several screens' worth of drawing
/// in every frame, and most of the late frames on a 120 Hz phone. Here the
/// two take turns: the old page is gone before the new one shows, and
/// fading is a sheet of the page's colour over it ([_PagePass]), so a
/// frame never draws more than one page, and none of it off to the side.
class PageChange extends PredictiveBackPageTransitionsBuilder {
  const PageChange();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Under a back swipe the change is Android's; else Flutter's own part
    // is told the page is simply there, and [_PagePass] moves it.
    final swipe = route.popGestureInProgress;
    return _PageMove(
      on: !swipe,
      animation: animation,
      secondary: secondaryAnimation,
      paper: ColorScheme.of(context).surface,
      child: super.buildTransitions(
        route,
        context,
        swipe ? animation : kAlwaysCompleteAnimation,
        swipe ? secondaryAnimation : kAlwaysDismissedAnimation,
        child,
      ),
    );
  }
}

class _PageMove extends StatefulWidget {
  const _PageMove({
    required this.on,
    required this.animation,
    required this.secondary,
    required this.paper,
    required this.child,
  });

  final bool on;
  final Animation<double> animation, secondary;
  final Color paper;
  final Widget child;

  @override
  State<_PageMove> createState() => _PageMoveState();
}

class _PageMoveState extends State<_PageMove> {
  /// Turned round halfway (back, while it's still opening): it plays the
  /// same way backwards, without a jump. So each is what it set out as until
  /// it ends.
  final _own = _Heading(), _other = _Heading();

  @override
  void initState() {
    super.initState();
    _listen(widget);
  }

  @override
  void didUpdateWidget(_PageMove old) {
    super.didUpdateWidget(old);
    if (old.animation == widget.animation && old.secondary == widget.secondary) return;
    _unlisten();
    _listen(widget);
  }

  void _listen(_PageMove w) {
    _own.follow(w.animation);
    _other.follow(w.secondary);
  }

  void _unlisten() {
    _own.drop();
    _other.drop();
  }

  @override
  void dispose() {
    _unlisten();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _PagePass(
    on: widget.on,
    animation: widget.animation,
    secondary: widget.secondary,
    own: _own,
    other: _other,
    paper: widget.paper,
    child: RepaintBoundary(child: widget.child),
  );
}

/// Which way an animation set out.
class _Heading {
  Animation<double>? _of;
  var _was = AnimationStatus.dismissed;

  /// It set out from its end, to go back.
  bool back = false;

  void follow(Animation<double> a) {
    _of = a..addStatusListener(_heard);
    _was = a.status;
    back = a.status == AnimationStatus.reverse;
  }

  void drop() => _of?.removeStatusListener(_heard);

  void _heard(AnimationStatus s) {
    // (From halfway, it's the same change run backwards.)
    if (!_was.isAnimating && s.isAnimating) back = s == AnimationStatus.reverse;
    _was = s;
  }
}

/// Slides its page and lays a sheet of [paper] over it, by how far the
/// change has come. Moves without rebuilding or redrawing the page.
class _PagePass extends SingleChildRenderObjectWidget {
  const _PagePass({
    required this.on,
    required this.animation,
    required this.secondary,
    required this.own,
    required this.other,
    required this.paper,
    required super.child,
  });

  final bool on;
  final Animation<double> animation, secondary;
  final _Heading own, other;
  final Color paper;

  @override
  RenderPagePass createRenderObject(BuildContext context) =>
      RenderPagePass._(on, animation, secondary, own, other, paper);

  @override
  void updateRenderObject(BuildContext context, RenderPagePass r) =>
      r.._update(on, animation, secondary, own, other, paper);
}

class RenderPagePass extends RenderProxyBox {
  RenderPagePass._(this._on, this._animation, this._secondary, this._own, this._other, this._paper);

  bool _on;
  Animation<double> _animation, _secondary;
  _Heading _own, _other;
  Color _paper;

  void _update(bool on, Animation<double> a, Animation<double> b, _Heading own, _Heading other, Color paper) {
    if (a != _animation || b != _secondary) {
      if (attached) _unlisten();
      _animation = a;
      _secondary = b;
      if (attached) _listen();
    }
    _on = on;
    _own = own;
    _other = other;
    _paper = paper;
    markNeedsPaint();
  }

  void _listen() {
    _animation.addListener(markNeedsPaint);
    _secondary.addListener(markNeedsPaint);
  }

  void _unlisten() {
    _animation.removeListener(markNeedsPaint);
    _secondary.removeListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
  }

  @override
  void detach() {
    _unlisten();
    super.detach();
  }

  /// The old page is gone by here (of 1), and the new one starts to show;
  /// by [_clear] it's all there, and only slides on.
  static const _turn = 0.2, _clear = 0.7;
  static const _reach = 0.25;

  /// Where the page is now: how far along ([dx], of its width), how much
  /// [paper] lies over it (1: it isn't drawn), and whether it's the page
  /// below (which holds the background).
  ({double dx, double paper, bool below}) get _now {
    const still = (dx: 0.0, paper: 0.0, below: false);
    if (!_on) return still;
    final (value, back, below) = _animation.value < 1
        ? (_animation.value, _own.back, false)
        : (_secondary.value, _other.back, true);
    if (below && value == 0) return still;
    // Coming: this page is the one to stay.
    final coming = below == back;
    final p = back ? 1 - value : value;
    final slide = Curves.easeInOutCubicEmphasized.transform(p.clamp(0, 1));
    return (
      dx: (below ? -_reach : _reach) * (coming ? 1 - slide : slide),
      paper: coming
          ? (p < _turn ? 1 : 1 - (p - _turn) / (_clear - _turn)).clamp(0.0, 1.0).toDouble()
          : (p / _turn).clamp(0.0, 1.0),
      below: below,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final now = _now;
    final all = offset & size;
    if (now.below) context.canvas.drawRect(all, Paint()..color = _paper);
    if (now.paper >= 1) return;
    if (child case final child?) context.paintChild(child, offset + Offset(now.dx * size.width, 0));
    if (now.paper > 0) context.canvas.drawRect(all, Paint()..color = _paper.withValues(alpha: now.paper));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(_now.dx * size.width, 0, 0, 1);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => result.addWithPaintOffset(
    offset: Offset(_now.dx * size.width, 0),
    position: position,
    hitTest: (result, at) => child?.hitTest(result, position: at) ?? false,
  );
}
