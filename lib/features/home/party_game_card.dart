import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import '../../games/catalog.dart';
import '../../games/poker/ui/tourney_party.dart';
import '../party/lobby.dart';

/// Home, while your party is playing a game: which one, the way back to
/// it (Back to it, Rejoin, or Watch: out of the tournament, or joined
/// after it started), the host's End it, and why the other tiles wait. Everyone sees it, whether they're
/// playing, left, or joined after it started.
class PartyGameCard extends StatelessWidget {
  const PartyGameCard({super.key, required this.party});

  final PartyService party;

  @override
  Widget build(BuildContext context) {
    // Seated, you read the match; joined after it started, the party's own
    // note says what's on (only those seated read a match).
    final id = partyGameOn(party);
    if (id == null) return const SizedBox.shrink();
    final live = party.playing;
    final game = gameById(id);
    final tourney = id == 'tourney';
    final names = [...((party.nowPlaying?['names'] as List?) ?? const []).whereType<String>()];
    final who = names.isEmpty
        ? null
        : '${_list(names)} ${names.length == 1 ? 'is' : 'are'} ${tourney ? 'in it' : 'playing'}';
    // Out of the tournament: the rest is there to watch.
    final out = tourney ? outOf(party.match, party.uid) : null;
    final String line;
    _Go? go;
    if (out != null) {
      line =
          '${out > 0 ? 'You went out in ${ordinal(out)}' : 'You’re out'}: watch the rest, every table live.';
      go = _Go('Watch', const Key('home watch'), () => openGame(context, party));
    } else if (party.inGame) {
      line = tourney ? 'You’re in it.' : 'You’re at the table.';
      go = _Go('Back to it', const Key('home back to game'), () => openGame(context, party));
    } else if (party.wentOut) {
      line = 'You’re out of this one: watch the rest, or wait for the next.';
      go = _Go('Watch', const Key('home watch'), () => unawaited(rejoin(context, party)));
    } else if (party.leftGame) {
      line = tourney
          ? 'You left: you’re sitting out. Rejoin any time while it’s on.'
          : party.standIn(party.seat)
          ? 'You left: a bot is playing your seat. Rejoin any time while it’s on.'
          : 'You left: your seat is waiting. Rejoin any time while it’s on.';
      go = _Go('Rejoin', const Key('home rejoin'), () => unawaited(rejoin(context, party)));
    } else if (party.watching) {
      // Joined after it started: watch it live, play the next one.
      line = '${who ?? 'It started before you joined'}: watch it live. You’re in the next one.';
      go = _Go('Watch', const Key('home watch'), () => openGame(context, party));
    } else {
      line = '${who ?? 'It started before you joined'}: you’re in the next one.';
    }
    final host = party.isHost && live;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ToonBox(
        key: const Key('party game card'),
        color: Toon.card,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                // The game's own tile picture, small.
                Container(
                  width: 52,
                  height: 52,
                  padding: const EdgeInsets.all(6),
                  decoration: Toon.box(game?.color ?? Toon.green, radius: 12, shadow: 2),
                  child: game == null ? null : FittedBox(child: game.art(context)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your party is playing',
                        style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
                      ),
                      Text(
                        gameName(id),
                        key: const Key('party game name'),
                        style: Toon.text(20, weight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(line, style: Toon.text(15, weight: FontWeight.w500)),
            if (go != null || host) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  if (go != null)
                    Expanded(
                      flex: 2,
                      child: ToonButton(
                        key: go.key,
                        color: Toon.green,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        onPressed: party.busy || !live ? null : go.onTap,
                        child: FittedBox(
                          child: Text(go.label, style: Toon.text(17, weight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  if (go != null && host) const SizedBox(width: 10),
                  if (host)
                    Expanded(
                      child: ToonButton(
                        key: const Key('home end game'),
                        color: Toon.red,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                        onPressed: party.busy
                            ? null
                            : () async {
                                if (!await askEndGame(context, party)) return;
                                final error = await party.endGame();
                                if (error != null && context.mounted) {
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(SnackBar(content: Text(error)));
                                }
                              },
                        child: FittedBox(
                          child: Text('End it', style: Toon.text(17, weight: FontWeight.w700)),
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Other games open once it’s over${host ? ', or when you end it' : ''}.',
              key: const Key('party game wait'),
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Luca", "Luca and Sam", "Luca, Sam and Kit".
String _list(List<String> names) =>
    names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

/// The card's way back in: its label, key and what it does.
class _Go {
  const _Go(this.label, this.key, this.onTap);

  final String label;
  final Key key;
  final VoidCallback onTap;
}
