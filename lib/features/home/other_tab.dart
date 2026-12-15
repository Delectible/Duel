import 'package:flutter/material.dart';

import '../../core/theme/toon.dart';
import '../../core/web/web_page.dart';

/// The browser: Duel was opened in another tab since this one. That one
/// plays and saves; Use here brings Duel back to this tab.
class OtherTab extends StatelessWidget {
  const OtherTab({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Toon.paper,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: ToonBox(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.tab_rounded, size: 40),
                const SizedBox(height: 10),
                Text(
                  'Duel is open in another tab',
                  textAlign: TextAlign.center,
                  style: Toon.text(22, weight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'You can play in one tab at a time.',
                  textAlign: TextAlign.center,
                  style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
                ),
                const SizedBox(height: 16),
                ToonButton(
                  key: const Key('use here'),
                  color: Toon.yellow,
                  onPressed: WebPage.useHere,
                  child: Text('Use here', style: Toon.text(18)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
