import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_features.dart';
import 'mod_oops.dart';
import 'mod_people.dart';

/// The maintenance notice, who's suspended or renamed, the words blocked
/// in names, and the moderators. (The log has its own tab.)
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

  /// Minutes until it clears itself (0: it stays until cleared).
  var _minutes = 0;

  final _word = TextEditingController();
  final _try = TextEditingController();
  Doc? _tried;

  Doc get _notice => doc(widget.data['notice']);
  ModController get _c => widget.controller;

  @override
  void dispose() {
    _message.dispose();
    _word.dispose();
    _try.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final before = _notice;
    final clearing = _message.text.trim().isEmpty && !_paused;
    final reason = await confirmAction(
      context,
      title: clearing ? 'Clear the notice?' : 'Show this notice?',
      text: clearing
          ? 'Players stop seeing it, and new games can start.'
          : 'Every player sees it at the top of home${_paused ? ', and no new games start or seats are taken '
                          'until the pause ends (games already going carry on)' : ''}.'
                '${_minutes > 0 ? ' It clears itself in ${ago(_minutes * 60000, span: true)}.' : ''}',
      go: clearing ? 'Clear' : 'Show it',
      icon: Icons.campaign_rounded,
      color: clearing ? Toon.yellow : (_paused ? Toon.red : Toon.blue),
    );
    if (reason == null || !mounted) return;
    Doc body(Doc n, {int? minutes}) => {
      'kind': 'notice',
      'message': '${n['message'] ?? ''}',
      'paused': n['paused'] == true,
      if (minutes != null && minutes > 0) 'minutes': minutes,
    };
    final untilBefore = asInt(before['until']);
    await runAction(
      context,
      () => _c.act({
        ...body({'message': _message.text.trim(), 'paused': _paused}, minutes: _minutes),
        if (reason.isNotEmpty) 'reason': reason,
      }),
      clearing ? 'Notice cleared' : 'Notice showing',
      // Back to what was there (with what was left of its time).
      undo: () => _c.act({
        ...body(
          before,
          minutes: untilBefore == null
              ? null
              : ((untilBefore - DateTime.now().millisecondsSinceEpoch) / 60000).ceil(),
        ),
        'reason': 'Undo',
      }),
    );
  }

  Future<void> _words(Doc change, String done, Doc back) => runAction(
    context,
    () => _c.act({'kind': 'words', ...change}),
    done,
    undo: () => _c.act({'kind': 'words', ...back}),
  );

  Future<void> _tryName() async {
    final name = _try.text.trim();
    if (name.isEmpty) return;
    try {
      final r = await _c.tryName(name);
      if (mounted) setState(() => _tried = r);
    } on Object catch (e) {
      if (mounted) setState(() => _tried = {'error': '$e'});
    }
  }

  Widget _wordChips(String key, String list, String empty) {
    final words = [for (final w in (widget.data[list] as List?) ?? const []) '$w'];
    if (words.isEmpty) {
      return Text(
        empty,
        style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final w in words)
          ToonChip(
            key: Key('mod $key $w'),
            label: w,
            onDeleted: () => unawaited(
              list == 'words'
                  ? _words(
                      {
                        'unblock': [w],
                      },
                      '“$w” unblocked',
                      {
                        'block': [w],
                      },
                    )
                  : _words(
                      {
                        'unallow': [w],
                      },
                      '“$w” no longer let through',
                      {
                        'allow': [w],
                      },
                    ),
            ),
          ),
      ],
    );
  }

  void _add(String list) {
    final w = _word.text.trim();
    if (w.isEmpty) return;
    _word.clear();
    unawaited(
      list == 'words'
          ? _words(
              {
                'block': [w],
              },
              '“$w” blocked in names',
              {
                'unblock': [w],
              },
            )
          : _words(
              {
                'allow': [w],
              },
              '“$w” let through',
              {
                'unallow': [w],
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final mods = docs(widget.data['mods']);
    final held = docs(widget.data['held']);
    final notice = _notice;
    final until = asInt(notice['until']);
    final tried = _tried;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModHeading(
          'Notice',
          note: notice.isEmpty
              ? 'none showing'
              : [
                  'showing since ${ago(asInt(notice['at']))}',
                  if (notice['paused'] == true) 'new games paused',
                  if (until != null)
                    'clears in ${ago(until - DateTime.now().millisecondsSinceEpoch, span: true)}',
                ].join(' · '),
        ),
        ToonBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('mod notice'),
                controller: _message,
                maxLength: 280,
                minLines: 1,
                maxLines: 3,
                style: Toon.text(16),
                decoration: modInput('e.g. Updating the server: back in 10 minutes'),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _paused = !_paused),
                child: Row(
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
                    const SizedBox(width: 8),
                    ModSwitch(
                      key: const Key('mod pause'),
                      value: _paused,
                      onChanged: (v) => setState(() => _paused = v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text('Clears itself', style: Toon.text(16, weight: FontWeight.w600)),
              const SizedBox(height: 6),
              ModChoice<int>(
                name: 'notice for',
                options: const [('Never', 0), ('In 1 hour', 60), ('In 6 hours', 360), ('In a day', 1440)],
                value: _minutes,
                onChanged: (m) => setState(() => _minutes = m),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: ToonButton(
                  key: const Key('mod notice save'),
                  color: Toon.yellow,
                  onPressed: () => unawaited(_save()),
                  child: Text(
                    _message.text.trim().isEmpty && !_paused && notice.isNotEmpty ? 'Clear' : 'Save',
                  ),
                ),
              ),
            ],
          ),
        ),
        ModFeatures(
          key: ValueKey('features ${widget.data['features']}'),
          controller: c,
          features: doc(widget.data['features']),
        ),
        if (widget.data['oops'] != null) ModOops(oops: docs(widget.data['oops'])),
        ModHeading('Held', note: held.isEmpty ? null : 'suspended, or their name reset'),
        if (held.isEmpty)
          const ModBlank(
            'Nobody is suspended or renamed',
            note: 'Suspend or rename someone from their player sheet or a report.',
            icon: Icons.sentiment_satisfied_rounded,
          ),
        for (final h in held)
          Appear(
            key: ValueKey(h['uid']),
            child: ModRow(
              key: Key('mod held ${h['uid']}'),
              title: '${doc(h['sus'])['who'] ?? doc(h['name'])['was'] ?? short(h['uid'])}',
              tags: [
                if (h['sus'] != null) const Tag('suspended', color: Toon.red),
                if (h['name'] != null) const Tag('name reset', color: Toon.orange),
              ],
              lines: [
                if (h['sus'] != null)
                  'Suspended · ${left(doc(h['sus'])['until'])} · by ${doc(h['sus'])['byName'] ?? '?'}'
                      '${doc(h['sus'])['reason'] != null ? ' · “${doc(h['sus'])['reason']}”' : ''}',
                if (h['name'] != null)
                  'Shows as ${doc(h['name'])['as']} · ${left(doc(h['name'])['until'])} · by ${doc(h['name'])['byName'] ?? '?'}',
              ],
              trailing: Icon(Icons.chevron_right_rounded, color: Toon.muted),
              onTap: () => showPlayerSheet(context, c, '${h['uid']}'),
            ),
          ),
        const ModHeading('Names', note: 'on top of the built-in list'),
        Text(
          'A name with a blocked word shows to others as “Player” and a number. Words of 5 letters or more '
          'are caught inside longer names too; shorter ones only on their own.',
          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('mod word'),
                controller: _word,
                maxLength: 20,
                style: Toon.text(16),
                decoration: modInput('A word').copyWith(counterText: ''),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            ToonButton(
              key: const Key('mod word block'),
              color: Toon.red,
              radius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              onPressed: _word.text.trim().isEmpty ? null : () => _add('words'),
              child: Text('Block', style: Toon.text(15)),
            ),
            const SizedBox(width: 6),
            ToonButton(
              key: const Key('mod word allow'),
              color: Toon.green,
              radius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              onPressed: _word.text.trim().isEmpty ? null : () => _add('allow'),
              child: Text('Allow', style: Toon.text(15)),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Blocked', style: Toon.text(15, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        _wordChips('blocked', 'words', 'Only the built-in list so far.'),
        const SizedBox(height: 10),
        Text('Always fine', style: Toon.text(15, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        _wordChips('allowed', 'allow', 'Nothing let through specially.'),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('mod try name'),
                controller: _try,
                maxLength: 14,
                style: Toon.text(16),
                decoration: modInput('Try a name', icon: Icons.science_rounded).copyWith(counterText: ''),
                onSubmitted: (_) => unawaited(_tryName()),
              ),
            ),
            const SizedBox(width: 8),
            ToonButton(
              key: const Key('mod try go'),
              color: Toon.card,
              radius: 12,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              onPressed: () => unawaited(_tryName()),
              child: Text('Check', style: Toon.text(15)),
            ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topLeft,
          child: tried == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    key: const Key('mod tried'),
                    children: [
                      Icon(
                        tried['ok'] == true ? Icons.check_circle_rounded : Icons.block_rounded,
                        color: tried['ok'] == true ? Toon.green : Toon.red,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tried['error'] != null
                              ? '${tried['error']}'
                              : tried['ok'] == true
                              ? '“${tried['name']}” is fine.'
                              : '“${tried['name']}” would show as ${tried['shown']} (read as “${tried['caught']}”).',
                          style: Toon.text(14, weight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        ModHeading('Moderators', note: '${mods.length}'),
        for (final m in mods)
          ModRow(
            title: '${m['name'] ?? 'Moderator'}',
            leading: const Icon(Icons.shield_rounded, color: Toon.purple),
            lines: ['since ${asInt(m['since']) == null ? '?' : day(asInt(m['since'])!)}'],
            tags: [Padding(padding: const EdgeInsets.only(left: 8), child: CopyId('${m['uid']}'))],
            trailing: RowButton(
              'Revoke',
              onPressed: () async {
                final reason = await confirmAction(
                  context,
                  title: 'Revoke ${m['name']}?',
                  text:
                      'They lose the dashboard (within a few minutes on every server). They’d need the '
                      'password to come back.',
                  go: 'Revoke',
                  icon: Icons.shield_rounded,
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
      ],
    );
  }
}
