import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sound/sound.dart';
import 'toon.dart';

/// One line of a menu. A null [onTap] greys it out.
class ContextItem {
  const ContextItem(
    this.label, {
    this.icon,
    this.leading,
    this.note,
    this.trailing,
    this.selected,
    this.onTap,
    this.danger = false,
    this.key,
  });

  final String label;
  final IconData? icon;

  /// A picture instead of [icon] (a track's record).
  final Widget? leading;

  /// A quiet second line.
  final String? note;

  /// At the end of the line (a price, a lock).
  final Widget? trailing;

  /// For a list you choose from: whether this is the one that's on (yellow,
  /// ticked). Null when picking it chooses nothing.
  final bool? selected;
  final VoidCallback? onTap;

  /// Red (Remove, Leave…).
  final bool danger;
  final Key? key;
}

/// A menu in Duel's look at [position] (global), for a right click. The
/// picked item runs as the menu starts to go.
Future<void> showContextMenuAt(BuildContext context, Offset position, List<ContextItem> items) =>
    _show(context, position & Size.zero, items);

/// The same menu under (or, with no room there, over) the widget [context]
/// belongs to. [matchWidth]: as wide as it, for a drop-down.
Future<void> showMenuBy(BuildContext context, List<ContextItem> items, {bool matchWidth = false}) {
  final box = context.findRenderObject()! as RenderBox;
  final anchor = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
  return _show(context, anchor, items, matchWidth: matchWidth);
}

Future<void> _show(
  BuildContext context,
  Rect anchor,
  List<ContextItem> items, {
  bool matchWidth = false,
}) async {
  if (items.isEmpty) return;
  final overlay = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final at = MatrixUtils.transformRect(Matrix4.inverted(overlay.getTransformTo(null)), anchor);
  final picked = await Navigator.of(context).push(_MenuRoute(at, items, matchWidth));
  picked?.onTap?.call();
}

/// Every ⋮ button: opens [items] (built when tapped) beside itself.
class MoreButton extends StatelessWidget {
  const MoreButton({super.key, required this.items});

  final List<ContextItem> Function() items;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'More',
    color: Toon.fg,
    icon: const Icon(Icons.more_vert_rounded),
    onPressed: () => unawaited(showMenuBy(context, items())),
  );
}

/// Right-clicking [child] (a mouse) opens a menu of [items] (built when
/// clicked, so it's always up to date). Taps and touch are untouched.
class ContextMenuRegion extends StatelessWidget {
  const ContextMenuRegion({super.key, required this.items, required this.child});

  final List<ContextItem> Function() items;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    // (A right click is a mouse's: nothing here for a screen reader to press.)
    excludeFromSemantics: true,
    behavior: HitTestBehavior.translucent,
    onSecondaryTapUp: (d) => unawaited(showContextMenuAt(context, d.globalPosition, items())),
    child: child,
  );
}

/// The one menu. Flutter's own (`MenuAnchor`, `showMenu`) place the menu
/// again on every frame it grows, so near an edge it jumps while it opens.
/// This one is laid out whole and placed once; opening only uncovers it.
class _MenuRoute extends PopupRoute<ContextItem> {
  _MenuRoute(this.anchor, this.items, this.matchWidth);

  final Rect anchor;
  final List<ContextItem> items;
  final bool matchWidth;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => 'Close the menu';
  @override
  Duration get transitionDuration => Motion.of(Motion.normal);
  @override
  Duration get reverseTransitionDuration => Motion.of(Motion.fast);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> _) =>
      _Menu(route: this, animation: animation);
}

/// Where the menu went, known once it's laid out and read when it's drawn.
class _Side {
  var up = false;
}

class _Menu extends StatefulWidget {
  const _Menu({required this.route, required this.animation});

