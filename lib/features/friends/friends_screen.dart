import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/avatars/faces.dart';
import '../../core/online/doing.dart';
import '../../core/online/friends_service.dart';
import '../../core/online/join_link.dart';
import '../../core/online/party.dart';
import '../../core/online/reconnecting.dart';
import '../../core/online/social.dart';
import '../../core/session/away.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../games/catalog.dart';
import '../party/party_screen.dart';
import '../store/store_screen.dart';
import '../tabletop/helpers.dart';
import 'backup.dart';
import 'invites.dart';
import '../../core/theme/context_menu.dart';
import '../../core/web/desktop.dart';
import '../../core/session/places.dart';

/// Your friends: who's online and what they're doing, Invite (they get a
/// notification that brings them straight into your party), your friend
/// code to share, and adding someone by theirs.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key, this.refreshEvery = const Duration(seconds: 30), this.mode});

  /// No party yet: the one an invite makes picks games this way (the
  /// party screen's choice).
  final String? mode;

  /// How often the list is fetched again while it's showing.
  final Duration refreshEvery;

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final _code = TextEditingController();
  Timer? _refresh;
  Social? _social;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final social = Social.of(PartyScope.of(context));
    if (social == _social) return;
    _social = social;
    _refresh?.cancel();
    if (social == null) return;
    unawaited(social.friends.refresh());
    // Only while you're looking (not from the background, nor from under
    // a party screen you went on to).
    _refresh = awakeTimer(widget.refreshEvery, (_) {
      if (mounted && (ModalRoute.isCurrentOf(context) ?? true)) unawaited(social.friends.refresh());
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _say(String? message) {
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final social = _social;
    final header = Row(
      children: [
        ToonButton(
          color: Toon.card,
          padding: const EdgeInsets.all(8),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).pop(),
          child: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 12),
        Text('Friends', style: Toon.text(26, weight: FontWeight.w700)),
        LineStatus(party: social?.party),
      ],
    );
    if (social == null) {
      return Scaffold(
        body: SplitPage(
          left: [
            header,
            const SizedBox(height: 16),
            ToonBox(
              child: Text(
                'Friends need the internet. Connect, then close and reopen Duel.',
                style: Toon.text(16, weight: FontWeight.w500),
              ),
            ),
          ],
          right: const [],
        ),
      );
    }
    return DoingMark(
      doing: DoingNow.menu,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: social.friends,
          builder: (context, _) => SplitPage(
            left: [
              header,
              const SizedBox(height: 16),
              // Your party's Tabletop helper, open and not on screen.
              const HelperBanner(),
              ..._yourCode(social),
              ..._add(social),
              const FindGamerFriends(),
            ],
            right: _list(social),
          ),
        ),
      ),
    );
  }

  List<Widget> _yourCode(Social social) {
    final code = social.friends.code;
    return [
      // Purple, Friends' colour (the party's code is the yellow one).
      ToonBox(
        key: const Key('friend code box'),
        color: Toon.purple,
        child: Column(
          children: [
            Text('Your friend code', style: Toon.text(15, color: Toon.on(Toon.purple))),
            FittedBox(
              child: Text(
                code ?? '…',
                key: const Key('friend code'),
                style: Toon.text(
                  40,
                  weight: FontWeight.w700,
                  color: Toon.on(Toon.purple),
                ).copyWith(letterSpacing: 6),
              ),
            ),
            const SizedBox(height: 6),
            if (code != null) FriendCodeButtons(code: code),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _add(Social social) => [
    ToonBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Add a friend', style: Toon.text(18, weight: FontWeight.w700)),
          Text(
            "Type in their code. You're friends straight away, and they're told.",
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: Toon.box(Toon.paper, radius: 12, shadow: 0),
                  child: TextField(
                    key: const Key('friend code field'),
                    controller: _code,
                    maxLength: 7,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: Toon.text(22, weight: FontWeight.w700).copyWith(letterSpacing: 3),
                    cursorColor: Toon.fg,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      hintText: 'ABC1234',
                    ),
                    onSubmitted: (_) => _addNow(social),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ToonButton(
                key: const Key('add friend'),
                color: Toon.green,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                onPressed: social.friends.busy ? null : () => _addNow(social),
                child: Pending(
                  on: _adding,
                  child: Text('Add', style: Toon.text(18, weight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
  ];

  /// Add's call is on its way (its dots hop).
  var _adding = false;

  Future<void> _addNow(Social social) async {
    FocusScope.of(context).unfocus();
    setState(() => _adding = true);
    final error = await social.friends.addByCode(_code.text);
    if (!mounted) return;
    setState(() => _adding = false);
    if (error == null) _code.clear();
    _say(error ?? 'Friends now.');
  }

  List<Widget> _list(Social social) {
    final friends = [...social.friends.list]..sort((a, b) => a.online == b.online ? 0 : (a.online ? -1 : 1));
    final invites = social.friends.invites;
    return [
      if (invites.isNotEmpty) ...[
        Text('Invites', style: Toon.text(18, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final i in invites)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _InviteTile(invite: i, social: social),
          ),
        const SizedBox(height: 8),
      ],
      Text('Your friends', style: Toon.text(18, weight: FontWeight.w700)),
      const SizedBox(height: 8),
      if (friends.isEmpty)
        ToonBox(
          child: Text(
            social.friends.loaded
                ? Desktop.words(
                    'Nobody here yet. Share your code, type in theirs, or tap + on someone in your party.',
                  )
                : 'Looking…',
            style: Toon.text(15, weight: FontWeight.w500),
          ),
        ),
      for (final f in friends)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _FriendTile(friend: f, social: social, say: _say, mode: widget.mode),
        ),
      const SizedBox(height: 16),
    ];
  }
}

/// Copy and Share for your friend code: both send a friend link
/// ([FriendLink]) that opens Duel and adds you.
class FriendCodeButtons extends StatelessWidget {
  const FriendCodeButtons({super.key, required this.code});

  final String code;

  String get _message => FriendLink.message(code);

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    spacing: 8,
    runSpacing: 8,
    children: [
      ToonButton(
        key: const Key('copy friend code'),
        color: Toon.card,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: _message));
          if (!context.mounted) return;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(content: Text('Copied. Paste it to your friend.')));
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.copy_rounded, size: 20),
            const SizedBox(width: 6),
            Text('Copy', style: Toon.text(16)),
          ],
        ),
      ),
      ToonButton(
        key: const Key('share friend code'),
        color: Toon.card,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        onPressed: () async {
          final box = context.findRenderObject() as RenderBox?;
          try {
            await SharePlus.instance.share(
              ShareParams(
                text: _message,
                sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
              ),
            );
          } on Object {
            // No share sheet here (tests): Copy still works.
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.ios_share_rounded, size: 20),
            const SizedBox(width: 6),
            Text('Share', style: Toon.text(16)),
          ],
        ),
      ),
    ],
  );
}

