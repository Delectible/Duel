import 'dart:async';

import 'package:flutter/material.dart';

import 'package:duel_engine/poker/cash.dart';

import '../../core/account/stake.dart';
import '../../core/online/bj_service.dart';
import '../../core/online/cash_service.dart';
import '../../core/online/party.dart';
import '../../core/session/seats.dart';
import '../../core/theme/toon.dart';
import 'lobby.dart';

/// One seat at a time: before sitting down somewhere ([what]: "the Kitchen
/// Table", "Crazy Eights"), a live party game you're in is left, after
/// asking ("Leave Spades to play Crazy Eights?"). True to go ahead.
Future<bool> takeSeat(BuildContext context, String what) async {
  final party = PartyScope.read(context);
  if (party == null || !party.inGame) return true;
  final game = gameName(party.match?['game'] as String?);
  final id = party.match?['id'] as String?;
  final stake = party.match?['stake'] as int? ?? 0;
  final ok = await askToon(
    context,
    title: 'Leave $game to play $what?',
    body: '${leaveNote(party)}${stake > 0 ? ' Your stake goes with it.' : ''}',
    no: 'Stay',
    yes: 'Leave',
  );
  if (!ok) return false;
  // (A tournament only blinds you away: how it ends is what counts.)
  final tourney = party.match?['game'] == 'tourney';
  if (!tourney && party.inGame && party.match?['id'] == id) {
    party.ticket(party.account, party.match!).forfeit();
  }
  await party.forfeit(stake: tourney ? null : stake, of: id);
  return true;
}

/// A game without your party (bots, a local table): starting one leaves
/// the party, after asking "Start a game without your party?" (its game
/// too, if you're in one; a host's crown goes to the next player). True to
/// go ahead; Cancel (or a failed leave) changes nothing.
Future<bool> playWithoutParty(BuildContext context) async {
  final party = PartyScope.read(context);
  if (party?.returning ?? false) {
    await party!.leave();
    return true;
  }
  if (party == null || !party.inParty) return true;
  final inGame = party.inGame;
  final stake = inGame ? (party.match?['stake'] as int? ?? 0) : 0;
  final ok = await askToon(
    context,
    title: 'Start a game without your party?',
    body: [
      'Starting leaves your party.',
      if (inGame) 'You leave its ${gameName(party.match?['game'] as String?)} game too.',
      if (stake > 0) 'Your stake goes with it.',
      if (party.isHost && party.members.length > 1) 'Someone else becomes the host.',
    ].join(' '),
    no: 'Cancel',
    yes: 'Start',
  );
  if (!ok || !context.mounted) return false;
  final error = await party.leave();
  if (error != null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
    return false;
  }
  return true;
}

/// Bots in the connection bar while in a party: bots are just you, so
/// it's out of the party first. A member is offered Leave the party; the
/// host End the party (for everyone) or, with others there, leaving it to
/// the next one to host. True once you're out; Cancel keeps the party
/// (and Friend).
Future<bool> leavePartyForBots(BuildContext context) async {
  final party = PartyScope.read(context);
  if (party == null) return true;
  // Still on the way back into a party (not heard from yet): out of it
  // without asking, there's nothing to say about it, and the switch must
  // never be stuck on Friend.
  if (party.returning) {
    await party.leave();
    return true;
  }
  if (!party.inParty) return true;
  final others = [
    for (final m in party.members)
      if (!m.you) m.persona.name,
  ];
  final hosting = party.isHost && others.isNotEmpty;
  final game = party.inGame ? gameName(party.match?['game'] as String?) : null;
  final stake = party.inGame ? (party.match?['stake'] as int? ?? 0) : 0;
  Widget choice(String key, String label, Color color, String answer) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: SizedBox(
      width: double.infinity,
      child: ToonButton(
        key: Key(key),
        color: color,
        onPressed: () => Navigator.pop(context, answer),
        child: FittedBox(
          child: Text(label, maxLines: 1, style: Toon.text(17, color: Toon.on(color))),
        ),
      ),
    ),
  );
  final answer = await showToonDialog<String>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: ToonBox(
          key: const Key('bots leave party'),
          color: Toon.paper,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                hosting ? 'End the party?' : 'Leave the party?',
                textAlign: TextAlign.center,
                style: Toon.text(22, weight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                [
                  'Bots games are just you.',
                  hosting
                      ? 'End the party for everyone, or leave it and ${others.first} hosts.'
                      : 'Leave your party to play with bots.',
                  if (game != null) 'You leave its $game game too.',
                  if (stake > 0) hosting ? 'Ending it gives stakes back.' : 'Your stake goes with it.',
                ].join(' '),
                textAlign: TextAlign.center,
                style: Toon.text(16, weight: FontWeight.w500),
              ),
              const SizedBox(height: 6),
              if (hosting) ...[
                choice('end party', 'End the party', Toon.red, 'end'),
                choice('leave party now', 'Leave, ${others.first} hosts', Toon.card, 'leave'),
              ] else
                choice('leave party now', 'Leave the party', Toon.red, 'leave'),
              choice('stay', 'Cancel', Toon.card, 'stay'),
            ],
          ),
        ),
      ),
    ),
  );
  if (answer != 'leave' && answer != 'end' || !context.mounted) return false;
  final error = answer == 'end' ? await party.endParty() : await party.leave();
  if (error != null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
    return false;
  }
  return true;
}

