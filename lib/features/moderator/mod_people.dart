import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/online/party.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';

/// A player in a list; tap for details and actions.
class PlayerRow extends StatelessWidget {
  const PlayerRow({super.key, required this.player, required this.controller});

  final Doc player;
  final ModController controller;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final live = isLive(p);
    return ModRow(
      key: Key('mod player ${p['uid']}'),
      leading: faceOf(p['face']),
      title: '${p['name'] ?? 'Player'}',
      tags: [
        if (live) const Tag('live', color: Toon.green),
        if (p['platform'] != null) Tag('${p['platform']}', color: Toon.teal),
        if (p['version'] != null) Tag('${p['version']}', color: Toon.card),
        if (p['away'] == true) Tag('away', color: Toon.grey),
      ],
      lines: [
        live ? doing(p['doing']) : '${didLast(p['doing'])} · seen ${ago(asInt(p['seen']))}',
        '${short(p['uid'])}${p['friendCode'] != null ? ' · ${p['friendCode']}' : ''}'
            '${p['friends'] != null ? ' · ${p['friends']} friends' : ''}',
      ],
      onTap: () => showPlayerSheet(context, controller, '${p['uid']}'),
    );
  }
}

/// Every player, newest seen first, 50 at a time; search by name, friend
/// code or the start of a uid.
class PlayersTab extends StatefulWidget {
  const PlayersTab({super.key, required this.controller});

  final ModController controller;

  @override
  State<PlayersTab> createState() => _PlayersTabState();
}

class _PlayersTabState extends State<PlayersTab> {
  late final _field = TextEditingController(text: widget.controller.query);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('mod search'),
                controller: _field,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'Name, friend code or uid',
                  prefixIcon: Icon(Icons.search_rounded),
                  isDense: true,
                ),
                onSubmitted: c.search,
              ),
            ),
            const SizedBox(width: 8),
            ToonButton(
              key: const Key('mod search go'),
              color: Toon.yellow,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              onPressed: () => c.search(_field.text),
              child: const Text('Find'),
            ),
          ],
        ),
        ModHeading(
          c.query.isEmpty ? 'Players' : 'Found',
          note: c.query.isEmpty ? 'last seen first' : 'names start with what you typed (capitals count)',
        ),
        if (c.query.isEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: ToonButton(
              key: const Key('mod forget unnamed'),
              color: Toon.red,
              radius: 10,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              onPressed: () => unawaited(_forgetUnnamed(context, c)),
              child: Text('Remove unnamed players', style: Toon.text(14)),
            ),
          ),
        const SizedBox(height: 8),
        if (c.players.isEmpty && !c.loading.contains(ModTab.players))
          Text('Nobody.', style: Toon.text(15, color: Toon.muted)),
        for (final p in c.players) PlayerRow(player: p, controller: c),
        if (c.nextPlayers != null)
          Center(
            child: ToonButton(
              key: const Key('mod more players'),
              color: Toon.card,
              onPressed: () => unawaited(c.more(ModTab.players)),
              child: const Text('50 more'),
            ),
          ),
      ],
    );
  }
}

/// Forgets everyone still called "Player" (never chose a name): test
/// robots and installs left on the welcome screen.
Future<void> _forgetUnnamed(BuildContext context, ModController c) async {
  final reason = await confirmAction(
    context,
    title: 'Remove unnamed players?',
    text:
        'Everyone still called "Player" who never chose a name: Google\'s test robots and installs '
        'left on the welcome screen. Their player, friend code, pips and progress go. Anyone seen in '
        'the last 30 minutes, in a game or with friends is kept.',
    go: 'Remove',
  );
  if (reason == null || !context.mounted) return;
  await runAction(
    context,
    () => c.act({'kind': 'forgetUnnamed', if (reason.isNotEmpty) 'reason': reason}),
    'Removed',
  );
}

/// One player: who, which device, their pips, where they are; and what a
/// moderator can do about them.
Future<void> showPlayerSheet(BuildContext context, ModController c, String uid) => showToonSheet<void>(
  context,
  builder: (context) => _PlayerSheet(controller: c, uid: uid),
);

class _PlayerSheet extends StatefulWidget {
  const _PlayerSheet({required this.controller, required this.uid});

  final ModController controller;
  final String uid;

  @override
  State<_PlayerSheet> createState() => _PlayerSheetState();
}

class _PlayerSheetState extends State<_PlayerSheet> {
  late Future<Doc> _info = widget.controller.player(widget.uid);

  void _reload() => setState(() {
    _info = widget.controller.player(widget.uid);
  });

  Future<void> _act(String title, String text, Doc body, String done, {bool needReason = false}) async {
    final reason = await confirmAction(context, title: title, text: text, needReason: needReason);
    if (reason == null || !mounted) return;
    await runAction(
      context,
      () => widget.controller.act({...body, if (reason.isNotEmpty) 'reason': reason}),
      done,
    );
    if (mounted) _reload();
  }

  /// For a robot with a name or a test player: gone for good, then back to
  /// the list.
  Future<void> _remove(String name) async {
    final reason = await confirmAction(
      context,
      title: 'Remove $name for good?',
      text:
          'Their player, pips, friend code, synced account and friends go. If a real person is behind it, '
          'their app starts again online as a new player.',
      go: 'Remove',
    );
    if (reason == null || !mounted) return;
    final nav = Navigator.of(context);
    await runAction(
      context,
      () => widget.controller.act({
        'kind': 'forgetPlayer',
        'uid': widget.uid,
        if (reason.isNotEmpty) 'reason': reason,
      }),
      'Removed',
    );
    if (mounted) nav.pop();
  }

