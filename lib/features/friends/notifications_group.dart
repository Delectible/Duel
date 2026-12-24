import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/online/push.dart';
import '../../core/online/social.dart';
import '../../core/theme/toon.dart';

/// Settings on a phone: whether it lets Duel show notifications (a tap
/// asks again, or opens the phone's own page for it), and a test that
/// arrives a few seconds later, with Duel closed. (The browser has
/// `WebPushButton`.)
class NotificationsGroup extends StatefulWidget {
  const NotificationsGroup({super.key});

  @override
  State<NotificationsGroup> createState() => _NotificationsGroupState();
}

class _NotificationsGroupState extends State<NotificationsGroup> with WidgetsBindingObserver {
  Social? _social;
  PushAllowed? _allowed;
  var _asking = false, _testing = false;
  String? _said;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final social = Social.of(PartyScope.of(context));
    if (social == _social) return;
    _social = social;
    unawaited(_look());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from the phone's settings, perhaps: look again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    final now = await _social?.push.allowed();
    if (mounted && now != _allowed) setState(() => _allowed = now);
  }

  Future<void> _turnOn() async {
    if (_asking) return;
    _asking = true;
    await _social?.askForNotifications(force: true);
    _asking = false;
    await _look();
  }

  Future<void> _test() async {
    final social = _social;
    if (social == null || _testing) return;
    setState(() {
      _testing = true;
      _said = 'Close Duel now. It comes in about ${Social.testAfter.inSeconds} seconds.';
    });
    final said = await social.testNotification();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _said = said;
    });
  }

  @override
  Widget build(BuildContext context) {
    final allowed = _allowed;
    if (allowed == null || allowed == PushAllowed.unknown) return const SizedBox.shrink();
    final on = allowed == PushAllowed.on;
    return SettingsGroup(
      title: 'Notifications',
      children: [
        if (on)
          SettingsRow.link(
            key: const Key('notifications test'),
            icon: Icons.notifications_active_rounded,
            tint: Toon.green,
            label: 'Send a test',
            note: _said ?? 'They’re on. Try one with Duel closed.',
            onTap: () => unawaited(_test()),
          )
        else
          SettingsRow.link(
            key: const Key('notifications off'),
            icon: Icons.notifications_off_rounded,
            tint: Toon.red,
            label: 'Turn on notifications',
            note: 'They’re off for Duel on this phone, so invites and your turn can’t reach you.',
            onTap: () => unawaited(_turnOn()),
          ),
      ],
    );
  }
}
