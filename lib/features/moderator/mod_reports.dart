import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_people.dart';

/// What players have flagged: a card per reported player, the latest
/// first, with what they were reported for and by whom. Reset their name,
/// suspend them, or dismiss: each empties the card (and can be undone).
class ReportsTab extends StatelessWidget {
  const ReportsTab({super.key, required this.data, required this.controller});

  final Doc data;
  final ModController controller;

  Future<void> _dismiss(BuildContext context, Doc g) async {
    final n = asInt(g['count']) ?? 0;
    final reason = await confirmAction(
      context,
      title: 'Dismiss ${n == 1 ? 'this report' : 'these $n reports'}?',
      text: 'Nothing happens to ${g['name']}. The reports stay in their history for 30 days.',
      go: 'Dismiss',
      icon: Icons.flag_rounded,
      color: Toon.yellow,
    );
    if (reason == null || !context.mounted) return;
    Doc? done;
    await runAction(
      context,
      () async => done = await controller.act({
        'kind': 'dismissReports',
        'uid': g['uid'],
        if (reason.isNotEmpty) 'reason': reason,
      }),
      'Dismissed',
      undo: () =>
          controller.act({'kind': 'reopenReports', 'uid': g['uid'], 'ids': done?['ids'], 'reason': 'Undo'}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = docs(data['groups']);
    final open = asInt(data['open']) ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModHeading(
          groups.isEmpty
              ? 'Reports'
              : '${groups.length} ${groups.length == 1 ? 'player' : 'players'} reported',
          note: open == 0
              ? null
              : '$open open ${open == 1 ? 'report' : 'reports'}${data['full'] == true ? ' (the first 200)' : ''}',
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (groups.isEmpty)
                const ModBlank(
                  'No open reports',
                  note:
                      'Players can report someone from their party or a shared table. '
                      'What they send lands here.',
                  icon: Icons.verified_rounded,
                ),
              for (final g in groups)
                Appear(
                  key: ValueKey(g['uid']),
                  child: _ReportCard(
                    group: g,
                    controller: controller,
                    onDismiss: () => unawaited(_dismiss(context, g)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.group, required this.controller, required this.onDismiss});

  final Doc group;
  final ModController controller;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final g = group;
    final uid = '${g['uid']}';
    final name = '${g['name'] ?? 'Player'}';
    final count = asInt(g['count']) ?? 0;
    final reasons = doc(g['reasons']);
    final held = doc(g['held']);
    final others = [
      for (final n in (g['names'] as List?) ?? const [])
        if (n != name) '“$n”',
    ];
    final reporters = <String>{for (final r in docs(g['reporters'])) '${r['name'] ?? short(r['uid'])}'};
    final first = asInt(g['first']), latest = asInt(g['latest']);
    Widget button(String label, IconData icon, Color color, VoidCallback onPressed, Key key) => ToonButton(
      key: key,
      color: color,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 6),
          Text(label, style: Toon.text(14)),
        ],
      ),
    );
    return Padding(
      key: Key('mod report $uid'),
      padding: const EdgeInsets.only(bottom: 10),
      child: ToonBox(
        shadow: 3,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              key: Key('mod report open $uid'),
              behavior: HitTestBehavior.opaque,
              onTap: () => showPlayerSheet(context, controller, uid),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: count >= 3 ? Toon.red : Toon.orange,
                      shape: BoxShape.circle,
                      border: Border.all(color: Toon.ink, width: 2),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '$count',
                      style: Toon.text(
                        17,
                        weight: FontWeight.w700,
                        color: Toon.on(count >= 3 ? Toon.red : Toon.orange),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 4,
                      children: [
                        Text(name, style: Toon.text(19, weight: FontWeight.w700)),
                        if (held['sus'] != null) const Tag('suspended', color: Toon.red),
                        if (held['name'] != null) const Tag('name reset', color: Toon.orange),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: Toon.muted),
                ],
              ),
            ).clickable,
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in reasons.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Toon.grey.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${reasonWords(e.key)}${(asInt(e.value) ?? 1) > 1 ? ' ×${e.value}' : ''}',
                      style: Toon.text(13, weight: FontWeight.w600),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (others.isNotEmpty) 'also seen as ${others.join(', ')}',
                if (((g['where'] as List?) ?? const []).isNotEmpty) ((g['where']! as List).join(', ')),
                'by ${reporters.take(4).join(', ')}${reporters.length > 4 ? ' and ${reporters.length - 4} more' : ''}',
                latest == null
                    ? ''
                    : first != null && first != latest
                    ? 'latest ${ago(latest)}, first ${ago(first)}'
                    : ago(latest),
              ].where((x) => x.isNotEmpty).join(' · '),
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (held['name'] == null)
                  button(
                    'Reset name',
                    Icons.badge_rounded,
                    Toon.orange,
                    () => unawaited(resetPlayerName(context, controller, uid, name)),
                    Key('mod report rename $uid'),
                  ),
                if (held['sus'] == null)
                  button(
                    'Suspend',
                    Icons.pause_circle_rounded,
                    Toon.red,
                    () => unawaited(suspendPlayer(context, controller, uid, name)),
                    Key('mod report suspend $uid'),
                  ),
                button('Dismiss', Icons.done_rounded, Toon.card, onDismiss, Key('mod report dismiss $uid')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
