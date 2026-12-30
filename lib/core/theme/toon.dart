import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../sound/sound.dart';
import 'haptics.dart';
import 'motion.dart';
import 'page_change.dart';

export 'controls.dart';
export 'haptics.dart';
export 'motion.dart';

/// Duel's cartoon look: flat colours, thick dark outlines, chunky drop
/// shadows, rounded everything, Fredoka type.
///
/// Light and dark: the bright colours and the table stay the same; the
/// page, panels, text and outlines switch with [dark]. Those are getters,
/// so they can't go in `const` expressions; after changing [dark] the app
/// rebuilds every widget (`rebuildAll`).
abstract final class Toon {
  /// Dark mode on (set from Settings / the phone).
  static var dark = false;

  /// Outlines and drop shadows.
  static Color get ink => dark ? const Color(0xFF0D0E16) : inkLight;

  /// Text and icons on the page and panels.
  static Color get fg => dark ? const Color(0xFFF2EDE1) : inkLight;

  /// The page behind everything.
  static Color get paper => dark ? const Color(0xFF1B1E2B) : const Color(0xFFFFF6E5);

  /// Panels and plain buttons.
  static Color get card => dark ? const Color(0xFF2B2F42) : const Color(0xFFFFFDF7);

  /// Secondary text.
  static Color get muted => dark ? const Color(0xFFA19EB2) : const Color(0xFF8A8778);

  /// Turned-off buttons.
  static Color get grey => dark ? const Color(0xFF4A4D5E) : const Color(0xFFCFCAC0);

  /// Dark text on the bright colours (yellow, green, ...), in both modes.
  static const inkLight = Color(0xFF2B2D42);

  /// Playing card faces stay white in both modes.
  static const cardFace = Color(0xFFFFFDF7);

  /// The card tables' felt and rail: the store's `TableFelt` you picked
  /// (classic green and wood until then).
  static Color get felt => _felt;
  static Color get wood => _wood;
  static Color _felt = feltClassic, _wood = woodBrown;
  static void useFelt(Color felt, Color rail) {
    _felt = felt;
    _wood = rail;
  }

  static const feltClassic = Color(0xFF3DA35D);
  static const feltDark = Color(0xFF2C7A45);
  static const woodBrown = Color(0xFFB0703A);
  static const woodDark = Color(0xFF7A4520);
  static const yellow = Color(0xFFFFC745);
  static const orange = Color(0xFFFF8A3D);
  static const red = Color(0xFFF2545B);
  static const blue = Color(0xFF4C9AFF);
  static const purple = Color(0xFF9B6BFF);
  static const teal = Color(0xFF2EC4B6);
  static const green = Color(0xFF57C27A);

  static const outline = 2.5;
  static const radius = 16.0;
  static const font = 'Fredoka';

  /// White, for text on the deep colours (a red badge's number).
  static const white = Color(0xFFFFFFFF);

  /// The colour of "on" (switches) and of "picked" (segments, tabs, the
  /// option you have): one each, everywhere.
  static const lit = green;
  static const picked = yellow;

  /// Motion, in three speeds ([Motion] has the curves and Reduce motion;
  /// wrap a duration in `Motion.of` so the setting can switch it off).
  static const fast = Motion.fast, normal = Motion.normal, slow = Motion.slow;

  /// Spacing: the gaps the menus are built from (page edge 16, between
  /// groups 20, inside a group 12, between a label and its control 8).
  static const gap4 = 4.0, gap8 = 8.0, gap12 = 12.0, gap16 = 16.0, gap20 = 20.0, gap24 = 24.0;

  /// The type scale: a page's title, a section's heading, a row's label,
  /// running text, and the small muted line under a label.
  static TextStyle get title => text(26, weight: FontWeight.w700);
  static TextStyle get heading => text(20, weight: FontWeight.w700);
  static TextStyle get label => text(16);
  static TextStyle get body => text(15, weight: FontWeight.w500).copyWith(height: 1.25);
  static TextStyle get note => text(13, weight: FontWeight.w500, color: muted).copyWith(height: 1.2);

  /// A hairline between rows of one panel.
  static Color get line => fg.withValues(alpha: 0.12);

  /// Text that reads on [background]: dark ink on the bright colours (red,
  /// blue, purple and up) and light panels, in both modes; light text on
  /// dark ones (dark panels, deep reds and greens).
  static Color on(Color background) => background.computeLuminance() > 0.2 ? inkLight : light;

