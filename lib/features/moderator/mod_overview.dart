import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_people.dart';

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
        StatusLine(attention: docs(data['attention'])),
        if (notice is String && notice.trim().isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Notice on home: $notice',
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
        if (players.isEmpty) Text('Nobody right now.', style: Toon.text(15, color: Toon.muted)),
        for (final p in players) PlayerRow(player: p, controller: controller),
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

/// "All good" in green, or what needs a look (red, or orange for a
/// warning).
class StatusLine extends StatelessWidget {
  const StatusLine({super.key, required this.attention});

  final List<Doc> attention;

  @override
  Widget build(BuildContext context) {
    final red = attention.any((a) => a['level'] == 'red');
    final color = attention.isEmpty
        ? Toon.green
        : red
        ? Toon.red
        : Toon.orange;
    return ToonBox(
      key: const Key('mod status line'),
      color: color,
      child: Row(
        children: [
          Icon(
            attention.isEmpty ? Icons.check_circle_rounded : Icons.warning_rounded,
            size: 30,
            color: Toon.on(color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              attention.isEmpty ? 'All good' : attention.map((a) => a['text']).join(' · '),
              style: Toon.text(19, weight: FontWeight.w700, color: Toon.on(color)),
            ),
          ),
        ],
      ),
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
