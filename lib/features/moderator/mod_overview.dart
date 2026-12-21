import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_people.dart';
import '../../core/web/desktop.dart';

/// The first tab: one line that says whether anything needs a look, the
/// main numbers, the free tier in a line each, the last sweep and who's
/// online; the rest folded away under More.
class OverviewTab extends StatelessWidget {
  const OverviewTab({super.key, required this.data, required this.controller});

  final Doc data;
  final ModController controller;

  @override
  Widget build(BuildContext context) {
    final players = docs(data['players']);
    final free = docs(data['free']);
    final notice = data['notice'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatusLine(
          attention: docs(data['attention']),
          onTap: (tab) {
            final t = ModTab.values.asNameMap()[tab];
            if (t != null) controller.tab = t;
          },
        ),
        if (notice is String && notice.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Notice on home: $notice'
            '${asInt(data['noticeUntil']) != null ? ' (clears in ${ago(asInt(data['noticeUntil'])! - DateTime.now().millisecondsSinceEpoch, span: true)})' : ''}',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
        ],
        const SizedBox(height: 12),
        StatGrid(
          tiles: [
            ('Online now', '${asInt(data['online']) ?? 0}', players.isEmpty ? null : Toon.green),
            ('In a game', '${asInt(data['playing']) ?? 0}', null),
            ('Parties open', compact(asNum(data['parties']) ?? 0), null),
            (
              'Live games',
              compact(asNum(data['liveGames']) ?? 0),
              (asInt(data['stuckGames']) ?? 0) > 0 ? Toon.red : null,
            ),
            ('Played today', compact(asNum(data['playedToday']) ?? 0), null),
            ('Players', compact(asNum(data['total']) ?? 0), null),
            if (data.containsKey('reportsOpen')) ...[
              (
                'Open reports',
                '${asInt(data['reportsOpen']) ?? 0}',
                (asInt(data['reportsOpen']) ?? 0) > 0 ? Toon.orange : null,
              ),
              ('Suspended', '${asInt(data['suspended']) ?? 0}', null),
            ],
          ],
        ),
        ModHeading('Free tier', note: data['freeExact'] == true ? null : 'estimates'),
        for (final f in free) _FreeLine(line: f),
        if (free.isEmpty) Text('Nothing measured yet.', style: Toon.text(14, color: Toon.muted)),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: ToonButton(
            key: const Key('mod to usage'),
            color: Toon.card,
            radius: 10,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            onPressed: () => controller.tab = ModTab.usage,
            child: Text('Details in Usage', style: Toon.text(14)),
          ),
        ),
        const ModHeading('Upkeep'),
        Text(
          sweepLine(doc(data['sweep'])),
          key: const Key('mod sweep'),
          style: Toon.text(15, weight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          nextSweepLine(asInt(data['nextSweep'])),
          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
        ),
        const ModHeading('Online now', note: 'in the app in the last 2 minutes'),
        if (players.isEmpty)
          const ModBlank(
            'Nobody right now',
            note: 'People show here while Duel is open.',
            icon: Icons.bedtime_rounded,
          ),
        for (final p in players)
          Appear(
            key: ValueKey(p['uid']),
            child: PlayerRow(player: p, controller: controller),
          ),
        ModMore(
          title: 'More',
          note: 'what people are doing, versions, platforms',
          children: [
            ModPairs(
              children: [
                CountChips(title: 'Doing now', counts: data['byKind'], name: (k) => doing({'kind': k})),
                CountChips(title: 'Games now', counts: data['byGame']),
                CountChips(title: 'App versions (last day)', counts: data['versions']),
                CountChips(title: 'Platforms (last day)', counts: data['platforms']),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${asInt(data['seenToday']) ?? 0} seen today (since midnight Pacific) · '
              '${asInt(data['seenDay']) ?? 0} in the last 24 hours (counted up to 200)',
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
          ],
        ),
      ],
    );
  }
}

/// "All good" in green, or what needs a look: a line each, red first
/// (orange for a warning); a tap opens the tab that deals with it.
class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.attention, this.onTap});

  final List<Doc> attention;
  final void Function(String tab)? onTap;

  @override
  Widget build(BuildContext context) {
    if (attention.isEmpty) {
      return ToonBox(
        key: const Key('mod status line'),
        color: Toon.green,
        child: Row(
          children: [
            Icon(Icons.check_circle_rounded, size: 30, color: Toon.on(Toon.green)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'All good',
                style: Toon.text(19, weight: FontWeight.w700, color: Toon.on(Toon.green)),
              ),
            ),
          ],
        ),
      );
    }
    final sorted = [...attention]
      ..sort((a, b) => (a['level'] == 'red' ? 0 : 1).compareTo(b['level'] == 'red' ? 0 : 1));
    return Column(
      key: const Key('mod status line'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in sorted)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Builder(
              builder: (context) {
                final color = a['level'] == 'red' ? Toon.red : Toon.orange;
                final tab = a['tab'];
                return GestureDetector(
                  key: Key('mod attention ${tab ?? ''}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: tab is String && onTap != null ? () => onTap!(tab) : null,
                  child: ToonBox(
                    color: color,
                    shadow: 3,
                    padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                    child: Row(
                      children: [
                        Icon(
                          a['level'] == 'red' ? Icons.error_rounded : Icons.warning_rounded,
                          size: 24,
                          color: Toon.on(color),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${a['text']}',
                            style: Toon.text(17, weight: FontWeight.w700, color: Toon.on(color)),
                          ),
                        ),
                        if (tab is String && onTap != null)
                          Icon(Icons.chevron_right_rounded, color: Toon.on(color)),
                      ],
                    ),
                  ),
                ).clickable;
              },
            ),
          ),
      ],
    );
  }
}