  /// Light text on dark colours, in both modes.
  static const light = Color(0xFFF2EDE1);

  /// Without [color] the text takes the colour of what it sits on: [fg] on
  /// the page, dark ink on bright buttons and panels (ToonButton / ToonBox
  /// set it).
  static TextStyle text(double size, {FontWeight weight = FontWeight.w600, Color? color}) =>
      TextStyle(fontFamily: font, fontSize: size, fontWeight: weight, color: color, height: 1.1);

  static ThemeData theme() {
    final base = ThemeData(
      useMaterial3: true,
      fontFamily: font,
      colorScheme: ColorScheme.fromSeed(
        seedColor: felt,
        surface: paper,
        brightness: dark ? Brightness.dark : Brightness.light,
      ),
      scaffoldBackgroundColor: paper,
      // Android's own page change (and its predictive back: hold the back
      // swipe and the screen behind shows), but quicker than Flutter's
      // 450 ms, which felt like the app was loading on the way back.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PageChange(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: PageChange(),
          TargetPlatform.windows: PageChange(),
          TargetPlatform.fuchsia: PageChange(),
        },
      ),
    );
    final rounded = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: ink, width: outline),
    );
    return base.copyWith(
      // Plain text on the page (Toon.text without a colour) is [fg].
      textTheme: base.textTheme.apply(bodyColor: fg, displayColor: fg, fontFamily: font),
      iconTheme: IconThemeData(color: fg),
      // Hover hints (a mouse): Duel's ink and type, after a moment.
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: dark ? card : inkLight, borderRadius: BorderRadius.circular(8)),
        textStyle: text(13, color: dark ? fg : cardFace),
        waitDuration: const Duration(milliseconds: 400),
      ),
      // Questions and notices stay a readable width in a wide window (a
      // dialog that wants more says so itself). Stock dialogs get Duel's
      // panel: outlined, flat, Fredoka.
      dialogTheme: DialogThemeData(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 460),
        backgroundColor: card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: ink, width: outline),
        ),
        titleTextStyle: text(20, weight: FontWeight.w700, color: fg),
        contentTextStyle: text(16, weight: FontWeight.w500, color: fg).copyWith(height: 1.25),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark ? card : inkLight,
        contentTextStyle: text(15, color: dark ? fg : paper),
        actionTextColor: yellow,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      ),
      // The stock controls still in use (a dialog's text buttons, a
      // tool's switch, a spinner) in Duel's colours and type, so nothing
      // turns up in Material's purple.
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: fg,
          textStyle: text(16, weight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: fg)),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: blue,
        circularTrackColor: Colors.transparent,
        linearTrackColor: grey,
        strokeCap: StrokeCap.round,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(cardFace),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? lit : grey),
        trackOutlineColor: WidgetStatePropertyAll(ink),
        trackOutlineWidth: const WidgetStatePropertyAll(2),
        thumbIcon: const WidgetStatePropertyAll(Icon(Icons.circle, size: 0)),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? lit : card),
        checkColor: const WidgetStatePropertyAll(inkLight),
        side: BorderSide(color: ink, width: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: picked,
        inactiveTrackColor: grey,
        thumbColor: cardFace,
        overlayColor: picked.withValues(alpha: 0.2),
        trackHeight: 8,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shape: rounded,
        textStyle: text(16, color: fg),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(card),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(rounded),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: paper,
        modalBackgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: muted.withValues(alpha: 0.6),
        dragHandleSize: const Size(44, 5),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: fg,
        textColor: fg,
        titleTextStyle: text(16, color: fg),
        subtitleTextStyle: text(13, weight: FontWeight.w500, color: muted),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: fg,
        selectionColor: yellow.withValues(alpha: 0.45),
        selectionHandleColor: orange,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        hintStyle: text(16, weight: FontWeight.w500, color: muted),
        labelStyle: text(16, weight: FontWeight.w500, color: muted),
        floatingLabelStyle: text(14, color: fg),
      ),
      dividerTheme: DividerThemeData(color: line, thickness: 1.5, space: 1.5),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(fg.withValues(alpha: 0.28)),
        radius: const Radius.circular(8),
      ),
    );
  }

  static BoxDecoration box(Color color, {double radius = Toon.radius, double shadow = 4}) => BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: ink, width: outline),
    boxShadow: [if (shadow > 0) BoxShadow(color: ink, offset: Offset(0, shadow))],
  );
}

