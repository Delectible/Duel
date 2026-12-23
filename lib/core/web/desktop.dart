import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../theme/motion.dart';

/// A mouse and a keyboard (Duel in a desktop browser): what changes there.
/// Phones are left exactly as they were: hovering needs a mouse, right
/// clicks need a mouse, and key hints only show on a desktop.
abstract final class Desktop {
  /// A desktop browser (Windows, Mac, Linux): key hints in tooltips.
  static bool get hints => debugHints ?? _browser;

  /// A desktop browser: Duel can keep playing while its tab is hidden
  /// (Settings' "Keep playing in the background").
  static bool get browser => debugBrowser ?? _browser;

  static bool get _browser =>
      kIsWeb &&
      const {
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      }.contains(defaultTargetPlatform);

  /// Tests: a desktop browser (or not) whatever the platform.
  static bool? debugBrowser;

  /// Tests: hints on (or off) whatever the platform.
  static bool? debugHints;

  /// [text] for a mouse on a desktop ("Tap a card" → "Click a card",
  /// "Swipe up to roll" → "Click to roll"); unchanged on a touch screen.
  /// For hints and guides written for fingers.
  static String words(String text) => hints ? mouseWords(text) : text;

  /// [words] whatever the platform.
  static String mouseWords(String text) {
    var s = text;
    for (final (from, to) in _mouse) {
      s = s.replaceAllMapped(from, (m) {
        final word = to.replaceAllMapped(RegExp(r'\$(\d)'), (g) => m[int.parse(g[1]!)] ?? '');
        // Keeps a capital: "Tap" → "Click", "tap" → "click".
        final first = m[0]!.codeUnitAt(0);
        final upper = first >= 65 && first <= 90;
        return word.isEmpty || !upper ? word : word[0].toUpperCase() + word.substring(1);
      });
    }
    return s;
  }

  /// Most particular first: what a finger does → what a mouse does.
  static final _mouse = [
    // "swipe up on the tray (or tap it)" → "click the tray".
    (RegExp(r'\b[Ss]wipe up on (the \w+) \(or tap it\)'), r'click $1'),
    (RegExp(r' \(or swipe it up\)'), ''),
    (RegExp(r'\b[Ss]wipe up or tap\b'), 'click'),
    (RegExp(r'\b[Tt]ap or (swipe|flick)\b'), 'click'),
    (RegExp(r'\b[Ss]wipe up\b'), 'click'),
    (RegExp(r'\b[Tt]ap in\b'), 'enter'),
    (RegExp(r'\b[Tt]apping\b'), 'clicking'),
    (RegExp(r'\b[Tt]apped\b'), 'clicked'),
    (RegExp(r'\b[Tt]aps\b'), 'clicks'),
    (RegExp(r'\b[Tt]ap\b'), 'click'),
  ];

  /// "Fold (F)" on a desktop (just "F" without a [label]); nothing
  /// elsewhere: a phone's tooltip would pop up under a held finger.
  static String? keyTip(String? label, String key) {
    if (!hints) return null;
    return label == null ? key : '$label ($key)';
  }
}

/// [keys] in a tooltip over [child] on a desktop (a hint with no button
/// to hang [Desktop.keyTip] on); just [child] elsewhere.
class KeyTip extends StatelessWidget {
  const KeyTip(this.keys, {super.key, required this.child});

  final String keys;
  final Widget child;

  /// The keys every hand of cards takes ([HandFocus]).
  static const hand = '← → along your hand, Enter or Space';

  @override
  Widget build(BuildContext context) => Desktop.hints ? Tooltip(message: keys, child: child) : child;
}

