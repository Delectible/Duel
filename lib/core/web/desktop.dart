import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

/// Cards in your hand: [HoverLift] while they can be played
/// (`GestureDetector(onTap: …).lifts`).
extension Lifts on GestureDetector {
  Widget get lifts {
    final k = key;
    return HoverLift(key: k == null ? null : _ClickKey(k), enabled: onTap != null, child: this);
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
/// home's tiles), with a pointing hand. Touch never hovers: phones are
/// unchanged. Off when [enabled] is false.
class HoverLift extends StatefulWidget {
  const HoverLift({super.key, required this.child, this.enabled = true, this.lift = 8, this.scale = 1});

  final Widget child;
  final bool enabled;

  /// How far it rises, and how much it grows.
  final double lift, scale;

  @override
  State<HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<HoverLift> {
  var _over = false;

  @override
  Widget build(BuildContext context) {
    final up = _over && widget.enabled;
    return MouseRegion(
      opaque: false,
      cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (e) => setState(() => _over = true),
      onExit: (e) => setState(() => _over = false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: up ? 1 : 0),
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
        // Always the same two transforms (at rest they're no-ops that add
        // no layer): switching to and from a bare child rebuilt the whole
        // tile (tile art, faces, text) on every hover in and out.
        builder: (context, t, child) => Transform.translate(
          offset: Offset(0, -widget.lift * t),
          child: Transform.scale(scale: 1 + (widget.scale - 1) * t, child: child),
        ),
      ),
    );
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
