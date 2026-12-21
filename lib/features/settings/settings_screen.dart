import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/stake.dart';
import '../../core/online/screen_kind.dart';
import '../../core/app_info.dart';
import '../../core/debug/perf.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../home/home_screen.dart';
import '../friends/link_device.dart';
import 'sound_controls.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    return Scaffold(
      body: SplitPage(
        left: [
          Row(
            children: [
              ToonButton(
                color: Toon.card,
                padding: const EdgeInsets.all(8),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).pop(),
                child: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 12),
              Text('Settings', style: Toon.text(26, weight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 20),
          Text('Look', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final t in ThemeChoice.values) ...[
                if (t != ThemeChoice.values.first) const SizedBox(width: 8),
                Expanded(
                  child: ToonButton(
                    key: Key('theme ${t.name}'),
                    color: account.theme == t ? Toon.yellow : Toon.card,
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    onPressed: () => account.theme = t,
                    child: Column(
                      children: [
                        Icon(switch (t) {
                          ThemeChoice.system => Icons.brightness_auto_rounded,
                          ThemeChoice.light => Icons.light_mode_rounded,
                          ThemeChoice.dark => Icons.dark_mode_rounded,
                        }),
                        const SizedBox(height: 2),
                        FittedBox(
                          child: Text(
                            // "Match computer" in a desktop browser.
                            t == ThemeChoice.system ? 'Match ${ScreenKind.here.noun}' : t.label,
                            style: Toon.text(
                              15,
                              color: Toon.on(account.theme == t ? Toon.yellow : Toon.card),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          SoundControls(account: account),
          const SizedBox(height: 16),
          Text("Hold'em", style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          ToonButton(
            key: const Key('poker odds'),
            color: account.pokerOdds ? Toon.yellow : Toon.card,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onPressed: () => account.pokerOdds = !account.pokerOdds,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Odds, outs and your hand',
                    textAlign: TextAlign.start,
                    style: Toon.text(16, color: Toon.on(account.pokerOdds ? Toon.yellow : Toon.card)),
                  ),
                ),
                Text(
                  account.pokerOdds ? 'On' : 'Off',
                  style: Toon.text(
                    16,
                    weight: FontWeight.w700,
                    color: Toon.on(account.pokerOdds ? Toon.yellow : Toon.card),
                  ),
                ),
              ],
            ),
          ),
          Text(
            'What a call costs against the pot, the cards that would help you, your chance when all in, and '
            'what your hand is. Off: you\'re on your own (the hands chart is still there).',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 16),
          // A desktop browser: carry on while the tab is hidden.
          if (Desktop.browser) ...[
            Text('In the background', style: Toon.text(18, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            ToonButton(
              key: const Key('keep playing'),
              color: account.keepPlaying ? Toon.yellow : Toon.card,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onPressed: () => account.keepPlaying = !account.keepPlaying,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Keep playing in the background',
                      textAlign: TextAlign.start,
                      style: Toon.text(16, color: Toon.on(account.keepPlaying ? Toon.yellow : Toon.card)),
                    ),
                  ),
                  Text(
                    account.keepPlaying ? 'On' : 'Off',
                    style: Toon.text(
                      16,
                      weight: FontWeight.w700,
                      color: Toon.on(account.keepPlaying ? Toon.yellow : Toon.card),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              'Music, sounds and bot games carry on when Duel\'s tab is hidden or minimised. Online, a bot '
              'holds your seat after 10 seconds until you\'re back. Off: everything pauses.',
              style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 16),
          ],
        ],
        right: [
          Text('Money shown as', style: Toon.text(18, weight: FontWeight.w700)),
          Text(
            'Display only: one pip is one dollar, one euro, one yen.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 8),
          for (final c in CurrencyChoice.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToonButton(
                key: Key('currency ${c.name}'),
                color: account.currency == c ? Toon.yellow : Toon.card,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onPressed: () => account.currency = c,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c == CurrencyChoice.pips ? 'Pips (Duel’s own)' : c.label,
                        textAlign: TextAlign.start,
                        style: Toon.text(16, color: Toon.on(account.currency == c ? Toon.yellow : Toon.card)),
                      ),
                    ),
                    Text(
                      c.format(1240),
                      style: Toon.text(
                        16,
                        weight: FontWeight.w700,
                        color: Toon.on(account.currency == c ? Toon.yellow : Toon.card),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
        // Upright these come after the currencies; on its side, under Look.
        after: [
          const SizedBox(height: 8),
          // Online only: linking devices, your devices.
          const DeviceButtons(),
          // The browser: turning on its notifications.
          const WebPushButton(),
          Text('How money works', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          const StakeRules(),
          const SizedBox(height: 16),
          // Hidden: the debug menu (and the moderator's desk): hold About
          // 3 s, or right-click it twice.
          DebugDoor(
            key: const Key('debug door'),
            onOpen: () => showDebugSheet(context),
            child: Builder(
              builder: (context) => ToonButton(
                key: const Key('about'),
                color: Toon.card,
                onPressed: () {
                  final door = context.findAncestorStateOfType<DebugDoorState>();
                  if (door != null && door.held) {
                    door.held = false;
                    return;
                  }
                  showAboutSheet(context);
                },
                child: const Text('About ${AppInfo.name} ${AppInfo.version}'),
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