/// A list that also scrolls by dragging it with a mouse: the sideways
/// strips a mouse wheel can't reach (shift + wheel does too). Vertical
/// lists don't: a wheel scrolls them, and a click that wobbles a pixel
/// mustn't turn into a scroll.
class MouseDragScroll extends StatelessWidget {
  const MouseDragScroll({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(
      context,
    ).copyWith(dragDevices: {...PointerDeviceKind.values}..remove(PointerDeviceKind.unknown)),
    child: child,
  );
}

/// A pointing hand over [GestureDetector]s that do something when clicked
/// (`GestureDetector(onTap: …).clickable`).
extension Clickable on GestureDetector {
  Widget get clickable {
    final on = onTap != null || onTapDown != null || onTapUp != null || onSecondaryTap != null;
    // Always there (only the cursor changes), so switching the tap on and
    // off never rebuilds what's inside; keyed like the detector, so lists
    // still match their items by key.
    final k = key;
    return MouseRegion(
      key: k == null ? null : _ClickKey(k),
      opaque: false,
      cursor: on ? SystemMouseCursors.click : MouseCursor.defer,
      child: this,
    );
  }
}

/// What something that's only a picture says to a screen reader.
extension Named on Widget {
  Widget named(String name) => Semantics(button: true, label: name, child: this);
}

/// Cards (and tiles) in your hand: [HoverLift] while they can be played or
/// picked (`GestureDetector(onTap: …).lifts`): up a little under a mouse,
/// down a little under a press.
extension Lifts on GestureDetector {
  Widget get lifts => liftsAt(null, 0);

  /// [lifts], and card [index] of the hand rises the same way while the
  /// keyboard's [focus] is on it.
  Widget liftsAt(HandFocus? focus, int index) {
    final k = key;
    return HoverLift(
      key: k == null ? null : _ClickKey(k),
      enabled: onTap != null,
      press: 3,
      alone: true,
      focus: focus,
      index: index,
      child: this,
    );
  }

  /// Tiles (home's games, the lounge, tables): a smaller rise, a touch bigger.
  Widget get tileLift {
    final k = key;
    return HoverLift(
      key: k == null ? null : _ClickKey(k),
      enabled: onTap != null,
      lift: 3,
      scale: 1.02,
      child: this,
    );
  }
}

/// [Clickable]'s key: the detector's, wrapped (finders by key still find
/// just the detector).
class _ClickKey extends LocalKey {
  const _ClickKey(this.inner);

  final Key inner;

  @override
  bool operator ==(Object other) => other is _ClickKey && other.inner == inner;

  @override
  int get hashCode => Object.hash(_ClickKey, inner);
}

/// Lifts [child] a little while a mouse is over it (cards in your hand,
/// home's tiles), with a pointing hand, and sinks it by [press] while it's
/// held down (a finger too). Touch never hovers: nothing sticks on a
/// phone. Off when [enabled] is false. Only a transform: nothing round it
/// moves, and where the mouse counts as "over" stays put, so a card can't
/// rise out from under the pointer. Inside a [HandFan] the lifted card
/// also comes to the front.
class HoverLift extends StatefulWidget {
  const HoverLift({
    super.key,
    required this.child,
    this.enabled = true,
    this.lift = 8,
    this.scale = 1,
    this.press = 0,
    this.alone = false,
    this.focus,
    this.index = 0,
  });

  final Widget child;
  final bool enabled;

  /// How far it rises, and how much it grows.
  final double lift, scale;

  /// How far it sinks while pressed.
  final double press;

  /// Whatever lies under it is left alone (cards in a fan: only the one
  /// on top under the pointer lifts and takes the press, not also the
  /// cards its edge covers).
  final bool alone;

  /// The keyboard's place in the hand: lifted as if hovered while it's on
  /// [index].
  final HandFocus? focus;
  final int index;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  var _over = false, _down = false, _focused = false;
  ValueNotifier<RenderObject?>? _front;

  /// What the fan was last told is in front (this card), if it was.
  RenderObject? _shown;

  bool get _up => (_over || _focused) && widget.enabled;

  @override
  void initState() {
    super.initState();
    widget.focus?.addListener(_refocus);
    _focused = widget.focus?.at == widget.index;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _front = context.getInheritedWidgetOfExactType<_FanScope>()?.front;
  }

  @override
  void didUpdateWidget(HoverLift old) {
    super.didUpdateWidget(old);
    if (old.focus != widget.focus) {
      old.focus?.removeListener(_refocus);
      widget.focus?.addListener(_refocus);
    }
    _focused = widget.focus?.at == widget.index;
    if (!widget.enabled) _down = false;
    // After this build: the fan may be mid-layout (it builds its cards
    // there), and it only needs to paint again.
    if (_front != null && _up != (_shown != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show();
      });
    }
  }

  @override
  void dispose() {
    widget.focus?.removeListener(_refocus);
    _hide();
    super.dispose();
  }

  void _refocus() {
    final on = widget.focus?.at == widget.index;
    if (on == _focused) return;
    setState(() => _focused = on);
    _show();
  }

