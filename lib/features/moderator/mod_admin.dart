import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';

/// The maintenance notice, the moderators, and the log of every action.
class AdminTab extends StatefulWidget {
  const AdminTab({super.key, required this.data, required this.controller});

  final Doc data;
  final ModController controller;

  @override
  State<AdminTab> createState() => _AdminTabState();
}

class _AdminTabState extends State<AdminTab> {
  late final _message = TextEditingController(text: '${_notice['message'] ?? ''}');
  late var _paused = _notice['paused'] == true;

  Doc get _notice => doc(widget.data['notice']);

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final clearing = _message.text.trim().isEmpty && !_paused;
    final reason = await confirmAction(
      context,
      title: clearing ? 'Clear the notice?' : 'Show this notice?',
      text: clearing
          ? 'Phones stop showing it, and new games can start.'
          : 'Every phone shows it at the top of home${_paused ? ', and no new games start or seats are taken '
                      'until you lift the pause (games already going carry on)' : ''}.',
      go: clearing ? 'Clear' : 'Show it',
    );
    if (reason == null || !mounted) return;
    await runAction(
      context,
      () => widget.controller.act({
        'kind': 'notice',
        'message': _message.text.trim(),
        'paused': _paused,
        if (reason.isNotEmpty) 'reason': reason,
      }),
      clearing ? 'Notice cleared' : 'Notice set',
    );
  }

  static String _what(Doc e) => switch (e['kind']) {
    'register' => 'became a moderator',
    'endParty' => 'ended a party',
    'endMatch' => 'ended a game',
    'standUp' => 'stood a player up',
    'resetTable' => 'reset a table',
    'kick' => 'kicked a player',
    'clearLingering' => 'cleared lingering games',
    'forgetUnnamed' => 'removed unnamed players',
    'forgetPlayer' => 'removed a player',
    'sweep' => 'closed idle parties and games',
    'revokeMod' => 'revoked a moderator',
    'notice' => 'changed the notice',
    'wallet' => 'changed a wallet',
    final k => '$k',
  };

  static String _detail(Doc e) {
    final d = doc(e['detail']);
    return switch (e['kind']) {
      'wallet' => '${chips(asInt(d['before']) ?? 0)} → ${chips(asInt(d['balance']) ?? 0)} pips',
      'clearLingering' || 'sweep' => '${d['games'] ?? 0} games, ${d['parties'] ?? 0} parties',
      'forgetUnnamed' => '${d['forgotten'] ?? 0} removed, ${d['kept'] ?? 0} kept',
      'endParty' => 'code ${d['code'] ?? '?'}${d['endedMatch'] != null ? ', its game ended' : ''}',
      'notice' =>
        d['notice'] == null
            ? 'cleared'
            : '"${doc(d['notice'])['message']}"${doc(d['notice'])['paused'] == true ? ' · paused' : ''}',
      'resetTable' => '${(d['stoodUp'] as List?)?.length ?? 0} stood up',
      _ => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final mods = docs(widget.data['mods']);
    final notice = _notice;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModHeading(
          'Notice',
          note: notice.isEmpty
              ? 'none showing'
              : 'showing since ${ago(asInt(notice['at']))}${notice['paused'] == true ? ' · new games paused' : ''}',
        ),
        ToonBox(
          color: notice['paused'] == true ? Toon.orange.withValues(alpha: 0.35) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('mod notice'),
                controller: _message,
                maxLength: 280,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(hintText: 'e.g. Updating the server: back in 10 minutes'),
              ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pause new games', style: Toon.text(16, weight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          'No new games, rematches or seats at the shared tables',
                          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    key: const Key('mod pause'),
                    value: _paused,
                    onChanged: (v) => setState(() => _paused = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: ToonButton(
                  key: const Key('mod notice save'),
                  color: Toon.yellow,
                  onPressed: () => unawaited(_save()),
                  child: const Text('Save'),
                ),
              ),
            ],
          ),
        ),
        ModHeading('Moderators', note: '${mods.length}'),
        for (final m in mods)
          ModRow(
            title: '${m['name'] ?? 'Moderator'}',
            lines: [
              '${short(m['uid'])} · since ${asInt(m['since']) == null ? '?' : day(asInt(m['since'])!)}',
            ],
            trailing: RowButton(
              'Revoke',
              onPressed: () async {
                final reason = await confirmAction(
                  context,
                  title: 'Revoke ${m['name']}?',
                  text: 'They lose the dashboard (within a few minutes on every server).',
                  go: 'Revoke',
                );
                if (reason == null || !context.mounted) return;
                await runAction(
                  context,
                  () =>
                      c.act({'kind': 'revokeMod', 'uid': m['uid'], if (reason.isNotEmpty) 'reason': reason}),
                  'Revoked',
                );
              },
            ),
          ),
        const ModHeading('Log', note: 'every moderator action, newest first'),
        if (c.log.isEmpty) Text('Nothing yet.', style: Toon.text(15, color: Toon.muted)),
        for (final e in c.log)
          ModRow(
            title: '${e['byName'] ?? 'Moderator'} ${_what(e)}',
            lines: [
              [
                if (e['target'] != null && e['kind'] != 'notice')
                  '${e['target']}'
                      .split(' ')
                      .map((t) => t.contains(':') || t.contains(' ') ? t : short(t))
                      .join(' '),
                if (_detail(e).isNotEmpty) _detail(e),
              ].join(' · '),
              if (e['reason'] != null) '“${e['reason']}”',
              asInt(e['at']) == null ? '' : '${day(asInt(e['at'])!)} · ${ago(asInt(e['at']))}',
            ].where((l) => l.isNotEmpty).toList(),
          ),
        if (c.nextLog != null)
          Center(
            child: ToonButton(
              color: Toon.card,
              onPressed: () => unawaited(c.more(ModTab.admin)),
              child: const Text('50 more'),
            ),
          ),
      ],
    );
  }
}
