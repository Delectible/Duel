import 'package:flutter/material.dart';

import '../online/party.dart';
import '../theme/toon.dart';

/// The night's tally: who has won what since the party got going, across
/// games ("Sam 2 · You 1 · Bots 1"). The referee keeps it on the party
/// (`tally`, written with the end of each game); a party picked up again
/// the next day starts afresh. Shown in the lobby, on home while you're in
/// a party and under each end card. Nothing until a game has finished.
class TallyLine extends StatelessWidget {
  const TallyLine({super.key, this.party, this.padding = EdgeInsets.zero, this.boxed = false, this.color});

  /// The party (null: the one in scope).
  final PartyService? party;
  final EdgeInsets padding;

  /// In its own box (menus), or a bare line (inside a card).
  final bool boxed;

  /// The words' colour (null: the page's).
  final Color? color;

  /// As the referee's `PartyNight.nightGap`.
  static const night = Duration(hours: 8);

  /// The standings to show, best first: (name, wins); empty if there's
  /// nothing to say yet (no party, no game finished tonight).
  static List<(String, int)> standings(PartyService? party, {DateTime? now}) {
    final tally = party?.party?['tally'];
    if (party == null || tally is! Map) return const [];
    final at = tally['at'];
    final age = at is int ? (now ?? party.clockNow).millisecondsSinceEpoch - at : null;
    if (age == null || age > night.inMilliseconds) return const [];
    final names = (party.party?['names'] as Map?) ?? const {};
    final wins = (tally['wins'] as Map?) ?? const {};
    final list = <(String, int)>[
      for (final MapEntry(:key, :value) in wins.entries)
        if (value is int && value > 0)
          if (key == 'bots')
            ('Bots', value)
          else if (key == party.uid)
            ('You', value)
          else if (names[key] case final String name)
            (name, value),
    ];
    // Everyone here who hasn't won yet is on the board too, at nought.
    for (final m in party.members) {
      if (wins[m.uid] is! int) list.add((m.you ? 'You' : m.persona.name, 0));
    }
    list.sort((a, b) => b.$2.compareTo(a.$2));
    return list;
  }

  /// Games finished tonight.
  static int games(PartyService? party) {
    final n = (party?.party?['tally'] as Map?)?['games'];
    return n is int ? n : 0;
  }

  @override
  Widget build(BuildContext context) {
    final party = this.party ?? PartyScope.of(context);
    final list = standings(party);
    if (list.isEmpty || !party!.inParty) return const SizedBox.shrink();
    final n = games(party);
    final line = Row(
      mainAxisSize: boxed ? MainAxisSize.max : MainAxisSize.min,
      children: [
        Icon(Icons.emoji_events_rounded, size: 20, color: color ?? Toon.yellow),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            'Tonight: ${[for (final (name, wins) in list) '$name $wins'].join(' · ')}',
            key: const Key('tally'),
            maxLines: boxed ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: Toon.text(15, weight: FontWeight.w600, color: color),
          ),
        ),
        if (boxed) ...[
          const SizedBox(width: 8),
          Text(
            n == 1 ? '1 game' : '$n games',
            style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
          ),
        ],
      ],
    );
    return Padding(
      padding: padding,
      child: boxed
          ? ToonBox(
              key: const Key('tally box'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shadow: 3,
              child: line,
            )
          : line,
    );
  }
}