  /// Tells the fan which card is in front.
  void _show() {
    if (_front == null) return;
    if (_up) {
      _front!.value = _shown = context.findRenderObject();
    } else {
      _hide();
    }
  }

  void _hide() {
    if (_shown != null && _front?.value == _shown) _front!.value = null;
    _shown = null;
  }

  void _hover(bool over) {
    setState(() => _over = over);
    _show();
  }

  void _press(bool down) {
    if (widget.press == 0 || down == _down || (down && !widget.enabled)) return;
    setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      opaque: widget.alone,
      hitTestBehavior: HitTestBehavior.deferToChild,
      cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (e) => _hover(true),
      onExit: (e) => _hover(false),
      child: Listener(
        onPointerDown: (e) => _press(true),
        onPointerUp: (e) => _press(false),
        onPointerCancel: (e) => _press(false),
        child: TweenAnimationBuilder<Offset>(
          // dx: how lifted, dy: how pressed.
          tween: Tween(end: Offset(_up ? 1 : 0, _down ? 1 : 0)),
          duration: Motion.of(Motion.fast),
          curve: Motion.ease,
          child: widget.child,
          // Always the same two transforms (at rest they're no-ops that add
          // no layer): switching to and from a bare child rebuilt the whole
          // tile (tile art, faces, text) on every hover in and out.
          builder: (context, t, child) => Transform.translate(
            offset: Offset(0, widget.press * t.dy - widget.lift * t.dx),
            child: Transform.scale(scale: 1 + (widget.scale - 1) * t.dx, child: child),
          ),
        ),
      ),
    );
  }
}

/// The [Stack] a hand of overlapping cards sits in: the card a mouse (or
/// the keyboard) has lifted is drawn over the others, so its rank shows,
/// while clicks still land where the cards rest (the pointer can walk
/// along the fan one card at a time). Only this stack repaints.
class HandFan extends StatefulWidget {
  const HandFan({super.key, required this.children});

  final List<Widget> children;

  @override
  State<HandFan> createState() => _HandFanState();
}

class _HandFanState extends State<HandFan> {
  final _front = ValueNotifier<RenderObject?>(null);

  @override
  void dispose() {
    _front.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FanScope(
    front: _front,
    child: _FanStack(front: _front, children: widget.children),
  );
}

class _FanScope extends InheritedWidget {
  const _FanScope({required this.front, required super.child});

  final ValueNotifier<RenderObject?> front;

  @override
  bool updateShouldNotify(_FanScope old) => old.front != front;
}

class _FanStack extends Stack {
  const _FanStack({required this.front, super.children}) : super(clipBehavior: Clip.none);

  final ValueNotifier<RenderObject?> front;

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderFan(
    front,
    alignment: alignment,
    textDirection: textDirection ?? Directionality.maybeOf(context),
    fit: fit,
    clipBehavior: clipBehavior,
  );
}

class _RenderFan extends RenderStack {
  _RenderFan(this.front, {super.alignment, super.textDirection, super.fit, super.clipBehavior});

  final ValueNotifier<RenderObject?> front;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    front.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    front.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paintStack(PaintingContext context, Offset offset) {
    // Which of the cards holds the lifted one.
    RenderObject? top = front.value;
    if (top != null && !top.attached) top = null;
    while (top != null && top.parent != this) {
      top = top.parent;
    }
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child != top) context.paintChild(child, (child.parentData! as StackParentData).offset + offset);
    }
    if (top is RenderBox) context.paintChild(top, (top.parentData! as StackParentData).offset + offset);
  }
}

/// Where the keyboard is in your hand: ← → walk along the cards you can
/// play or pick (the one it's on lifts as if hovered, [Lifts.liftsAt]),
/// Enter / Space do what a click on it does.
class HandFocus extends ChangeNotifier {
  /// The card it's on (its place in the hand), if any.
  int? get at => _at;
  int? _at;

  void clear() {
    if (_at == null) return;
    _at = null;
    notifyListeners();
  }

  /// The card it's on, if that's one of [taps]' live ones.
  int? on(List<VoidCallback?> taps) {
    final i = _at;
    return i != null && i < taps.length && taps[i] != null ? i : null;
  }

