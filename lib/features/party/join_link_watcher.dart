import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/join_link.dart';
import '../../core/online/online.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../friends/invites.dart';

/// Opens a join link (`/j/CODE`: the browser's address, or a link that
/// opened the phone's app): into that party (asking first if you're in
/// another), then the party screen. A friend link (`/f/CODE`) adds that
/// person as a friend and says so. Sits under the welcome screen, so a new
/// player gives their name first.
class JoinLinkWatcher extends StatefulWidget {
  const JoinLinkWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<JoinLinkWatcher> createState() => _JoinLinkWatcherState();
}

class _JoinLinkWatcherState extends State<JoinLinkWatcher> {
  PartyService? _party;

  @override
  void initState() {
    super.initState();
    JoinLink.pending.addListener(_check);
    FriendLink.pending.addListener(_check);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Online can come up after home is showing: the link waits for it.
    _party = PartyScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    JoinLink.pending.removeListener(_check);
    FriendLink.pending.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!mounted || (JoinLink.pending.value == null && FriendLink.pending.value == null)) return;
    final party = _party;
    if (party == null) {
      // Never coming online here (the browser before its setup): say so.
      if (!Online.configured) {
        JoinLink.take();
        FriendLink.take();
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Joining friends isn’t ready here yet. Bots work any time.')),
        );
      }
      return;
    }
    final friend = FriendLink.take();
    if (friend != null) unawaited(_befriend(party, friend));
    final code = JoinLink.take();
    if (code != null) unawaited(openInvite(context, party, {'code': code}));
  }

  Future<void> _befriend(PartyService party, String code) async {
    final social = Social.of(party);
    if (social == null) return;
    final friends = social.friends;
    final before = {for (final f in friends.list) f.uid};
    final error = await friends.addByCode(code);
    if (!mounted) return;
    final mine = friends.code == code;
    final added = friends.list.where((f) => !before.contains(f.uid)).firstOrNull;
    final text = switch (error) {
      _ when mine => 'That’s your own friend link. Send it to a friend!',
      null when added != null => 'You and ${added.name} are friends now!',
      null => 'Friends now!',
      final e => e,
    };
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
