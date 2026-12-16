import 'package:flutter/material.dart';

/// Big windows (the browser on a desktop): Duel is laid out for phones, so
/// in a window bigger than [ref] everything is drawn larger instead of
/// spreading thin. Phones and tablets never reach [ref]; their layout is
/// untouched.
///
/// [Zoom] lays its child out at the window's size divided by the zoom and
/// scales it up (MediaQuery follows, so screens see the smaller size).
class Zoom extends StatelessWidget {
  const Zoom({super.key, required this.ref, this.max = 2.5, required this.child});

  /// The whole app: a 1920 x 1080 window is laid out at 1600 x 900.
  const Zoom.app({super.key, required this.child}) : ref = const Size(1440, 900), max = 2.5;

  /// A game table (inside the app's zoom): laid out at about 1200 x 700 at
  /// most, so cards and faces grow with the window rather than leaving a
  /// mile of empty felt.
  const Zoom.game({super.key, required this.child}) : ref = const Size(1200, 700), max = 2.5;

  /// The size (long side x short side) above which the zoom starts.
  final Size ref;
  final double max;
  final Widget child;

  /// The zoom for a box of [size] against [ref] (1: none).
  static double factor(Size size, Size ref, {double max = 2.5}) {
    final long = size.longestSide, short = size.shortestSide;
    if (!long.isFinite || long <= 0) return 1;
    final z = (long / ref.width) < (short / ref.height) ? long / ref.width : short / ref.height;
    return z.clamp(1.0, max);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = box.biggest;
      if (!size.isFinite) return child;
      // The same widgets at any zoom (even none), so resizing the window
      // never rebuilds what's inside (the navigator, a game's state).
      final z = factor(size, ref, max: max);
      final mq = MediaQuery.of(context);
      final inner = size / z;
      return SizedBox.fromSize(
        size: size,
        child: FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: inner,
            child: MediaQuery(
              data: mq.copyWith(
                size: inner,
                devicePixelRatio: mq.devicePixelRatio * z,
                padding: mq.padding / z,
                viewPadding: mq.viewPadding / z,
                viewInsets: mq.viewInsets / z,
              ),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

/// Side padding that keeps a scrolling page's content at most [max] wide,
/// centred, while the scroll view itself fills the window (the wheel and
/// scrollbar work anywhere). Never less than [min] plus [roomy].
double gutter(double width, double max, {double min = 16}) {
  final g = (width - max) / 2;
  final least = min + roomy(width);
  return g > least ? g : least;
}

/// Extra margin round a page in a big window (none up to 900 wide, so
/// phones, even on their side, keep theirs): it grows with the room there
/// is, up to 96.
double roomy(double width) {
  final extra = (width - 900) * 0.12;
  return extra <= 0 ? 0 : (extra > 96 ? 96 : extra);
}

/// A page's content at most [max] wide, centred (for pages that aren't one
/// scroll view, e.g. a column with its own lists).
class MaxWidth extends StatelessWidget {
  const MaxWidth({super.key, this.max = 720, required this.child});

  final double max;
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: max),
      child: child,
    ),
  );
}