/// One seat at a time at the shared tables: sitting at [at] ({kind, id,
/// name}: another cash or Blackjack table), it asks "Leave X to play Y?"
/// and gets you up from it. True to go ahead.
Future<bool> leaveOtherTable(BuildContext context, PartyService party, Doc? at, String what) async {
  if (at == null) return true;
  final cash = at['kind'] == 'cash';
  final ok = await askToon(
    context,
    title: 'Leave ${at['name']} to play $what?',
    body: cash
        ? 'Your chips there go back to your balance (after the hand you\'re in).'
        : 'If a round is on, the dealer stands for you and your bet stays in.',
    no: 'Stay',
    yes: 'Leave',
  );
  if (!ok) return false;
  debugPrint('cash: leaving ${at['kind']}:${at['id']} to sit $what');
  try {
    if (cash) {
      final stake = CashStake.values.asNameMap()[at['id']];
      if (stake != null) await CashService(party).leave(stake);
    } else {
      await BjService(party).leave('${at['id']}');
    }
  } on Object {
    // Offline: the table stands you up by itself before long.
  }
  party.account.seatedAt = null;
  return true;
}

/// Back to the party from a party game: gets up properly from any table
/// still open underneath, then home.
Future<void> toParty(BuildContext context) async {
  final nav = Navigator.of(context);
  await Seats.leaveAll();
  nav.popUntil((r) => r.isFirst);
}

/// "Your party started Spades": shown over whatever you're sitting at (a
/// cash or Blackjack table, a game against bots) instead of pulling you out
/// of it. Join gets you up from it properly (the usual words say what that
/// costs) and opens the game; Not now (or no answer in [wait]) has a bot
/// keep your seat, and the call shrinks to a chip you can still join from.
class PartyCall extends StatefulWidget {
  const PartyCall({
    super.key,
    required this.party,
    required this.onJoin,
    required this.onAside,
    this.wait = const Duration(seconds: 20),
    this.aside = false,
  });

  final PartyService party;
  final VoidCallback onJoin;
  final VoidCallback onAside;
  final Duration wait;

  /// Already set aside (a bot has your seat): just the chip.
  final bool aside;

  @override
  State<PartyCall> createState() => _PartyCallState();
}

class _PartyCallState extends State<PartyCall> {
  late var _aside = widget.aside;
  late var _left = widget.wait.inSeconds;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (!_aside) _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
  }

  void _second() {
    if (!mounted) return;
    setState(() => _left--);
    if (_left <= 0) _setAside();
  }

  void _setAside() {
    _tick?.cancel();
    if (_aside) return;
    setState(() => _aside = true);
    widget.onAside();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final game = gameName(widget.party.match?['game'] as String?);
    final held = Seats.current;
    final cost = held?.cost?.call();
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Material(
              type: MaterialType.transparency,
              child: ToonBox(
                key: const Key('party call'),
                color: Toon.paper,
                padding: const EdgeInsets.all(12),
                child: _aside
                    ? Row(
                        children: [
                          const Icon(Icons.groups_rounded, size: 26),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '$game is on: a bot keeps your seat.',
                              style: Toon.text(15, weight: FontWeight.w600),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ToonButton(
                            key: const Key('call join'),
                            color: Toon.green,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            onPressed: widget.onJoin,
                            child: Text('Join', style: Toon.text(15)),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Your party started $game', style: Toon.text(19, weight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (held != null) 'Joining gets you up from ${held.name}.',
                              ?cost,
                              'Not now: a bot keeps your seat (in $_left s by itself).',
                            ].join(' '),
                            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ToonButton(
                                  key: const Key('call not now'),
                                  color: Toon.card,
                                  onPressed: _setAside,
                                  child: const FittedBox(child: Text('Not now')),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: ToonButton(
                                  key: const Key('call join'),
                                  color: Toon.green,
                                  onPressed: widget.onJoin,
                                  child: const FittedBox(child: Text('Join')),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