/// One free-tier limit in a line: "Document reads today: 4% of free · on
/// course for 9%".
class _FreeLine extends StatelessWidget {
  const _FreeLine({required this.line});

  final Doc line;

  static String _pct(num r) {
    final p = r * 100;
    return p > 0 && p < 1 ? 'under 1%' : '${p.round()}%';
  }

  @override
  Widget build(BuildContext context) {
    final share = asNum(line['share']) ?? 0;
    final heading = asNum(line['heading']) ?? share;
    final when = switch (line['period']) {
      'day' => ' today',
      'month' => ' this month',
      _ => '',
    };
    final color = heading >= 0.8
        ? Toon.red
        : heading >= 0.4
        ? Toon.yellow
        : Toon.green;
    return Padding(
      key: Key('mod free ${line['id']}'),
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Toon.ink, width: 1.5),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${line['label']}$when: ${_pct(share)} of free'
              '${line['period'] != 'now' && heading > share ? ' · on course for ${_pct(heading)}' : ''}',
              style: Toon.text(15, weight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// The last sweep in words: when, and what it tidied.
String sweepLine(Doc sweep, {DateTime? now}) {
  final at = asInt(sweep['at']);
  if (at == null) return 'No sweep yet';
  final r = doc(sweep['result']);
  String n(String key, String one, String many) {
    final k = asInt(r[key]) ?? 0;
    return k == 0 ? '' : '$k ${k == 1 ? one : many}';
  }

  final did = [
    n('games', 'game ended', 'games ended'),
    n('parties', 'party closed', 'parties closed'),
    n('tools', 'scoreboard or deck cleared', 'scoreboards and decks cleared'),
    n('hands', 'leftover hand cleared', 'leftover hands cleared'),
  ].where((s) => s.isNotEmpty);
  return 'Last sweep ${ago(at, now: now)}: ${did.isEmpty ? 'nothing to tidy' : did.join(', ')}';
}

/// When the next sweep is due (it runs on the next call after that).
String nextSweepLine(int? next, {DateTime? now}) {
  final left = next == null ? null : next - (now ?? DateTime.now()).millisecondsSinceEpoch;
  return left == null || left <= 0 || left > 3600000
      ? 'Next sweep within the hour'
      : 'Next sweep in about ${ago(left, span: true)}';
}