/// A flat panel with an outline and a solid drop shadow.
class ToonBox extends StatelessWidget {
  const ToonBox({
    super.key,
    required this.child,
    this.color,
    this.radius = Toon.radius,
    this.shadow = 4,
    this.padding = const EdgeInsets.all(12),
  });

  final Widget child;

  /// Defaults to the panel colour.
  final Color? color;
  final double radius;
  final double shadow;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Toon.card;
    return Container(
      margin: EdgeInsets.only(bottom: shadow),
      padding: padding,
      decoration: Toon.box(c, radius: radius, shadow: shadow),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: Toon.on(c)),
        child: IconTheme.merge(
          data: IconThemeData(color: Toon.on(c)),
          child: child,
        ),
      ),
    );
  }
}

/// A chunky button that sinks into its shadow when pressed. Null [onPressed]
/// greys it out. With [repeat], holding it fires again and again, faster.
class ToonButton extends StatefulWidget {
  // A button that turns into another (Start / Pause, a pick going yellow)
  // eases there: the colour runs over, the words cross-fade ([FadeWord]).
  const ToonButton({
    super.key,
    required this.child,
    required this.onPressed,
    this.color = Toon.yellow,
    this.radius = 14,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    this.repeat = false,
    this.tooltip,
    this.onLongPress,
  });

  final Widget child;
  final VoidCallback? onPressed;
  final Color color;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool repeat;
  final String? tooltip;

  /// Holding it instead of tapping (no tap then).
  final VoidCallback? onLongPress;

  @override
  State<ToonButton> createState() => _ToonButtonState();
}

class _ToonButtonState extends State<ToonButton> {
  static const _depth = 4.0;
  var _down = false;
  Timer? _repeat;

  /// Focused from the keyboard (shows a ring).
  var _focused = false;

  /// A mouse is over it (it brightens a touch).
  var _hover = false;

  /// Enter / Space on the focused button: a press.
  void _activate() {
    if (!_enabled) return;
    Haptics.tap();
    Sound.play(Sfx.tap, gain: 0.6);
    widget.onPressed?.call();
  }

  /// (The browser's Enter is a [ButtonActivateIntent], Space an
  /// [ActivateIntent].)
  late final _actions = <Type, Action<Intent>>{
    ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _activate()),
    ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) => _activate()),
  };

  bool get _enabled => widget.onPressed != null;

  void _press(bool down) {
    // Letting go always counts, even if holding it just switched the
    // button off (- down to Free); otherwise it would stay stuck down.
    if (down == _down || (down && !_enabled)) return;
    setState(() => _down = down);
    if (down && widget.repeat) {
      Haptics.tick();
      Sound.play(Sfx.tap, gain: 0.6);
      widget.onPressed!();
      var delay = 380;
      void tick() {
        _repeat = Timer(Duration(milliseconds: delay), () {
          if (!mounted || !_down) return;
          widget.onPressed?.call();
          delay = (delay * 0.8).clamp(60, 380).round();
          tick();
        });
      }

      tick();
    } else if (!down) {
      _repeat?.cancel();
    }
  }

  @override
  void didUpdateWidget(ToonButton old) {
    super.didUpdateWidget(old);
    // Switched off while held (e.g. a repeat reached its limit): pop up.
    if (!_enabled && _down) {
      _repeat?.cancel();
      _down = false;
    }
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = _enabled ? widget.color : Toon.grey;
    final button = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _press(true),
      onTapUp: (_) {
        final wasDown = _down;
        _press(false);
        if (wasDown && !widget.repeat) {
          Haptics.tap();
          Sound.play(Sfx.tap, gain: 0.6);
          widget.onPressed?.call();
        }
      },
      onTapCancel: () => _press(false),
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _press(false);
              Haptics.thud();
              widget.onLongPress!();
            },
      // A mouse's right click does what holding it does.
      onSecondaryTap: widget.onLongPress,
      child: Padding(
        padding: const EdgeInsets.only(bottom: _depth),
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: color),
          duration: Motion.of(Motion.slow),
          curve: Motion.ease,
          builder: (context, shown, child) => AnimatedContainer(
            duration: const Duration(milliseconds: 70),
            transform: Matrix4.translationValues(0, _down ? _depth : 0, 0),
            padding: widget.padding,
            decoration: Toon.box(shown ?? color, radius: widget.radius, shadow: _down ? 0 : _depth),
            // Reached with Tab (a keyboard): a blue ring.
            // Under a mouse: a little lighter.
            foregroundDecoration: _focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.radius),
                    border: Border.all(color: Toon.blue, width: 3),
                  )
                : BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.radius),
                    color: Toon.white.withValues(alpha: _hover && _enabled && !_down ? 0.16 : 0),
                  ),
            child: child,
          ),
          child: DefaultTextStyle.merge(
            style: Toon.text(17, color: _enabled ? Toon.on(color) : Toon.muted),
            textAlign: TextAlign.center,
            child: IconTheme.merge(
              data: IconThemeData(color: _enabled ? Toon.on(color) : Toon.muted),
              child: Center(widthFactor: 1, heightFactor: 1, child: FadeWord.within(widget.child)),
            ),
          ),
        ),
      ),
    );
    // A pointing hand under a mouse (the browser, desktops); Tab reaches
    // it and Enter / Space presses it (a keyboard).
    final semantic = Semantics(
      button: true,
      enabled: _enabled,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        onShowHoverHighlight: (on) => setState(() => _hover = on),
        actions: _actions,
        child: button,
      ),
    );
    if (widget.tooltip == null) return semantic;
    return Tooltip(
      message: widget.tooltip,
      // A button you hold to go faster: a tooltip that came up on a long
      // press would take the hold over. (A mouse still gets it.)
      triggerMode: widget.repeat ? TooltipTriggerMode.manual : null,
      child: semantic,
    );
  }
}

