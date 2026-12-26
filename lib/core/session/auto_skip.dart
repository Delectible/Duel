import 'dart:math';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../theme/toon.dart';

/// Auto Skip: the bots play their turns quickly, in every game against
/// them, until you switch it off again ([Account.autoSkip]). Your own
/// turns, the deals and the results keep their time.
abstract final class AutoSkip {
  static bool on = false;

  /// A wait of [ms] in a bot's turn, at the speed that's on. [keep]: how
  /// much of it stays (a finished trick stays up longer than a thought).
  static int ms(int ms, {double keep = 0.2}) => on ? min(ms, 80 + (ms * keep).round()) : ms;

  /// How long a bot's thrown dice tumble (normally [full]).
  static int dice(int full) => on ? min(full, 480) : full;

  /// Whether it's on, for a widget that follows it.
  static bool shown(BuildContext context) => AccountScope.maybeOf(context)?.autoSkip ?? false;

  static void set(BuildContext context, bool v) {
    on = v;
    AccountScope.read(context).autoSkip = v;
  }
}

/// The switch as a button, for games with a Skip button: a little red
/// "Auto Skip" beside it, and "Stop Skipping" in its place once it's on.
class AutoSkipButton extends StatelessWidget {
  const AutoSkipButton({super.key, this.onChanged, this.size = 14});

  /// After switching (to hurry the bot that's thinking right now).
  final ValueChanged<bool>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    final on = AutoSkip.shown(context);
    return ToonButton(
      key: const Key('auto skip'),
      color: Toon.red,
      radius: 14,
      padding: EdgeInsets.symmetric(horizontal: size - 4, vertical: size - 8),
      tooltip: on ? 'Bots take their time again' : 'Always hurry the bots',
      onPressed: () {
        AutoSkip.set(context, !on);
        onChanged?.call(!on);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(on ? Icons.stop_rounded : Icons.fast_forward_rounded, size: size + 4),
          const SizedBox(width: 3),
          Text(on ? 'Stop Skipping' : 'Auto Skip', style: Toon.text(size, weight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// [table] with "Stop Skipping" on its corner while Auto Skip is on (the
/// bots' turns are too short then to catch a button that comes and goes).
class StopSkippingCorner extends StatelessWidget {
  const StopSkippingCorner({super.key, required this.show, required this.child});

  final bool show;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      if (show && AutoSkip.shown(context))
        const Positioned(right: 6, top: 2, child: AutoSkipButton(size: 12)),
    ],
  );
}

/// The same switch at the end of the commentary strip, for the games whose
/// bots have no Skip button.
class AutoSkipPill extends StatelessWidget {
  const AutoSkipPill({super.key});

  @override
  Widget build(BuildContext context) {
    final on = AutoSkip.shown(context);
    final color = on ? Toon.on(Toon.red) : Toon.red;
    return Tooltip(
      message: on ? 'Bots take their time again' : 'Always hurry the bots',
      child: Semantics(
        button: true,
        toggled: on,
        label: on ? 'Stop Skipping' : 'Auto Skip',
        excludeSemantics: true,
        child: GestureDetector(
          key: const Key('auto skip'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Haptics.tick();
            AutoSkip.set(context, !on);
          },
          child: Container(
            width: 54,
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 3),
            decoration: Toon.box(on ? Toon.red : Toon.cardFace, radius: 10, shadow: 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!on) Icon(Icons.fast_forward_rounded, size: 18, color: color),
                FittedBox(
                  child: Text(
                    on ? 'Stop\nSkipping' : 'Auto Skip',
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    style: Toon.text(on ? 11 : 10, weight: FontWeight.w700, color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
