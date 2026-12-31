import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Duel's motion: how long things take and how they ease, in one place.
///
/// Everything the menus animate (selection gliding, tabs changing, things
/// arriving, numbers rolling, sheets and dialogs opening) asks [Motion] for
/// its duration, so **Reduce motion** (Settings, or the device's own
/// "remove animations") turns them all off at once: [Motion.of] gives zero
/// then, and [Appear] / [Swap] show their child straight away.
///
/// Press feedback (a button sinking) stays on either way: it's feedback,
/// not decoration.
abstract final class Motion {
  /// Press feedback, small colour changes.
  static const fast = Duration(milliseconds: 120);

  /// Selection gliding, toggles, tab contents.
  static const normal = Duration(milliseconds: 200);

  /// Things arriving: sheets, dialogs, list items.
  static const slow = Duration(milliseconds: 280);

  /// The house curve: quick away, soft landing.
  static const Curve ease = Curves.easeOutCubic;

  /// Lands with a small overshoot (thumbs, things popping in).
  static const Curve spring = Curves.easeOutBack;

  /// Leaving: gets out of the way.
  static const Curve exit = Curves.easeInCubic;

  /// Settings' Reduce motion (set from the account in main.dart).
  static var userReduce = false;

  /// Tests: reduced (or not) whatever the device says.
  @visibleForTesting
  static bool? debugReduce;

  /// No decorative motion: the player asked (Settings), or the device does
  /// (what `MediaQuery.disableAnimations` reports).
  static bool get reduce =>
      debugReduce ?? (userReduce || PlatformDispatcher.instance.accessibilityFeatures.disableAnimations);

  /// [d], or no time at all when motion is reduced.
  static Duration of(Duration d) => reduce ? Duration.zero : d;

  /// The same for an `AnimatedSize`, which breaks on no time at all (it
  /// starts its animation while being laid out): an instant.
  static Duration size(Duration d) => reduce ? const Duration(milliseconds: 1) : d;
}

/// Keeps a fade to its own size in the browser. Flutter there gives every
/// half-faded thing a layer as big as the whole screen, however small it is
/// (`saveLayer(Rect.largest)`): eight tiles fading in were eight screens to
/// draw in every frame. A layer never reaches past the clip it's in, so this
/// is one, [spill] past the child's edges (its shadow, a little movement).
/// Put it round the fade, not in it. Phones measure the layer themselves:
/// there it's nothing.
class FadeRoom extends StatelessWidget {
  const FadeRoom({super.key, required this.child, this.spill = 14});

  final Widget child;
  final double spill;

  @visibleForTesting
  static var on = kIsWeb;

  @override
  Widget build(BuildContext context) => on ? ClipRect(clipper: _Room(spill), child: child) : child;
}

class _Room extends CustomClipper<Rect> {
  const _Room(this.spill);

  final double spill;

  @override
  Rect getClip(Size size) => (Offset.zero & size).inflate(spill);

  @override
  bool shouldReclip(_Room old) => old.spill != spill;
}

/// [child] eases in once when it first appears: a fade and a short rise,
/// after [delay] (stagger a list by giving each item a little more). It
/// always finishes (tests settle), takes taps from the first frame, and
/// with motion reduced (or [on] false) the child is simply there.
class Appear extends StatefulWidget {
  const Appear({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.rise = 10,
    this.on = true,
    this.duration = Motion.slow,
    this.wait,
  });

  final Widget child;
  final Duration delay;

  /// How far below its place it starts (logical px).
  final double rise;
  final bool on;
  final Duration duration;

  /// It starts once this is false (something still covers it).
  final ValueListenable<bool>? wait;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Animation<double>? _t;

  @override
  void initState() {
    super.initState();
    if (!widget.on || Motion.reduce) return;
    // One controller for the wait and the move: no timer to outlive a test.
    final total = widget.delay + widget.duration;
    final c = _c = AnimationController(vsync: this, duration: total);
    if (widget.wait?.value ?? false) {
      // In its place while it's covered: what it takes to draw is ready
      // when the cover goes, not first asked for then.
      c.value = 1;
      widget.wait!.addListener(_go);
    } else {
      c.forward();
    }
    _t = CurvedAnimation(
      parent: c,
      curve: Interval(widget.delay.inMicroseconds / total.inMicroseconds, 1, curve: Motion.ease),
    );
  }

  void _go() {
    if (widget.wait!.value) return;
    widget.wait!.removeListener(_go);
    _c?.forward(from: 0);
  }

  @override
  void dispose() {
    widget.wait?.removeListener(_go);
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    // The same two wrappers whether it moves or not, so finishing never
    // rebuilds what's inside.
    return FadeRoom(
      spill: widget.rise + 14,
      child: FadeTransition(
        opacity: t ?? kAlwaysCompleteAnimation,
        child: t == null
            ? Transform.translate(offset: Offset.zero, child: widget.child)
            : AnimatedBuilder(
                animation: t,
                child: widget.child,
                builder: (context, child) =>
                    Transform.translate(offset: Offset(0, widget.rise * (1 - t.value)), child: child),
              ),
      ),
    );
  }
}

/// Changes [child] for another with a quick cross-fade and a short rise
/// (a tab's contents): give each a different key. Top-aligned and as wide
/// as the room, so a list under it doesn't jump sideways.
class Swap extends StatelessWidget {
  const Swap({super.key, required this.child, this.alignment = Alignment.topCenter});

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(Motion.normal),
    reverseDuration: Motion.of(Motion.fast),
    switchInCurve: Motion.ease,
    switchOutCurve: Motion.exit,
    layoutBuilder: (current, previous) => Stack(
      alignment: alignment,
      children: [
        // What's leaving takes no room and no taps.
        for (final p in previous) Positioned(left: 0, right: 0, top: 0, child: IgnorePointer(child: p)),
        ?current,
      ],
    ),
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(animation),
        child: child,
      ),
    ),
    child: child,
  );
}