/// A word that changes: the old one fades away where it is and the new one
/// fades in, up a hair. Neither ever changes size. Numbers in it just count
/// ("Deal · 40" to "Deal · 50"): a bet or a countdown never fades. Every
/// [ToonButton] with a plain [Text] does this by itself.
class FadeWord extends StatefulWidget {
  const FadeWord(this.word, {super.key, required this.child});

  /// Which word [child] is.
  final Object word;
  final Widget child;

  static final _numbers = RegExp(r'[0-9][0-9,.]*');

  /// [child] fading, if it's a plain text (or one made to fit).
  static Widget within(Widget child) => switch (child) {
    Text(:final data?) ||
    FittedBox(child: Text(:final data?)) => FadeWord(data.replaceAll(_numbers, '#'), child: child),
    _ => child,
  };

  @override
  State<FadeWord> createState() => _FadeWordState();
}

class _FadeWordState extends State<FadeWord> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, value: 1);
  late final _out = CurvedAnimation(
    parent: _t,
    curve: const Interval(0, 0.4, curve: Curves.easeOut),
  );
  late final _in = CurvedAnimation(
    parent: _t,
    curve: const Interval(0.3, 1, curve: Curves.easeOut),
  );

  /// The word on its way out, at the size it had.
  Widget? _old;
  Size _oldSize = Size.zero, _size = Size.zero;

  @override
  void initState() {
    super.initState();
    _t.addStatusListener((s) {
      if (s.isCompleted && _old != null && mounted) setState(() => _old = null);
    });
  }

  @override
  void didUpdateWidget(FadeWord old) {
    super.didUpdateWidget(old);
    if (old.word == widget.word) return;
    if (Motion.reduce) {
      _old = null;
      _t.value = 1;
      return;
    }
    _old = old.child;
    _oldSize = _size;
    _t
      ..duration = Motion.slow
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _out.dispose();
    _in.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = FadeTransition(
      opacity: _in,
      child: AnimatedBuilder(
        animation: _in,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, 3 * (1 - _in.value)), child: child),
        child: _Sized(onSize: (s) => _size = s, child: widget.child),
      ),
    );
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (_old case final old?)
          Positioned.fill(
            key: const ValueKey('old'),
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: OverflowBox(
                  minWidth: _oldSize.width,
                  maxWidth: _oldSize.width,
                  minHeight: _oldSize.height,
                  maxHeight: _oldSize.height,
                  child: FadeTransition(opacity: ReverseAnimation(_out), child: old),
                ),
              ),
            ),
          ),
        // The button's width follows. (Not at all with less motion: an
        // AnimatedSize can't take no time.)
        KeyedSubtree(
          key: const ValueKey('now'),
          child: Motion.reduce
              ? now
              : AnimatedSize(
                  duration: Motion.normal,
                  curve: Motion.ease,
                  clipBehavior: Clip.none,
                  child: now,
                ),
        ),
      ],
    );
  }
}