  Future<void> _wallet(String name) async {
    final amount = TextEditingController();
    final why = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final n = int.tryParse(amount.text.replaceAll(',', '').trim());
          return AlertDialog(
            backgroundColor: Toon.paper,
            title: Text('Change $name’s pips', style: Toon.text(20, weight: FontWeight.w700)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  key: const Key('mod wallet amount'),
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[-0-9,]'))],
                  decoration: const InputDecoration(hintText: 'Amount (minus to take)'),
                  onChanged: (_) => setState(() {}),
                ),
                TextField(
                  key: const Key('mod reason'),
                  controller: why,
                  maxLength: 140,
                  decoration: const InputDecoration(hintText: 'Why? (goes in the log)'),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
              TextButton(
                key: const Key('mod go'),
                onPressed: n == null || n == 0 || why.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(context).pop(true),
                child: Text(n != null && n < 0 ? 'Take ${chips(-n)}' : 'Give ${chips(n ?? 0)}'),
              ),
            ],
          );
        },
      ),
    );
    final n = int.tryParse(amount.text.replaceAll(',', '').trim());
    if (go != true || n == null || !mounted) return;
    await runAction(
      context,
      () =>
          widget.controller.act({'kind': 'wallet', 'uid': widget.uid, 'delta': n, 'reason': why.text.trim()}),
      'Pips changed',
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Doc>(
    future: _info,
    builder: (context, snap) {
      if (snap.hasError) return ModEmpty(error: '${snap.error}');
      final d = snap.data;
      if (d == null) return const ModEmpty(loading: true);
      final p = doc(d['player']);
      final name = '${p['name'] ?? 'Player'}';
      final table = d['table'] as String?;
      final party = d['party'] as String?;
      String when(Object? ms) => ms is int ? '${day(ms)} (${ago(ms)})' : '—';
      final facts = <(String, String)>[
        ('uid', widget.uid),
        (
          'Device',
          '${p['platform'] ?? '?'} · Duel ${p['version'] ?? '?'}${p['push'] == true ? ' · push on' : ''}',
        ),
        if (isLive(p)) ('Doing', doing(p['doing'])) else ('Last', didLast(p['doing'])),
        ('Last seen', when(p['seen'])),
        ('Joined', when(p['created'])),
        ('Friend code', '${p['friendCode'] ?? '—'}'),
        ('Friends', '${p['friends'] ?? '—'}'),
        ('Pips', d['balance'] == null ? 'no wallet yet' : chips(asInt(d['balance'])!)),
      ];
      return ListView(
        key: const Key('mod player sheet'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          Row(
            children: [
              faceOf(p['face'], size: 64),
              const SizedBox(width: 14),
              Expanded(
                child: Text(name, style: Toon.text(26, weight: FontWeight.w700)),
              ),
              if (d['mod'] == true) const Tag('moderator', color: Toon.purple),
            ],
          ),
          if (p['known'] == false)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'No player record for this uid (an older app, or not yet signed in).',
                style: Toon.text(13, color: Toon.muted),
              ),
            ),
          const SizedBox(height: 12),
          for (final (k, v) in facts)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 104,
                    child: Text(k, style: Toon.text(14, color: Toon.muted)),
                  ),
                  Expanded(
                    child: SelectableText(v, style: Toon.text(15, weight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          if (docs(d['devices']).isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Devices', style: Toon.text(16, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            for (final dv in docs(d['devices']))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${dv['label'] ?? dv['platform'] ?? '?'} · added ${when(dv['added'])} · seen ${when(dv['seen'])}'
                  '${dv['push'] == true ? ' · push on' : ''}',
                  style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                ),
              ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              RowButton(
                'Change pips',
                color: Toon.yellow,
                onPressed: d['balance'] == null ? null : () => unawaited(_wallet(name)),
              ),
              if (p['known'] != false && d['mod'] != true)
                RowButton(
                  'Remove player',
                  key: const Key('mod forget player'),
                  color: Toon.red,
                  onPressed: () => unawaited(_remove(name)),
                ),
              if (table != null)
                RowButton(
                  'Stand up from ${table.split(':').last}',
                  onPressed: () => unawaited(
                    _act(
                      'Stand $name up?',
                      'They leave the table; their chips go back to their pips (mid-hand: once it’s over).',
                      {'kind': 'standUp', 'table': table, 'uid': widget.uid},
                      'Stood up',
                    ),
                  ),
                ),
              if (party != null)
                RowButton(
                  'Kick from party',
                  onPressed: () => unawaited(
                    _act(
                      'Kick $name from the party?',
                      'As if they left: a game they’re in carries on without them (their stake is lost).',
                      {'kind': 'kick', 'party': party, 'uid': widget.uid},
                      'Kicked',
                    ),
                  ),
                ),
              if (d['mod'] == true)
                RowButton(
                  'Revoke moderator',
                  onPressed: () => unawaited(
                    _act('Revoke $name?', 'They lose the dashboard (within a few minutes on every server).', {
                      'kind': 'revokeMod',
                      'uid': widget.uid,
                    }, 'Revoked'),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}