/// What a friend is up to, in words.
String friendStatus(Friend f, {DateTime? now}) {
  if (!f.online) {
    final seen = f.seen;
    if (seen == null) return 'Offline';
    final ago = (now ?? DateTime.now()).difference(seen);
    return 'Last seen ${switch (ago) {
      _ when ago.inMinutes < 1 => 'just now',
      _ when ago.inHours < 1 => '${ago.inMinutes} min ago',
      _ when ago.inDays < 1 => '${ago.inHours} h ago',
      _ when ago.inDays == 1 => 'yesterday',
      _ => '${ago.inDays} days ago',
    }}';
  }
  final game = gameById(f.game)?.name;
  return switch (f.doing) {
    'match' => game == null ? 'Playing online' : 'Playing $game',
    'bot' => game == null ? 'Playing the bots' : 'Playing $game with bots',
    'party' => 'In a party',
    'cash' => "At a Hold'em table",
    'bj' => 'At a Blackjack table',
    _ => 'Online',
  };
}

class _FriendTile extends StatelessWidget {
  const _FriendTile({required this.friend, required this.social, required this.say, this.mode});

  final String? mode;

  final Friend friend;
  final Social social;
  final void Function(String?) say;

  @override
  Widget build(BuildContext context) => ContextMenuRegion(items: () => _menu(context), child: _tile(context));

