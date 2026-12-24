import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/stake.dart';
import '../../core/app_info.dart';
import '../../core/debug/developer.dart';
import '../../core/debug/perf.dart';
import '../../core/debug/performance_screen.dart';
import '../../core/online/party.dart';
import '../../core/legal.dart';
import '../../core/online/screen_kind.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../friends/backup.dart';
import '../friends/link_device.dart';
import '../friends/notifications_group.dart';
import '../home/home_screen.dart';
import '../moderator/moderator.dart';
import 'blocked_players.dart';
import 'sound_controls.dart';
import 'your_data.dart';

/// Settings: panels of rows (an icon, a name, its control), a choice shown
/// as segments with the pick gliding, at most one short line of help.
/// Every change takes effect as you make it.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// A phone or tablet's own app: it can vibrate.
  static bool get _vibrates =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    return Scaffold(
      body: SplitPage(
        left: [
          const PageHeader('Settings'),
          const SizedBox(height: Toon.gap20),
          SettingsGroup(
            title: 'Look',
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: ToonSegmented<ThemeChoice>(
                  values: ThemeChoice.values,
                  value: account.theme,
                  stacked: true,
                  keyOf: (t) => Key('theme ${t.name}'),
                  icon: (t) => switch (t) {
                    ThemeChoice.system => Icons.brightness_auto_rounded,
                    ThemeChoice.light => Icons.light_mode_rounded,
                    ThemeChoice.dark => Icons.dark_mode_rounded,
                  },
                  // "Match computer" in a desktop browser.
                  label: (t) => t == ThemeChoice.system ? 'Match ${ScreenKind.here.noun}' : t.label,
                  onChanged: (t) => account.theme = t,
                ),
              ),
              SettingsRow(
                icon: Icons.payments_rounded,
                tint: Toon.yellow,
                label: 'Money shown as',
                note: 'Display only.',
                // What your balance would look like.
                trailing: Text(
                  account.currency.format(1240),
                  key: const Key('currency sample'),
                  style: Toon.text(16, weight: FontWeight.w700),
                ),
                below: ToonSegmented<CurrencyChoice>(
                  values: CurrencyChoice.values,
                  value: account.currency,
                  keyOf: (c) => Key('currency ${c.name}'),
                  label: (c) => c == CurrencyChoice.pips ? 'Pips' : c.symbol,
                  onChanged: (c) => account.currency = c,
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Accessibility',
            children: [
              SettingsRow.toggle(
                switchKey: const Key('four colours'),
                icon: Icons.style_rounded,
                tint: Toon.blue,
                label: 'Four-colour deck',
                note: 'Clubs green, diamonds blue.',
                value: account.fourColours,
                onChanged: (v) => account.fourColours = v,
              ),
              SettingsRow.toggle(
                switchKey: const Key('marks'),
                icon: Icons.star_rounded,
                tint: Toon.yellow,
                label: 'Star on yellow discs',
                note: 'Tells the sides apart in Four in a Row.',
                value: account.marks,
                onChanged: (v) => account.marks = v,
              ),
              SettingsRow.toggle(
                switchKey: const Key('reduce motion'),
                icon: Icons.slow_motion_video_rounded,
                tint: Toon.purple,
                label: 'Reduce motion',
                note: 'Less sliding and easing in.',
                value: account.reduceMotion,
                onChanged: (v) => account.reduceMotion = v,
              ),
            ],
          ),
          SettingsGroup(
            title: 'Play',
            children: [
              if (_vibrates)
                SettingsRow.toggle(
                  switchKey: const Key('haptics'),
                  icon: Icons.vibration_rounded,
                  tint: Toon.teal,
                  label: 'Vibration',
                  note: 'A light tap as you press.',
                  value: account.haptics,
                  onChanged: (v) {
                    account.haptics = v;
                    // Feel it come on.
                    if (v) Haptics.confirm();
                  },
                ),
              SettingsRow.toggle(
                switchKey: const Key('poker odds'),
                icon: Icons.percent_rounded,
                tint: Toon.green,
                label: "Hold'em hints",
                note: 'Odds, outs and what your hand is.',
                value: account.pokerOdds,
                onChanged: (v) => account.pokerOdds = v,
              ),
              // Online: "your turn" notifications on this device. (Read,
              // not followed: Settings mustn't rebuild as the party changes.)
              if (PartyScope.read(context) != null)
                SettingsRow.toggle(
                  switchKey: const Key('turn push'),
                  icon: Icons.notifications_active_rounded,
                  tint: Toon.purple,
                  label: 'Your turn',
                  note: 'A notification when it’s your move in a party game and Duel isn’t open.',
                  value: account.turnPush,
                  onChanged: (v) => account.turnPush = v,
                ),
              // A desktop browser: carry on while the tab is hidden.
              if (Desktop.browser)
                SettingsRow.toggle(
                  switchKey: const Key('keep playing'),
                  icon: Icons.tab_rounded,
                  tint: Toon.blue,
                  label: 'Keep playing in the background',
                  note: 'With the tab hidden, music and bot games carry on; online, a bot holds your seat.',
                  value: account.keepPlaying,
                  onChanged: (v) => account.keepPlaying = v,
                ),
            ],
          ),
        ],
        right: [SoundControls(account: account)],
        // Upright these come last; on its side, under Play.
        after: [
          // Online only: linking devices, your devices.
          const DeviceButtons(),
          // Play Games / Game Center: the player's backup, achievements.
          const BackupGroup(),
          // A phone: whether it shows notifications, and a test.
          const NotificationsGroup(),
          // The browser: turning on its notifications.
          const WebPushButton(),
          // What Duel keeps about you, and deleting it.
          const YourDataGroup(more: [BlockedRow()]),
          SettingsGroup(
            title: 'About',
            children: [
              SettingsRow.link(
                key: const Key('how money works'),
                icon: Icons.savings_rounded,
                tint: Toon.yellow,
                label: 'How ${account.currency.noun == 'pips' ? 'pips work' : 'money works'}',
                onTap: () => showStakeRules(context),
              ),
              SettingsRow.link(
                key: const Key('terms'),
                icon: Icons.gavel_rounded,
                tint: Toon.purple,
                label: 'Terms of use',
                onTap: () => unawaited(Legal.open(Legal.termsUrl)),
              ),
              SettingsRow.link(
                key: const Key('privacy'),
                icon: Icons.shield_rounded,
                tint: Toon.green,
                label: 'Privacy policy',
                onTap: () => unawaited(Legal.open(Legal.privacyUrl)),
              ),
              SettingsRow.link(
                key: const Key('contact support'),
                icon: Icons.mail_rounded,
                tint: Toon.blue,
                label: 'Contact support',
                onTap: () => unawaited(Legal.contact()),
              ),
              // Hidden: Developer. Hold About 5 s, or right-click it twice.
              DeveloperDoor(
                key: const Key('debug door'),
                onOpen: (door) => unawaited(_unlock(door)),
                child: Builder(
                  builder: (context) => SettingsRow.link(
                    key: const Key('about'),
                    icon: Icons.info_rounded,
                    tint: Toon.card,
                    label: 'About ${AppInfo.name}',
                    value: AppInfo.version,
                    onTap: () {
                      final door = context.findAncestorStateOfType<DeveloperDoorState>();
                      if (door != null && door.held) {
                        door.held = false;
                        return;
                      }
                      showAboutSheet(context);
                    },
                  ),
                ),
              ),
            ],
          ),
          _DeveloperGroup(moderator: account.moderator),
          const SizedBox(height: Toon.gap8),
        ],
      ),
    );
  }

  static Future<void> _unlock(BuildContext context) async {
    final already = Developer.unlocked.value;
    Haptics.confirm();
    toonSnack(
      context,
      already ? 'Developer is already unlocked, below.' : 'Developer is unlocked, below.',
      icon: Icons.code_rounded,
    );
    unawaited(Developer.unlock());
    // Into view, once it's there: it's right under About.
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted) return;
    await Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: Motion.of(Motion.normal),
      curve: Motion.ease,
    );
  }
}

