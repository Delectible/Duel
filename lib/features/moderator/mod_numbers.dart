import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import '../party/lobby.dart' show gameName;
import 'mod_bits.dart';
import 'mod_usage.dart';

/// "Is it working?" in ten seconds: of the people an invite brought, how
/// many finished a game; then new players, how far they get and who comes
/// back; people a day; the games by popularity; and what these numbers
/// leave out. From the referee's daily counts (server `numbers.dart`,
/// where each one is defined).
class NumbersTab extends StatelessWidget {
  const NumbersTab({super.key, required this.data});

  final Doc data;

  /// Fewer invited people than this say nothing either way.
  static const enough = 5;

  /// How the headline is judged: a first guess (docs/dev/open-threads.md).
  static const good = 0.5, poor = 0.25;

  static String _pct(int n, int of) => of <= 0 ? '' : ' · ${(n / of * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    int n(String key) => asInt(data[key]) ?? 0;
    final window = asInt(data['window']) ?? 14;
    final fresh = n('new'), invited = n('invited'), played = n('invitedGame');
    final links = n('links'), dead = n('linksDead');
    final days = docs(data['days']);
    final today = days.isEmpty ? const <String, Object?>{} : days.last;
    final games = docs(data['games']);
    final day = doc(data['day']), week = doc(data['week']);
    final share = invited == 0 ? 0.0 : played / invited;
    final color = invited < enough
        ? Toon.card
        : share >= good
        ? Toon.green
        : share >= poor
        ? Toon.yellow
        : Toon.red;
    final on = Toon.on(color);

    // Who came back, or the day there'll be an answer.
    String back(Doc d) => d['on'] is String
        ? 'From ${dayOfMonthLabel('${d['on']}')}'
        : (asInt(d['of']) ?? 0) == 0
        ? '—'
        : '${asInt(d['back']) ?? 0} of ${d['of']}${_pct(asInt(d['back']) ?? 0, asInt(d['of']) ?? 0)}';
    String span(Doc d) => d['from'] is String
        ? 'players new ${dayOfMonthLabel('${d['from']}')} to ${dayOfMonthLabel('${d['to']}')}'
        : 'nobody has had the time yet';

    final top = [links, invited, 1].reduce(max);
    final most = games.fold<int>(1, (m, g) => max(m, asInt(g['started']) ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ToonBox(
          key: const Key('mod launch'),
          color: color,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                invited == 0
                    ? 'Nobody new has come by an invite yet'
                    : '$played of $invited people who came by an invite finished a game',
                style: Toon.text(20, weight: FontWeight.w700, color: on),
              ),
              const SizedBox(height: 4),
              Text(
                invited < enough
                    ? 'Too few to say yet: the number to watch, over the last $window days.'
                    : '${(share * 100).round()}% over the last $window days: the number to watch.',
                style: Toon.text(14, weight: FontWeight.w500, color: on),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        StatGrid(
          tiles: [
            ('Players today', compact(asNum(today['active']) ?? 0), null),
            ('New today', compact(asNum(today['new']) ?? 0), null),
            ('New, $window days', compact(fresh), null),
            ('Reached a party', '${n('party')}${_pct(n('party'), fresh)}', null),
            ('Finished a game', '${n('game')}${_pct(n('game'), fresh)}', null),
            ('Back next day', back(day), null),
            ('Back next week', back(week), null),
            ('Games finished', compact(games.fold<int>(0, (s, g) => s + (asInt(g['finished']) ?? 0))), null),
          ],
        ),
        ModHeading('Off an invite', note: 'new players, last $window days'),
        _Bar(label: 'Opened the link', value: '$links', share: links / top),
        _Bar(label: 'Joined the party', value: '$invited', share: invited / top),
        _Bar(
          key: const Key('mod invite game'),
          label: 'Finished a game',
          value: '$played${_pct(played, invited)}',
          share: played / top,
        ),
        if (dead > 0)
          _Small(
            '$dead more opened a link to a party that had already ended.',
            key: const Key('mod dead links'),
          ),
        ModHeading('People a day', note: 'last $window days, Pacific time'),
        DailyChart(
          key: const Key('mod chart people'),
          days: days,
          series: const [('active', 'Players'), ('new', 'New')],
        ),
        ModHeading('Games', note: 'started, last $window days'),
        if (games.isEmpty)
          const ModBlank('No games yet', icon: Icons.casino_rounded)
        else
          for (final g in games)
            _Bar(
              key: Key('mod game ${g['game']}'),
              label: switch (g['game']) {
                'cash' => 'Poker table',
                'bj' => 'Blackjack table',
                'blackjack' => 'Blackjack Showdown',
                final id => gameName('$id'),
              },
              value: switch (g['game']) {
                'cash' || 'bj' => '${g['started']} sat down',
                _ => '${g['started']} · ${g['finished']} finished',
              },
              share: (asInt(g['started']) ?? 0) / most,
            ),
        const ModHeading('How to read this'),
        for (final line in [
          'Counted since ${dayOfMonthLabel('${data['since']}')}. Players from before then aren’t followed.',
          'New: chose a name for the first time. The newest players are still on their way, so their steps '
              'can go up for two weeks.',
          'A game: a party game played to the end. Games against bots happen on the device and never '
              'reach the referee, so someone who only plays those counts as not having finished one.',
          'By an invite: joined someone else’s party within an hour of being new, by link or by code. '
              'Friend links aren’t counted.',
          'Back next day: opened Duel 18 to 48 hours later (${span(day)}). '
              'Back next week: 7 to 14 days later (${span(week)}).',
          'Play’s test robots count as new players, about one a build. A new player on a second device '
              'counts until they link it.',
          'Counts are saved every five minutes, so the last few can be missing; a server crash can lose them. '
              'Nothing here says who anyone is.',
        ])
          _Small(line),
      ],
    );
  }
}

class _Small extends StatelessWidget {
  const _Small(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
    ),
  );
}

/// A count with its bar: the words above, so any length fits.
class _Bar extends StatelessWidget {
  const _Bar({super.key, required this.label, required this.value, required this.share});

  final String label, value;
  final double share;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Toon.text(15, weight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Text(value, style: Toon.text(14, weight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 4),
        ToonMeter(value: share, color: Toon.blue),
      ],
    ),
  );
}
