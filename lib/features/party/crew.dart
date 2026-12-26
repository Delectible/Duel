import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/blocks.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/session/places.dart';
import '../../core/theme/toon.dart';
import 'arrival.dart' show nameList;
import 'party_screen.dart';

/// Remembers who you share a party with, for [CrewRow] after it.
class CrewKeeper extends StatefulWidget {
  const CrewKeeper({super.key, required this.child});

  final Widget child;

  @override
  State<CrewKeeper> createState() => _CrewKeeperState();
}

class _CrewKeeperState extends State<CrewKeeper> {
  PartyService? _party;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final party = PartyScope.of(context);
    if (party == _party) return;
    _party?.removeListener(_remember);
    _party = party?..addListener(_remember);
    // (Not while building: remembering tells the account's listeners.)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _remember();
    });
  }

  @override
  void dispose() {
    _party?.removeListener(_remember);
    super.dispose();
  }

  /// In a party with someone: they're the crew now (everyone seen in this
  /// party, so one person leaving early doesn't drop them).
  void _remember() {
    final party = _party;
    final id = party?.partyId;
    if (party == null || id == null) return;
    final others = [
      for (final m in party.members)
        if (!m.you) CrewMate(uid: m.uid, name: m.persona.name, avatar: m.persona.avatar),
    ];
    if (others.isEmpty) return;
    party.account.rememberCrew(id, others);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The people you last shared a party with, one tap from playing again.
/// Home's strip shows the row while you're in no party ([crew] says who): "Deal them in" makes a
/// party and invites every one of them who is a friend (a notification,
/// or a banner if their app is open); the party screen opens with the
/// link ready for the rest. The crew is remembered on this device
/// ([Account.crew]) from the parties you've been in; nothing is asked of
/// the referee until the button is pressed.
class CrewRow extends StatefulWidget {
  const CrewRow({super.key});

  /// Who could be dealt in again (someone you've blocked since isn't
  /// asked back). Nobody while you're in a party, or offline.
  static List<CrewMate> crew(Account account, PartyService? party) {
    if (party == null || Social.of(party) == null || party.inParty || account.partyId != null) {
      return const [];
    }
    final blocks = Blocks.of(party);
    return [
      for (final m in account.crew)
        if (!(blocks?.has(m.uid) ?? false)) m,
    ];
  }

  @override
  State<CrewRow> createState() => _CrewRowState();
}

class _CrewRowState extends State<CrewRow> {
  var _busy = false;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _dealIn(Social social, List<CrewMate> crew) async {
    if (_busy) return;
    setState(() => _busy = true);
    final party = social.party, friends = social.friends;
    final asked = <String>[], rest = <String>[];
    String? error;
    for (final mate in crew) {
      if (!friends.isFriend(mate.uid)) {
        rest.add(mate.name);
        continue;
      }
      // The first invite makes the party; the rest join it.
      error = await friends.invite(mate.uid);
      if (error != null) break;
      asked.add(mate.name);
    }
    // Nobody to notify: the party all the same, for its link.
    if (error == null && !party.inParty) error = await party.create();
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) return _say(error);
    _say(
      asked.isEmpty
          ? 'Party’s up. Send ${nameList(rest)} the link.'
          : rest.isEmpty
          ? 'Invited ${nameList(asked)}.'
          : 'Invited ${nameList(asked)}. ${nameList(rest)} ${rest.length == 1 ? 'needs' : 'need'} the link.',
    );
    final nav = Navigator.of(context);
    unawaited(
      jump(nav, Place.party, open: () => nav.push(placeRoute(Place.party, (_) => const PartyScreen()))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final party = PartyScope.of(context);
    final social = Social.of(party);
    final crew = CrewRow.crew(account, party);
    if (social == null || party == null || crew.isEmpty) return const SizedBox.shrink();
    final shown = crew.take(3).toList();
    return ToonBox(
      key: const Key('crew'),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            // Their faces, overlapping like a hand of cards (room allowing).
            if (box.maxWidth >= 400) ...[
              SizedBox(
                width: 36.0 + 20 * (shown.length - 1),
                height: 36,
                child: Stack(
                  children: [
                    for (final (i, m) in shown.indexed)
                      Positioned(left: 20.0 * i, child: Face.of(m.avatar, size: 36)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Last table',
                    maxLines: 1,
                    style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
                  ),
                  Text(
                    nameList([for (final m in crew) m.name]),
                    key: const Key('crew names'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(16, weight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ToonButton(
              key: const Key('crew go'),
              color: Toon.green,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              onPressed: _busy || party.busy ? null : () => unawaited(_dealIn(social, crew)),
              child: Pending(
                on: _busy,
                child: Text('Deal them in', style: Toon.text(15, weight: FontWeight.w700)),
              ),
            ),
            IconButton(
              key: const Key('crew forget'),
              tooltip: 'Forget',
              visualDensity: VisualDensity.compact,
              onPressed: account.forgetCrew,
              icon: Icon(Icons.close_rounded, color: Toon.muted, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