/// Under About: the moderators' desk for a moderator, and Debug and
/// Performance once this device is unlocked ([Developer]).
class _DeveloperGroup extends StatelessWidget {
  const _DeveloperGroup({required this.moderator});

  final bool moderator;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: Developer.unlocked,
    builder: (context, unlocked, _) => !unlocked && !moderator
        ? const SizedBox.shrink()
        : SettingsGroup(
            title: 'Developer',
            children: [
              if (moderator)
                SettingsRow.link(
                  key: const Key('developer moderation'),
                  icon: Icons.shield_rounded,
                  tint: Toon.purple,
                  label: 'Moderation',
                  onTap: () => unawaited(openModerator(context)),
                ),
              if (unlocked) ...[
                SettingsRow.link(
                  key: const Key('developer performance'),
                  icon: Icons.speed_rounded,
                  tint: Toon.green,
                  label: 'Performance',
                  onTap: () => Navigator.of(
                    context,
                  ).push(MaterialPageRoute<void>(builder: (_) => const PerformanceScreen())),
                ),
                SettingsRow.link(
                  key: const Key('developer debug'),
                  icon: Icons.bug_report_rounded,
                  tint: Toon.orange,
                  label: 'Debug',
                  onTap: () => unawaited(showDebugSheet(context)),
                ),
              ],
            ],
          ),
  );
}
