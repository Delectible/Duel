import 'package:flutter/material.dart';

import '../../core/online/devices.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../party/lobby.dart';

/// Your devices in the app besides this one (null: offline, or none yet).
MyDevices? myDevices(BuildContext context) => Social.of(PartyScope.of(context))?.mine;

/// A phone, a browser or a tablet.
IconData deviceIcon(OtherDevice d) => d.browser
    ? Icons.language_rounded
    : d.tablet
    ? Icons.tablet_mac_rounded
    : d.platform == 'ios'
    ? Icons.phone_iphone_rounded
    : Icons.phone_android_rounded;

/// What another device is doing, in a few words ("Crazy Eights vs bots").
String deviceDoing(OtherDevice d, {SeatAt? at}) {
  final game = d.doing.game;
  return switch (d.doing.kind) {
    'bot' => '${gameName(game)} vs bots',
    'match' => '${gameName(game)} with your party',
    'cash' =>
      at != null && at.kind == 'cash' && at.id == d.doing.id ? 'Cash game at ${at.name}' : 'A cash game',
    'bj' => 'Blackjack',
    'party' => 'In your party',
    'home' => 'On the home screen',
    _ => 'Looking around',
  };
}

String _count(int n) => n == 1 ? '1 other device playing' : '$n other devices playing';

/// Home: "1 other device playing" with a phone / browser / tablet icon
/// each; tap for what each is doing. Nothing while no other device of
/// yours is in the app.
class OtherDevicesBanner extends StatelessWidget {
  const OtherDevicesBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final mine = myDevices(context);
    if (mine == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: mine,
      builder: (context, _) {
        final others = mine.others;
        if (others.isEmpty) return const SizedBox.shrink();
        final first = others.first;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: GestureDetector(
            onTap: () => showOtherDevices(context, mine),
            child: ToonBox(
              key: const Key('other devices'),
              color: Toon.card,
              shadow: 3,
              padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
              child: Row(
                children: [
                  for (final d in others.take(3)) ...[
                    Icon(deviceIcon(d), size: 22),
                    const SizedBox(width: 4),
                  ],
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_count(others.length), style: Toon.text(15, weight: FontWeight.w700)),
                        Text(
                          others.length == 1
                              ? '${first.label}: ${deviceDoing(first, at: mine.at)}'
                              : Desktop.words('Tap to see what each is doing'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            ),
          ).clickable,
        );
      },
    );
  }
}

/// In a game's top bar: the other devices' icons, small (tap for more).
/// Nothing while no other device of yours is in the app.
class OtherDevicesChip extends StatelessWidget {
  const OtherDevicesChip({super.key});

  @override
  Widget build(BuildContext context) {
    final mine = myDevices(context);
    if (mine == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: mine,
      builder: (context, _) {
        final others = mine.others;
        if (others.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Tooltip(
            message: _count(others.length),
            child: GestureDetector(
              key: const Key('other devices chip'),
              onTap: () => showOtherDevices(context, mine),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [for (final d in others.take(2)) Icon(deviceIcon(d), size: 18, color: Toon.muted)],
              ),
            ).clickable,
          ),
        );
      },
    );
  }
}

/// What each of your other devices is doing.
Future<void> showOtherDevices(BuildContext context, MyDevices mine) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  backgroundColor: Toon.paper,
  builder: (context) => SafeArea(
    child: ListenableBuilder(
      listenable: mine,
      builder: (context, _) => ListView(
        key: const Key('other devices list'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          Text(_count(mine.others.length), style: Toon.text(22, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'Online games and tables follow you: start, join or leave on one and the other '
            'does the same. Games against bots stay on their own device.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 10),
          for (final d in mine.others)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(deviceIcon(d), size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(d.label, style: Toon.text(16, weight: FontWeight.w700)),
                        Text(
                          deviceDoing(d, at: mine.at),
                          style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  ),
);