  /// Along to the next card with a tap in [taps] ([by] 1: right, -1: left),
  /// round the ends; the first press starts at that end of the hand.
  void move(int by, List<VoidCallback?> taps) {
    final n = taps.length;
    var i = _at == null || _at! >= n ? (by > 0 ? -1 : n) : _at!;
    for (var k = 0; k < n; k++) {
      i = (i + by) % n;
      if (taps[i] != null) {
        if (i == _at) return;
        _at = i;
        notifyListeners();
        return;
      }
    }
  }

  /// The keys for a hand whose cards (left to right) do [taps] when
  /// clicked (null: not now). [keep] the place after Enter / Space (hands
  /// you pick several cards from). [enter]: what Enter does while the
  /// keyboard isn't on a card.
  Map<LogicalKeyboardKey, VoidCallback?> keys(
    List<VoidCallback?> taps, {
    bool keep = false,
    VoidCallback? enter,
  }) {
    final any = taps.any((t) => t != null);
    // Nothing to play any more (your turn's over): it lets go, so the next
    // turn doesn't start with a card already up.
    if (!any && _at != null) scheduleMicrotask(clear);
    // Where it is gets read when the key is pressed: walking along the
    // hand doesn't rebuild the screen that holds these.
    void go([VoidCallback? otherwise]) {
      final i = on(taps);
      if (i == null) return otherwise?.call();
      if (!keep) clear();
      taps[i]!();
    }

    return {
      LogicalKeyboardKey.arrowLeft: any ? () => move(-1, taps) : null,
      LogicalKeyboardKey.arrowRight: any ? () => move(1, taps) : null,
      LogicalKeyboardKey.space: any ? go : null,
      LogicalKeyboardKey.enter: any || enter != null ? () => go(enter) : null,
    };
  }
}

/// Keyboard shortcuts for a game screen (a desktop's keyboard, a tablet's):
/// [keys] maps a key to what it does; a null action means not now. Only
/// plain keys (no Ctrl / Cmd / Alt, so the browser's own stay), never while
/// typing in a text field, and only while this screen is on top (a sheet or
/// dialog over it takes the keys).
class GameKeys extends StatelessWidget {
  const GameKeys({super.key, required this.keys, required this.child});

  final Map<LogicalKeyboardKey, VoidCallback?> keys;
  final Widget child;

  /// The digit keys 1–9 (top row and keypad), in order.
  static const digits = [
    [LogicalKeyboardKey.digit1, LogicalKeyboardKey.numpad1],
    [LogicalKeyboardKey.digit2, LogicalKeyboardKey.numpad2],
    [LogicalKeyboardKey.digit3, LogicalKeyboardKey.numpad3],
    [LogicalKeyboardKey.digit4, LogicalKeyboardKey.numpad4],
    [LogicalKeyboardKey.digit5, LogicalKeyboardKey.numpad5],
    [LogicalKeyboardKey.digit6, LogicalKeyboardKey.numpad6],
    [LogicalKeyboardKey.digit7, LogicalKeyboardKey.numpad7],
    [LogicalKeyboardKey.digit8, LogicalKeyboardKey.numpad8],
    [LogicalKeyboardKey.digit9, LogicalKeyboardKey.numpad9],
  ];

  /// Keys 1.. for [actions] (the first is 1).
  static Map<LogicalKeyboardKey, VoidCallback?> numbered(List<VoidCallback?> actions) => {
    for (final (i, a) in actions.take(digits.length).indexed)
      for (final k in digits[i]) k: a,
  };

  static bool get _typing {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return false;
    return focused.widget is EditableText || focused.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = HardwareKeyboard.instance;
    if (k.isControlPressed || k.isMetaPressed || k.isAltPressed || _typing) return KeyEventResult.ignored;
    final action = keys[e.logicalKey];
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(autofocus: true, canRequestFocus: true, skipTraversal: true, onKeyEvent: _onKey, child: child);
}

/// Scrolling the mouse wheel over [child] (no shift): up calls [onUp], down
/// [onDown]. For amounts (the poker raise, stakes), not lists.
class WheelStep extends StatelessWidget {
  const WheelStep({super.key, required this.child, this.onUp, this.onDown});

  final Widget child;
  final VoidCallback? onUp, onDown;

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (e) {
      if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
      // Claimed, so a list round it doesn't scroll as well.
      GestureBinding.instance.pointerSignalResolver.register(e, (e) {
        final s = e as PointerScrollEvent;
        (s.scrollDelta.dy < 0 ? onUp : onDown)?.call();
      });
    },
    child: child,
  );
}
