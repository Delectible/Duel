import 'package:flutter/material.dart';

import '../theme/toon.dart';

/// One quiet chip while an online game can't get through (offline, or the
/// server slow): never an error dialog mid-game. Goes by itself once calls
/// and live updates arrive again.
class Reconnecting extends StatelessWidget {
  const Reconnecting({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedOpacity(
      opacity: on ? 1 : 0,
      duration: const Duration(milliseconds: 250),
      child: Container(
        key: on ? const Key('reconnecting') : null,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: Toon.box(Toon.card, radius: 12, shadow: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2, color: Toon.muted),
            ),
            const SizedBox(width: 6),
            Text(
              'Reconnecting…',
              style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
            ),
          ],
        ),
      ),
    ),
  );
}

/// [Reconnecting] at the top of a game screen, under its top bar.
class ReconnectingBar extends StatelessWidget {
  const ReconnectingBar({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.only(top: 62),
        child: Center(child: Reconnecting(on: on)),
      ),
    ),
  );
}