  final _MenuRoute route;
  final Animation<double> animation;

  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> {
  static const _pad = 6.0;
  final _side = _Side();
  ContextItem? _picked;
  Size? _screen;
  ScrollController? _scroll;
  late final _fade = CurvedAnimation(
    parent: widget.animation,
    curve: const Interval(0, 0.3),
    reverseCurve: Curves.linear,
  );

  double get _row => widget.route.items.any((i) => i.note != null) ? 52 : 44;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Turned or resized: what it hung from has moved.
    final now = MediaQuery.sizeOf(context);
    if (_screen != null && _screen != now) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.route.isActive) widget.route.navigator?.removeRoute(widget.route);
      });
    }
    _screen = now;
  }

  @override
  void dispose() {
    _fade.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  void _pick(ContextItem item) {
    if (_picked != null || !widget.route.isCurrent) return;
    Sound.play(Sfx.tap, gain: 0.5);
    // The tick moves at once: the menu never leaves showing the old choice.
    setState(() => _picked = item);
    Navigator.of(context).pop(item);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final media = MediaQuery.of(context);
    final inset = media.padding + EdgeInsets.only(bottom: media.viewInsets.bottom) + const EdgeInsets.all(8);
    final place = _Place(route.anchor, inset, route.matchWidth, _side);
    final tall = place.getConstraintsForChild(BoxConstraints.tight(media.size)).maxHeight;
    return CustomSingleChildLayout(
      delegate: place,
      child: FadeTransition(
        opacity: _fade,
        child: CustomPaint(
          painter: _BoxPainter(widget.animation, _side, Toon.box(Toon.card, radius: 14, shadow: 3)),
          child: ClipRRect(
            clipper: _BoxClipper(widget.animation, _side),
            child: Material(
              type: MaterialType.transparency,
              child: Shortcuts(
                shortcuts: const {
                  SingleActivator(LogicalKeyboardKey.arrowDown): NextFocusIntent(),
                  SingleActivator(LogicalKeyboardKey.arrowUp): PreviousFocusIntent(),
                },
                child: Padding(
                  padding: const EdgeInsets.all(Toon.outline),
                  child: SingleChildScrollView(
                    // Opens with what's on in view.
                    controller: _scroll ??= ScrollController(
                      initialScrollOffset: _start(tall - Toon.outline * 2),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: _pad),
                    child: IntrinsicWidth(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [for (final item in route.items) _line(item)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _start(double height) {
    final items = widget.route.items;
    final on = items.indexWhere((i) => i.selected ?? false);
    final spare = items.length * _row + _pad * 2 - height;
    return on < 0 || spare <= 0 ? 0 : (_pad + (on + 0.5) * _row - height / 2).clamp(0.0, spare);
  }

  Widget _line(ContextItem item) {
    final picked = _picked;
    final on = picked?.selected != null ? item == picked : item.selected ?? false;
    final color = item.onTap == null
        ? Toon.muted
        : on
        ? Toon.on(Toon.yellow)
        : item.danger
        ? Toon.red
        : Toon.fg;
    return Semantics(
      key: item.key,
      button: true,
      enabled: item.onTap != null,
      selected: item.selected,
      child: Material(
        color: on ? Toon.yellow : Colors.transparent,
        child: InkWell(
          onTap: item.onTap == null ? null : () => _pick(item),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: _row),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  if (item.leading ?? (item.icon == null ? null : Icon(item.icon, size: 20, color: color))
                      case final Widget w) ...[
                    w,
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(item.label, style: Toon.text(16, color: color)),
                        if (item.note != null)
                          Text(
                            item.note!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Toon.text(12, weight: FontWeight.w600, color: on ? color : Toon.muted),
                          ),
                      ],
                    ),
                  ),
                  if (on || item.trailing != null) ...[
                    const SizedBox(width: 8),
                    if (on) Icon(Icons.check_rounded, color: color) else item.trailing!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Under the anchor when the whole menu fits there, else on the roomier
/// side; decided once, from its full size.
class _Place extends SingleChildLayoutDelegate {
  _Place(this.anchor, this.inset, this.matchWidth, this.side);

  final Rect anchor;
  final EdgeInsets inset;
  final bool matchWidth;
  final _Side side;

  double get _gap => anchor.isEmpty ? 0 : 6;
  double _below(Size s) => s.height - inset.bottom - anchor.bottom - _gap;
  double get _above => anchor.top - _gap - inset.top;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints box) {
    final screen = box.biggest;
    final wide = max(0.0, screen.width - inset.horizontal);
    final tall = max(0.0, screen.height - inset.vertical);
    return BoxConstraints(
      minWidth: matchWidth ? min(anchor.width, wide) : 0,
      maxWidth: min(matchWidth ? anchor.width : 340, wide),
      // Pinched between both edges (a short screen): over the anchor.
      // A drop-down leaves some of the page to tap on.
      maxHeight: min(
        tall,
        max(min(max(_below(screen), _above), matchWidth ? screen.height * 0.6 : double.infinity), 240),
      ),
    );
  }

  @override
  Offset getPositionForChild(Size screen, Size menu) {
    final below = _below(screen);
    side.up = menu.height > below && _above > below;
    final x = matchWidth || anchor.isEmpty || anchor.center.dx < screen.width / 2
        ? anchor.left
        : anchor.right - menu.width;
    final y = side.up ? anchor.top - _gap - menu.height : anchor.bottom + _gap;
    return Offset(
      x.clamp(inset.left, max(inset.left, screen.width - inset.right - menu.width)),
      y.clamp(inset.top, max(inset.top, screen.height - inset.bottom - menu.height)),
    );
  }

  @override
  bool shouldRelayout(_Place old) =>
      old.anchor != anchor || old.inset != inset || old.matchWidth != matchWidth;
}

/// How much of the menu is uncovered: from the button's side, whole when
/// it leaves (it only fades).
Rect _uncovered(Size size, Animation<double> animation, _Side side) {
  final leaving = animation.status == AnimationStatus.reverse;
  final h = leaving ? size.height : size.height * Motion.ease.transform(animation.value);
  return Rect.fromLTWH(0, side.up ? size.height - h : 0, size.width, h);
}

class _BoxPainter extends CustomPainter {
  _BoxPainter(this.animation, this.side, this.look) : super(repaint: animation);

  final Animation<double> animation;
  final _Side side;
  final BoxDecoration look;

  @override
  void paint(Canvas canvas, Size size) {
    final r = _uncovered(size, animation, side);
    // Too short for its corners yet.
    if (r.height < 28) return;
    final painter = look.createBoxPainter();
    painter.paint(canvas, r.topLeft, ImageConfiguration(size: r.size));
    painter.dispose();
  }

  @override
  bool shouldRepaint(_BoxPainter old) => old.look != look || old.animation != animation;
}

class _BoxClipper extends CustomClipper<RRect> {
  _BoxClipper(this.animation, this.side) : super(reclip: animation);

  final Animation<double> animation;
  final _Side side;

  @override
  RRect getClip(Size size) {
    final r = _uncovered(size, animation, side);
    if (r.height < 28) return RRect.zero;
    return RRect.fromRectAndRadius(r.deflate(Toon.outline), const Radius.circular(14 - Toon.outline));
  }

  @override
  bool shouldReclip(_BoxClipper old) => old.animation != animation;
}
