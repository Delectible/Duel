import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';

/// Parties, live games and the shared tables; what's lingering or stuck,
/// and the buttons to clear it.
class TablesTab extends StatelessWidget {
  const TablesTab({super.key, required this.data, required this.controller});

  final Doc data;
  final ModController controller;

  Future<void> _do(
    BuildContext context, {
    required String title,
    required String text,
    required Doc body,
    required String done,
    String go = 'Do it',
  }) async {
    final reason = await confirmAction(context, title: title, text: text, go: go);
    if (reason == null || !context.mounted) return;
    await runAction(context, () => controller.act({...body, if (reason.isNotEmpty) 'reason': reason}), done);
  }

  Future<void> _people(
    BuildContext context,
    String title,
    List<Doc> people,
    Doc Function(Doc p) body,
    String verb,
  ) => showToonSheet<void>(
    context,
    height: 0.6,
    builder: (sheet) => ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        Text(title, style: Toon.text(22, weight: FontWeight.w700)),
        const SizedBox(height: 10),
        if (people.isEmpty) Text('Nobody (bots only).', style: Toon.text(15, color: Toon.muted)),
        for (final p in people)
          ModRow(
            title: '${p['name'] ?? 'Player'}',
            lines: [short(p['uid']), if (p['stack'] != null) '${chips(asInt(p['stack']) ?? 0)} chips'],
            tags: [
              if (p['away'] == true) Tag('away', color: Toon.grey),
              if (p['out'] == true) Tag('sitting out', color: Toon.grey),
            ],
            trailing: RowButton(
              verb,
              onPressed: () async {
                Navigator.of(sheet).pop();
                await _do(
                  context,
                  title: '$verb ${p['name']}?',
                  text: verb == 'Kick'
                      ? 'As if they left the party: a game they’re in carries on without them.'
                      : 'Their chips go back to their pips (mid-hand: once it’s over).',
                  body: body(p),
                  done: 'Done',
                );
              },
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final matches = docs(data['matches']);
    final parties = docs(data['parties']);
    final hours = asInt(data['hours']) ?? controller.hours;
    String last(Object? ms) => ago(asInt(ms), now: now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Lingering after', style: Toon.text(15)),
            for (final h in const [1, 6, 24, 72])
              ToonButton(
                key: Key('mod hours $h'),
                color: h == hours ? Toon.yellow : Toon.card,
                radius: 10,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                onPressed: () => controller.lingerHours(h),
                child: Text('$h h', style: Toon.text(14)),
              ),
            ToonButton(
              key: const Key('mod clear lingering'),
              color: Toon.red,
              radius: 10,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              onPressed: () => unawaited(
                _do(
                  context,
                  title: 'Clear everything idle for $hours h?',
                  text:
                      'Live games nobody has touched for $hours hours end (stakes back to those still in), '
                      'and parties unchanged for $hours hours close.',
                  body: {'kind': 'clearLingering', 'hours': hours},
                  done: 'Cleared',
                  go: 'Clear',
                ),
              ),
              child: Text('Clear lingering', style: Toon.text(14)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        StatGrid(
          tiles: [
            ('Parties', compact(asNum(data['partyCount']) ?? 0), null),
            (
              'Lingering parties',
              compact(asNum(data['lingeringParties']) ?? 0),
              (asInt(data['lingeringParties']) ?? 0) > 0 ? Toon.orange : null,
            ),
            ('Live games', compact(asNum(data['liveCount']) ?? 0), null),
            (
              'Stuck games',
              '${matches.where((m) => m['stuck'] == true).length}',
              matches.any((m) => m['stuck'] == true) ? Toon.red : null,
            ),
            ('All games kept', compact(asNum(data['matchCount']) ?? 0), null),
          ],
        ),
        ModHeading('Live games', note: matches.length >= 50 ? 'the 50 latest' : null),
        if (matches.isEmpty) Text('None.', style: Toon.text(15, color: Toon.muted)),
        for (final m in matches)
          ModRow(
            key: Key('mod match ${m['id']}'),
            title: '${m['game']}',
            color: m['stuck'] == true ? Toon.red.withValues(alpha: 0.25) : null,
            tags: [
              if (m['stuck'] == true) const Tag('stuck', color: Toon.red),
              if (m['paused'] == true) const Tag('paused', color: Toon.orange),
              if (m['lingering'] == true) const Tag('lingering', color: Toon.orange),
              if ((asInt(m['stake']) ?? 0) > 0) Tag('stake ${chips(asInt(m['stake'])!)}', color: Toon.yellow),
            ],
            lines: [
              ((m['names'] as List?) ?? const []).join(', '),
              '${m['turn'] != null ? '${m['turn']} to move · ' : ''}last move ${last(m['last'])}'
                  '${(asInt(m['left']) ?? 0) > 0 ? ' · ${m['left']} left' : ''} · ${m['bots']} bots',
            ],
            trailing: RowButton(
              'End',
              onPressed: () => unawaited(
                _do(
                  context,
                  title: 'End this ${m['game']} game?',
                  text: 'Everyone still in gets their stake back, as when the host ends it.',
                  body: {'kind': 'endMatch', 'match': m['id']},
                  done: 'Game ended',
                  go: 'End it',
                ),
              ),
            ),
          ),
        ModHeading('Parties', note: parties.length >= 50 ? 'the 50 latest · tap to kick' : 'tap to kick'),
        if (parties.isEmpty) Text('None.', style: Toon.text(15, color: Toon.muted)),
        for (final p in parties)
          ModRow(
            key: Key('mod party ${p['id']}'),
            title: '${p['code']}',
            tags: [
              if (p['live'] != null) Tag('${p['live']}', color: Toon.green),
              if (p['lingering'] == true) const Tag('lingering', color: Toon.orange),
            ],
            lines: [
              docs(p['members']).map((x) => x['name']).join(', '),
              'host ${p['hostName'] ?? '?'} · ${p['bots']} bots · changed ${last(p['last'])}',
            ],
            onTap: () => unawaited(
              _people(
                context,
                'Party ${p['code']}',
                docs(p['members']),
                (x) => {'kind': 'kick', 'party': p['id'], 'uid': x['uid']},
                'Kick',
              ),
            ),
            trailing: RowButton(
              'End',
              onPressed: () => unawaited(
                _do(
                  context,
                  title: 'End party ${p['code']}?',
                  text: 'Its live game ends (stakes back) and the party closes: its code stops working.',
                  body: {'kind': 'endParty', 'party': p['id']},
                  done: 'Party ended',
                  go: 'End it',
                ),
              ),
            ),
          ),
        for (final (title, kind) in const [('Cash tables', 'cash'), ('Blackjack tables', 'bj')]) ...[
          ModHeading(title, note: 'tap to stand someone up'),
          for (final t in docs(data[kind]))
            ModRow(
              key: Key('mod table ${t['table']}'),
              title: '${t['name']}',
              color: t['stuck'] == true ? Toon.red.withValues(alpha: 0.25) : null,
              tags: [
                if (t['stuck'] == true) const Tag('stuck', color: Toon.red),
                if (t['handLive'] == true) const Tag('hand on', color: Toon.green),
                if (kind == 'bj' && t['phase'] != 'idle') Tag('${t['phase']}', color: Toon.green),
              ],
              lines: [
                docs(t['people']).isEmpty
                    ? 'Bots only'
                    : docs(t['people'])
                          .map(
                            (x) =>
                                '${x['name']}${x['stack'] != null ? ' (${chips(asInt(x['stack']) ?? 0)})' : ''}',
                          )
                          .join(', '),
                '${t['bots']} bots · ${kind == 'cash' ? '${t['hands']} hands' : 'round ${t['round']}'}'
                    '${t['last'] != null ? ' · last ${last(t['last'])}' : ''}',
              ],
              onTap: () => unawaited(
                _people(
                  context,
                  '${t['name']}',
                  docs(t['people']),
                  (x) => {'kind': 'standUp', 'table': t['table'], 'uid': x['uid']},
                  'Stand up',
                ),
              ),
              trailing: RowButton(
                'Reset',
                onPressed: () => unawaited(
                  _do(
                    context,
                    title: 'Reset the ${t['name']}?',
                    text: kind == 'cash'
                        ? 'The hand in play is called off; everyone is stood up with the chips they '
                              'sat down to it with. The bots carry on.'
                        : 'Everyone is stood up; the dealer finishes the round and pays them.',
                    body: {'kind': 'resetTable', 'table': t['table']},
                    done: 'Table reset',
                    go: 'Reset',
                  ),
                ),
              ),
            ),
        ],
        const ModHeading('Check-ins', note: 'phones at the shared tables'),
        if (docs(data['here']).isEmpty) Text('None.', style: Toon.text(15, color: Toon.muted)),
        for (final h in docs(data['here']))
          ModRow(
            title: '${h['id']}',
            lines: [
              doc(h['phones']).isEmpty
                  ? 'No phones'
                  : doc(
                      h['phones'],
                    ).entries.map((e) => '${short(e.key)} ${ago(asInt(e.value), span: true)}').join(', '),
            ],
          ),
        for (final (title, key) in const [('Card dealers', 'decks'), ('Scoreboards', 'boards')]) ...[
          ModHeading(title),
          if (docs(data[key]).isEmpty) Text('None.', style: Toon.text(15, color: Toon.muted)),
          for (final d in docs(data[key]))
            ModRow(
              title: short(d['id']),
              tags: [if (d['lingering'] == true) const Tag('lingering', color: Toon.orange)],
              lines: ['${d['members']} members · changed ${last(d['last'])}'],
            ),
        ],
      ],
    );
  }
}
