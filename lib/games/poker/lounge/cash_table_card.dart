import 'package:duel_engine/poker/cash.dart';
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/theme/toon.dart';
import '../ui/cash_screen.dart';
import 'lounge_modes.dart';
import 'lounge_room.dart';

/// Someone at a cash table, as drawn.
Persona cashPersona(CashSeat s) => s.bot
    ? Persona.bot(s.name, Look.values.asNameMap()[s.look] ?? Look.cap)
    : Persona(
        name: s.name,
        look: Look.headband,
        avatar: s.avatar == null ? Avatar.forName(s.name) : Avatar.fromJson(s.avatar!),
      );

/// A cash table in the lobby: a picture of it with everyone who's sitting
/// there, then its name, its stakes, what it costs to sit, and Sit down.
class CashTableCard extends StatelessWidget {
  const CashTableCard({
    super.key,
    required this.table,
    required this.balance,
    required this.onSit,
    this.yours = false,
    this.friends = const {},
  });

  final CashTableState table;
  final int balance;
  final VoidCallback onSit;

  /// You're seated here (shared tables).
  final bool yours;

  /// Your party's people: marked at the table.
  final Set<String> friends;

  static String _lure(CashStake s) => switch (s.level) {
    0 => s.isDraw ? 'No blinds. See your five for free.' : 'No blinds. See your cards for free.',
    1 => 'Where the regulars sit.',
    2 => 'Big pots. Bigger nerves.',
    _ => 'The best seats in the house.',
  };

  @override
  Widget build(BuildContext context) {
    final money = (AccountScope.maybeRead(context) ?? Account()).money;
    final s = table.stake;
    final felt = cashFelt(s);
    final locked = !yours && balance < s.unlockAt;
    final broke = !locked && balance < s.minBuyIn;
    final people = table.people.toList();
    final full = table.filled >= cashSeats && table.seats.nonNulls.every((x) => !x.bot);
    final why = yours
        ? null
        : locked
        ? 'Unlocks at ${money(s.unlockAt)}'
        : broke
        ? 'Needs ${money(s.minBuyIn)} to sit'
        : full
        ? 'Full'
        : null;
    // "$500–$1,000", or "500–1,000" in pips.
    final buyIn = [
      for (final n in [s.minBuyIn, s.maxBuyIn]) money(n).startsWith(RegExp(r'\d')) ? chips(n) : money(n),
    ].join('–');
    final open = why == null;
    return LoungeOffer(
      tapKey: Key('table ${s.name}'),
      picture: LoungeTable(
        felt: felt,
        draw: s.isDraw,
        board: s.level,
        pot: s.bigBlind * const [13, 14, 17, 26][s.level],
        seats: [
          for (final x in table.seats)
            x == null
                ? null
                : (
                    cashPersona(x),
                    x.bot
                        ? null
                        : friends.contains(x.id)
                        ? Toon.green
                        : Lounge.gold,
                  ),
        ],
      ),
      locked: locked,
      name: s.label,
      line: _lure(s),
      facts: [
        (Icons.toll_rounded, stakeRates(s)),
        (Icons.account_balance_wallet_rounded, 'Buy in $buyIn'),
        (Icons.smart_toy_rounded, '${s.difficulty.label} bots'),
      ],
      footer: people.isEmpty
          ? '${table.filled} at the table · all bots'
          : '${people.length} ${people.length == 1 ? 'person' : 'people'} here: '
                '${people.map((p) => friends.contains(p.id) ? '★ ${p.name}' : p.name).join(', ')}',
      footerKey: Key('table ${s.name} people'),
      footerLit: people.isNotEmpty,
      button: why ?? (yours ? 'Back to your seat' : 'Sit down'),
      onPlay: open ? onSit : null,
    );
  }
}
