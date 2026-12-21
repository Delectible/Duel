import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/friends_service.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/session/places.dart';
import '../../core/theme/toon.dart';
import '../friends/friends_screen.dart';

/// "Quick Invite" on the party screen: the friends you invite most (this
/// phone counts), then whoever's in the app, then whoever was here last,
/// one tap each; as many as fit on a row, then Others (the rest, on the
/// Friends screen) or, with room to spare, Friends. Not in a party yet:
/// an invite starts one that picks games by [mode].
class QuickInvite extends StatefulWidget {
  const QuickInvite({super.key, required this.social, this.mode});

  final Social social;
  final String? mode;

  /// Width of a friend's tile, and the gap between.
  static const tile = 64.0, gap = 8.0;

  /// Friends in the order quick invites offer them, leaving out [skip]
  /// (already in the party).
  static List<Friend> order(List<Friend> friends, Account account, {Set<String> skip = const {}}) {
    int seen(Friend f) => f.seen?.millisecondsSinceEpoch ?? 0;
    return [
      for (final f in friends)
        if (!skip.contains(f.uid)) f,
    ]..sort((a, b) {
      final often = account.invitedCount(b.uid).compareTo(account.invitedCount(a.uid));
      if (often != 0) return often;
      final last = account.invitedAt(b.uid).compareTo(account.invitedAt(a.uid));
      if (last != 0) return last;
      if (a.online != b.online) return a.online ? -1 : 1;
      return seen(b).compareTo(seen(a));
    });
  }

  /// How many friends' tiles fit in [width] beside the Others / Friends
  /// tile, with [count] friends to show.
  static int fits(double width, int count) {
    final slots = max(1, ((width + gap) / (tile + gap)).floor());
    return min(count, slots - 1);
  }

  @override
  State<QuickInvite> createState() => _QuickInviteState();
}

class _QuickInviteState extends State<QuickInvite> {
  PartyService get _party => widget.social.party;

  @override
  void initState() {
    super.initState();
    // Who's in the app now (and anyone added since).
    final friends = widget.social.friends;
    if (!friends.busy) unawaited(friends.refresh());
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _invite(Friend f) async {
    final friends = widget.social.friends;
    final error = await friends.invite(f.uid, mode: _party.inParty ? null : widget.mode);
    if (error != null) return _say(error);
    _say(
      friends.reminded
          ? 'Reminded ${f.name} (no second notification).'
          : 'Invited ${f.name}. They get a notification to join you.',
    );
  }

  void _all() => unawaited(
    Navigator.of(context).push(placeRoute(Place.friends, (_) => FriendsScreen(mode: widget.mode))),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.social.friends,
    builder: (context, _) {
      final friends = widget.social.friends;
      final account = AccountScope.maybeOf(context) ?? _party.account;
      final order = QuickInvite.order(friends.list, account, skip: {for (final m in _party.members) m.uid});
      return LayoutBuilder(
        builder: (context, box) {
          final n = QuickInvite.fits(box.maxWidth, order.length);
          final more = order.length > n;
          return Wrap(
            spacing: QuickInvite.gap,
            children: [
              for (final f in order.take(n))
                _Tile(
                  key: Key('quick ${f.name}'),
                  label: f.name,
                  online: f.online,
                  onTap: friends.busy ? null : () => _invite(f),
                  child: Face(f.persona, size: 46),
                ),
              _Tile(
                key: const Key('party friends'),
                label: more && n > 0 ? 'Others' : 'Friends',
                onTap: _all,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: Toon.box(Toon.purple, radius: 23, shadow: 0),
                  child: Icon(
                    more && n > 0 ? Icons.more_horiz_rounded : Icons.group_add_rounded,
                    color: Toon.on(Toon.purple),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// A face and a name, tapped to invite.
class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.label, required this.child, required this.onTap, this.online});

  final String label;
  final Widget child;
  final VoidCallback? onTap;

  /// A friend's tile: in the app now (green dot) or not.
  final bool? online;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: online == null ? label : 'Invite $label',
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: SizedBox(
          width: QuickInvite.tile,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  child,
                  if (online != null)
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: online! ? Toon.green : Toon.grey,
                          shape: BoxShape.circle,
                          border: Border.all(color: Toon.paper, width: 2.5),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Toon.text(13, weight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
