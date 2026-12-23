import 'package:flutter/material.dart';

/// Big windows (the browser on a desktop): Duel is laid out for phones, so
/// in a window bigger than [ref] everything is drawn larger instead of
/// spreading thin. Phones and tablets never reach [ref]; their layout is
/// untouched.
///
/// [Zoom] lays its child out at the window's size divided by the zoom and
/// scales it up (MediaQuery follows, so screens see the smaller size).
class Zoom extends StatelessWidget {
  const Zoom({super.key, required this.ref, this.max = 2.5, this.text = 2, required this.child});

  /// The whole app: a 1920 x 1080 window is laid out at 1600 x 900.
  const Zoom.app({super.key, required this.child}) : ref = const Size(1440, 900), max = 2.5, text = 2;

  /// A game table (inside the app's zoom): laid out at about 1200 x 700 at
  /// most, so cards and faces grow with the window rather than leaving a
  /// mile of empty felt.
  const Zoom.game({super.key, required this.child}) : ref = const Size(1200, 700), max = 2.5, text = 1.25;

  /// The size (long side x short side) above which the zoom starts.
  final Size ref;
  final double max;

  /// How much larger the phone's own text setting may make words in here. A
  /// page scrolls, so it takes the whole of it; a table has to fit its
  /// screen, cards and all, so there they grow a little.
  final double text;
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
                textScaler: mq.textScaler.clamp(maxScaleFactor: text),
              ),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

/// How much larger the phone's text setting makes words here (1 to 2): a
/// box of a fixed height grows with it.
double textRoom(BuildContext context) =>
    (MediaQuery.maybeTextScalerOf(context)?.scale(100) ?? 100).clamp(100, 200) / 100;

/// Words in [child] grow no more than [max] times: a row of controls that
/// has to stay one row, a label in a small box on a table.
class TextCap extends StatelessWidget {
  const TextCap({super.key, required this.max, required this.child});

  final double max;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(maxScaleFactor: max, child: child);
}

/// One line that's set smaller rather than cut short ("Blackjack", not
/// "Blackj…").
class OneLine extends StatelessWidget {
  const OneLine(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Text(text, maxLines: 1, style: style),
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

/// The most a form is wide (fields, switches, its buttons: setups, pickers)
/// in a window [width] wide: 720 once the window is past any phone on its
/// side (1000), so its buttons don't stretch; a phone keeps all of it (up
/// to 960, as pages are).
double formMax(double width) => width >= 1000 ? 720 : 960;

/// A page's content at most [max] wide, centred (for pages that aren't one
/// scroll view, e.g. a column with its own lists).
class MaxWidth extends StatelessWidget {
  const MaxWidth({super.key, double this.max = 720, required this.child});

  /// A form's width ([formMax] for the window).
  const MaxWidth.form({super.key, required this.child}) : max = null;

  final double? max;
  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: max ?? formMax(MediaQuery.sizeOf(context).width)),
      child: child,
    ),
  );
}

/// SnackBars at most 560 wide in a big window (floating, centred at the
/// bottom) rather than a strip across it; a phone's span it as before.
/// Inside [Zoom.app], over the navigator.
class SnackWidth extends StatelessWidget {
  const SnackWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    // Always a Theme (only its data changes), so a resize never rebuilds
    // the navigator below.
    return Theme(
      data: theme.copyWith(snackBarTheme: theme.snackBarTheme.copyWith(width: wide ? 560 : null)),
      child: child,
    );
  }
}
