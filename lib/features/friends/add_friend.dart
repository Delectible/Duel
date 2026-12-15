import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/theme/toon.dart';
import '../../core/theme/context_menu.dart';

/// One tap to add someone you're playing with as a friend: a person in your
/// party ([uid]), or a person (not a bot) in the online game just played,
/// found by [name]. Shows a tick once you're friends; nothing offline, for
/// bots, or for you.
class AddFriendButton extends StatelessWidget {
  const AddFriendButton({super.key, this.uid, this.name, this.size = 24});

  final String? uid;

  /// Looked up in the current online game's seats (recap rows).
  final String? name;
  final double size;

  /// [name]'s uid in [party]'s current game (a person, not you), or in the
  /// party.
  static String? uidFor(PartyService party, String name) {
    final m = party.match;
    if (m != null) {
      final seats = (m['seats'] as List?) ?? const [];
      final names = (m['names'] as List?) ?? const [];
      final bots = (m['bots'] as List?) ?? const [];
      final standIns = (m['standIns'] as Map?) ?? const {};
      for (var i = 0; i < seats.length && i < names.length; i++) {
        final bot = i < bots.length && bots[i] != null;
        if (names[i] == name && !bot && !standIns.containsKey('$i') && seats[i] != party.uid) {
          return '${seats[i]}';
        }
      }
    }
    return party.members.where((p) => !p.you && p.persona.name == name).firstOrNull?.uid;
  }

  static Future<void> _add(BuildContext context, PartyService party, Social social, String who) async {
    final error = await social.friends.addPlayer(who, match: party.match?['id'] as String?);
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(error ?? 'Friends now!')));
  }

  /// "Add as a friend" for a right-click menu on [uid] (a person, not you,
  /// not a friend yet), else null.
  static ContextItem? menuItem(BuildContext context, String uid) {
    final party = PartyScope.of(context);
    final social = Social.of(party);
    if (party == null || social == null || uid == party.uid || social.friends.isFriend(uid)) return null;
    return ContextItem(
      'Add as a friend',
      key: const Key('menu add friend'),
      icon: Icons.person_add_alt_1_rounded,
      onTap: social.friends.busy ? null : () => _add(context, party, social, uid),
    );
  }

  @override
  Widget build(BuildContext context) {
    final party = PartyScope.of(context);
    final social = Social.of(party);
    if (party == null || social == null) return const SizedBox.shrink();
    final who = uid ?? (name == null ? null : uidFor(party, name!));
    if (who == null || who == party.uid) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: social.friends,
      builder: (context, _) {
        if (social.friends.isFriend(who)) {
          return Tooltip(
            message: 'Friends',
            child: Icon(Icons.how_to_reg_rounded, key: Key('friend $who'), size: size, color: Toon.green),
          );
        }
        return IconButton(
          key: Key('add friend $who'),
          tooltip: 'Add as a friend',
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.person_add_alt_1_rounded, size: size, color: Toon.purple),
          onPressed: social.friends.busy ? null : () => _add(context, party, social, who),
        );
      },
    );
  }
}