  List<ContextItem> _menu(BuildContext context) => [
    ContextItem(
      'Invite ${friend.name}',
      key: const Key('menu invite'),
      icon: Icons.send_rounded,
      onTap: social.friends.busy ? null : () => _invite(context),
    ),
    ContextItem(
      'Give a present',
      key: const Key('menu gift'),
      icon: Icons.card_giftcard_rounded,
      onTap: () =>
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StoreScreen(giftTo: friend))),
    ),
    ContextItem(
      'Remove',
      key: const Key('menu remove'),
      icon: Icons.person_remove_rounded,
      danger: true,
      onTap: () => _remove(context),
    ),
  ];

  Widget _tile(BuildContext context) => ToonBox(
    key: Key('friend ${friend.name}'),
    padding: const EdgeInsets.all(10),
    child: Row(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Face(friend.persona, size: 46),
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                key: Key('online ${friend.name} ${friend.online}'),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: friend.online ? Toon.green : Toon.grey,
                  shape: BoxShape.circle,
                  border: Border.all(color: Toon.card, width: 3),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(friend.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Toon.text(18)),
              Text(
                friendStatus(friend),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        ToonButton(
          key: Key('invite ${friend.name}'),
          color: Toon.green,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          onPressed: social.friends.busy ? null : () => _invite(context),
          child: Text(
            'Invite',
            style: Toon.text(15, weight: FontWeight.w700, color: Toon.on(Toon.green)),
          ),
        ),
        MoreButton(key: Key('friend menu ${friend.name}'), items: () => _menu(context)),
      ],
    ),
  );

  Future<void> _invite(BuildContext context) => inviteFriend(context, social, friend, say: say, mode: mode);

  Future<void> _remove(BuildContext context) async {
    final sure = await showToonDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Toon.card,
        title: Text('Remove ${friend.name}?', style: Toon.text(20, weight: FontWeight.w700)),
        content: Text(
          "You'll be off each other's lists. You can add each other again any time.",
          style: Toon.text(15, weight: FontWeight.w500),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep', style: Toon.text(16)),
          ),
          TextButton(
            key: const Key('confirm remove'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Remove', style: Toon.text(16, color: Toon.red)),
          ),
        ],
      ),
    );
    if (sure == true) say(await social.friends.remove(friend.uid));
  }
}

/// Asks [friend] to your party (one is made if you're in none), then over to
/// it to wait for them.
Future<void> inviteFriend(
  BuildContext context,
  Social social,
  Friend friend, {
  required void Function(String?) say,
  String? mode,
}) async {
  final error = await social.friends.invite(friend.uid, mode: social.party.inParty ? null : mode);
  if (error != null) return say(error);
  say(
    social.friends.reminded
        ? 'Reminded ${friend.name} (no second notification).'
        : 'Invited ${friend.name}. They get a notification to join you.',
  );
  if (!context.mounted) return;
  // Over to your party, to wait for them: a jump (back from the party
  // goes home, not back here; from the party's own Invite friends, back
  // to it).
  final nav = Navigator.of(context);
  unawaited(
    jump(nav, Place.party, open: () => nav.push(placeRoute(Place.party, (_) => const PartyScreen()))),
  );
}

/// A friend's invite, still standing: Join.
class _InviteTile extends StatelessWidget {
  const _InviteTile({required this.invite, required this.social});

  final PendingInvite invite;
  final Social social;

  @override
  Widget build(BuildContext context) => ToonBox(
    key: Key('invite from ${invite.from}'),
    color: Toon.yellow,
    padding: const EdgeInsets.all(10),
    child: Row(
      children: [
        Face(invite.persona, size: 46),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            '${invite.from} invites you to play',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Toon.text(16, color: Toon.inkLight),
          ),
        ),
        const SizedBox(width: 6),
        ToonButton(
          key: Key('join ${invite.from}'),
          color: Toon.green,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          onPressed: () => unawaited(openInvite(context, social.party, invite.data)),
          child: Text(
            'Join',
            style: Toon.text(15, weight: FontWeight.w700, color: Toon.on(Toon.green)),
          ),
        ),
      ],
    ),
  );
}

/// Profile's way to your friends: one button (the code, Share and the
/// list are on [FriendsScreen]). Nothing offline.
class FriendsCard extends StatelessWidget {
  const FriendsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final social = Social.of(PartyScope.of(context));
    if (social == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: social.friends,
      builder: (context, _) {
        final n = social.friends.list.length;
        final invites = social.friends.invites.length;
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: ToonButton(
            key: const Key('open friends'),
            color: Toon.purple,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            onPressed: () =>
                Navigator.of(context).push(placeRoute(Place.friends, (_) => const FriendsScreen())),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.group_rounded, size: 22, color: Toon.on(Toon.purple)),
                const SizedBox(width: 8),
                Text(
                  invites > 0
                      ? 'Friends · $invites invite${invites == 1 ? '' : 's'}'
                      : n == 0
                      ? 'Friends'
                      : 'Friends ($n)',
                  style: Toon.text(18, color: Toon.on(Toon.purple)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
