import 'package:flutter/material.dart';

import 'toon.dart';

/// One line of a right-click menu. A null [onTap] greys it out.
class ContextItem {
  const ContextItem(this.label, {this.icon, this.onTap, this.danger = false, this.key});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  /// Red (Remove, Leave…).
  final bool danger;
  final Key? key;
}

/// A menu in Duel's look at [position] (global), for a right click. The
/// picked item runs once the menu has closed.
Future<void> showContextMenuAt(BuildContext context, Offset position, List<ContextItem> items) async {
  if (items.isEmpty) return;
  final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
  final at = overlay.globalToLocal(position);
  final picked = await showMenu<int>(
    context: context,
    // Opening rightwards and down from the pointer, like a desktop's menus
    // (equal left and right make showMenu follow the text direction; it
    // keeps the menu on screen by itself).
    position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, overlay.size.height - at.dy),
    color: Toon.card,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    menuPadding: const EdgeInsets.symmetric(vertical: 4),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: Toon.ink, width: Toon.outline),
    ),
    items: [
      for (final (i, item) in items.indexed)
        PopupMenuItem<int>(
          key: item.key,
          value: i,
          enabled: item.onTap != null,
          height: 40,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.icon != null) ...[
                Icon(
                  item.icon,
                  size: 20,
                  color: item.onTap == null ? Toon.muted : (item.danger ? Toon.red : Toon.fg),
                ),
                const SizedBox(width: 10),
              ],
              Text(
                item.label,
                style: Toon.text(
                  16,
                  color: item.onTap == null ? Toon.muted : (item.danger ? Toon.red : Toon.fg),
                ),
              ),
            ],
          ),
        ),
    ],
  );
  if (picked != null) items[picked].onTap?.call();
}

/// Right-clicking [child] (a mouse) opens a menu of [items] (built when
/// clicked, so it's always up to date). Taps and touch are untouched.
class ContextMenuRegion extends StatelessWidget {
  const ContextMenuRegion({super.key, required this.items, required this.child});

  final List<ContextItem> Function() items;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.translucent,
    onSecondaryTapUp: (d) => showContextMenuAt(context, d.globalPosition, items()),
    child: child,
  );
}
