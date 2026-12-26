import 'package:flutter/material.dart';

import '../theme/toon.dart';
import 'screen_kind.dart';
import '../web/desktop.dart';

/// Online or Local, for the tables that come both ways (Cash Games,
/// Blackjack): a little switch beside the page's name. Green with a globe
/// when it's the shared tables, grey with this device when it's its own.
class WhereSwitch extends StatelessWidget {
  const WhereSwitch({super.key, required this.online, required this.onChanged});

  final bool online;
  final ValueChanged<bool> onChanged;

  static const _w = 58.0, _h = 32.0;

  @override
  Widget build(BuildContext context) {
    final d = Motion.of(Motion.normal);
    return Tooltip(
      message: online
          ? 'Online: tables shared with everyone. ${Desktop.words('Tap')} to play on this ${ScreenKind.here.noun}.'
          : 'Local: tables on this ${ScreenKind.here.noun} only. ${Desktop.words('Tap')} for the shared ones.',
      child: Semantics(
        toggled: online,
        label: 'Online tables',
        child: Tappable(
          // (Named for where a tap takes you.)
          key: Key('where ${online ? 'local' : 'online'}'),
          radius: _h / 2,
          onTap: () {
            Haptics.tick();
            onChanged(!online);
          },
          child: Padding(
            // Easier to hit than it looks.
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: AnimatedContainer(
              duration: d,
              curve: Motion.ease,
              width: _w,
              height: _h,
              decoration: BoxDecoration(
                color: online ? Toon.green : const Color(0xFF7C8293),
                borderRadius: BorderRadius.circular(_h / 2),
                border: Border.all(color: Toon.inkLight, width: 2.5),
              ),
              child: AnimatedAlign(
                duration: d,
                curve: Motion.ease,
                alignment: Alignment(online ? 1 : -1, 0),
                child: Container(
                  width: _h - 5,
                  height: _h - 5,
                  decoration: BoxDecoration(
                    color: Toon.cardFace,
                    shape: BoxShape.circle,
                    border: Border.all(color: Toon.inkLight, width: 2),
                  ),
                  child: AnimatedSwitcher(
                    duration: d,
                    child: Icon(
                      online ? Icons.public_rounded : ScreenKind.here.icon,
                      key: ValueKey(online),
                      size: 17,
                      color: online ? const Color(0xFF23804A) : const Color(0xFF5B6070),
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
}