/// Tells how big its child came out.
class _Sized extends SingleChildRenderObjectWidget {
  const _Sized({required this.onSize, super.child});

  final ValueChanged<Size> onSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSized(onSize);

  @override
  void updateRenderObject(BuildContext context, _RenderSized renderObject) => renderObject.onSize = onSize;
}

class _RenderSized extends RenderProxyBox {
  _RenderSized(this.onSize);

  ValueChanged<Size> onSize;

  @override
  void performLayout() {
    super.performLayout();
    onSize(size);
  }
}

/// A dialog that eases in: it fades up and grows the last few percent, and
/// leaves a little quicker. Takes what `showDialog` takes: use it instead.
Future<T?> showToonDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  Color? barrierColor,
}) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  barrierColor: barrierColor ?? Colors.black54,
  useRootNavigator: useRootNavigator,
  transitionDuration: Motion.of(Motion.normal),
  pageBuilder: (context, _, _) => SafeArea(child: Builder(builder: builder)),
  transitionBuilder: (context, animation, _, child) {
    final t = CurvedAnimation(parent: animation, curve: Motion.ease, reverseCurve: Motion.exit);
    return FadeTransition(
      opacity: t,
      child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(t), child: child),
    );
  },
);

/// 1240 -> "1,240".
String chips(int n) {
  final s = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

/// Rebuilds every widget in the app, after [Toon.dark] changes (const
/// widgets would otherwise keep their old colours).
void rebuildAll() {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(mark);
}

/// A small rounded tag in Duel's style: a name to remove (the ✕), or a
/// little action ([onTap], with an [icon]). In place of Material's chips.
class ToonChip extends StatelessWidget {
  const ToonChip({super.key, required this.label, this.icon, this.color, this.onTap, this.onDeleted});

  final String label;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Toon.card;
    final fg = Toon.on(c);
    return Semantics(
      button: onTap != null,
      label: label,
      child: GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                Sound.play(Sfx.tap, gain: 0.5);
                onTap!();
              },
        child: Container(
          margin: const EdgeInsets.only(bottom: 2),
          padding: EdgeInsets.fromLTRB(icon == null ? 12 : 8, 6, onDeleted == null ? 12 : 4, 6),
          decoration: Toon.box(c, radius: 12, shadow: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 17, color: fg), const SizedBox(width: 4)],
              Text(
                label,
                style: Toon.text(14, weight: FontWeight.w700, color: fg),
              ),
              if (onDeleted != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onDeleted,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.close_rounded, size: 16, color: fg.withValues(alpha: 0.7)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades the bottom of a scrolling list into the page, so text that runs
/// on below reads as "more below", not as cut off.
class FadeBottom extends StatelessWidget {
  const FadeBottom({super.key, required this.child, this.height = 28});

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (r) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Colors.black, Colors.black, Colors.transparent],
      stops: [0, r.height <= height ? 0 : 1 - height / r.height, 1],
    ).createShader(r),
    child: child,
  );
}

/// Gives under a finger: [child] shrinks a touch while pressed and springs
/// back, like a real button. Only listens (taps still go to [child]); a
/// finger that drags off (a scroll) lets go.
class Squish extends StatefulWidget {
  const Squish({super.key, required this.child, this.scale = 0.96});

  final Widget child;
  final double scale;

  @override
  State<Squish> createState() => _SquishState();
}

class _SquishState extends State<Squish> {
  var _down = false;
  Offset? _from;

  void _set(bool down) {
    // (A tile can leave the screen under the finger: pinned, it moves.)
    if (down != _down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      _from = e.position;
      _set(true);
    },
    onPointerMove: (e) {
      if (_down && _from != null && (e.position - _from!).distance > 14) _set(false);
    },
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down ? widget.scale : 1,
      duration: Duration(milliseconds: _down ? 70 : 220),
      curve: _down ? Curves.easeOut : Curves.easeOutBack,
      child: widget.child,
    ),
  );
}

/// A number that rolls to its new value instead of jumping (a balance
/// going up after a win). [format] writes it.
class RollingNumber extends StatelessWidget {
  const RollingNumber({super.key, required this.value, required this.format, this.style});

  final int value;
  final String Function(int) format;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value.toDouble()),
    duration: Motion.of(const Duration(milliseconds: 700)),
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => Text(format(v.round()), style: style, maxLines: 1),
  );
}
