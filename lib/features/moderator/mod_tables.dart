import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import '../../core/web/desktop.dart';

/// The shared cash and blackjack tables: who's sitting, what's stuck, and
/// the buttons to stand someone up or reset a table. Check-ins, card
/// dealers and scoreboards are folded away under More.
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
                  text: 'Their chips go back to their pips (mid-hand: once it’s over).',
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
    String last(Object? ms) => ago(asInt(ms), now: now);
    final people = [
      for (final kind in const ['cash', 'bj'])
        for (final t in docs(data[kind])) ...docs(t['people']),
    ].length;
    final stuck = [
      for (final kind in const ['cash', 'bj'])
        for (final t in docs(data[kind]))
          if (t['stuck'] == true) t,
    ].length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          tiles: [
            ('People sitting', '$people', null),
            ('Stuck tables', '$stuck', stuck > 0 ? Toon.red : null),
          ],
        ),
        for (final (title, kind) in const [('Cash tables', 'cash'), ('Blackjack tables', 'bj')]) ...[
          ModHeading(title, note: Desktop.words('tap to stand someone up')),
          for (final t in docs(data[kind]))
            ModRow(
              key: Key('mod table ${t['table']}'),
              title: '${t['name']}',
              color: t['stuck'] == true ? stuckTint() : null,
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
        ModMore(
          title: 'More',
          note: 'check-ins, card dealers, scoreboards',
          children: [
            const ModHeading('Check-ins', note: 'devices at the shared tables'),
            if (docs(data['here']).isEmpty) Text('None.', style: Toon.text(15, color: Toon.muted)),
            for (final h in docs(data['here']))
              ModRow(
                title: '${h['id']}',
                lines: [
                  doc(h['phones']).isEmpty
                      ? 'No devices'
                      : doc(
                          h['phones'],
                        ).entries.map((e) => '${short(e.key)} ${ago(asInt(e.value), span: true)}').join(', '),
                ],
              ),
            for (final (title, key) in const [('Card dealers', 'decks'), ('Scoreboards', 'boards')]) ...[
              ModHeading(title, note: 'Tabletop tools shared in a party'),
              if (docs(data[key]).isEmpty) Text('None.', style: Toon.text(15, color: Toon.muted)),
              for (final d in docs(data[key]))
                ModRow(
                  title: short(d['id']),
                  tags: [if (d['lingering'] == true) const Tag('idle', color: Toon.orange)],
                  lines: ['${d['members']} members · changed ${last(d['last'])}'],
                ),
            ],
          ],
        ),
      ],
    );
  }
}
