import 'package:flutter/material.dart';

import '../../core/session/away.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';

/// "Are you still here?" over the whole app: an online game waited on you
/// a minute without a tap ([IdleWatch]). A bot holds your seat meanwhile;
/// "I'm here" hands it back.
class StillHere extends StatelessWidget {
  const StillHere({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: IdleWatch.prompt,
    // The app stays in the tree either way (a game keeps its state).
    builder: (context, asking, app) => Stack(
      fit: StackFit.expand,
      children: [
        app!,
        if (asking) ...[
          const ModalBarrier(color: Color(0x88000000), dismissible: false),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ToonBox(
                      key: const Key('still here card'),
                      color: Toon.paper,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Are you still here?',
                            textAlign: TextAlign.center,
                            style: Toon.text(22, weight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            Desktop.words(
                              'A bot is playing for you so nobody waits. Tap to take your seat back.',
                            ),
                            textAlign: TextAlign.center,
                            style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
                          ),
                          const SizedBox(height: 14),
                          const ToonButton(
                            key: Key('still here'),
                            color: Toon.green,
                            onPressed: IdleWatch.here,
                            child: Text("I'm here"),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
    child: child,
  );
}
