import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_people.dart';

/// What kind of thing a log entry is (the log's filter).
enum LogGroup {
  people('People', Icons.person_rounded),
  games('Games', Icons.sports_esports_rounded),
  upkeep('Upkeep', Icons.cleaning_services_rounded),
  admin('Admin', Icons.tune_rounded);

  const LogGroup(this.label, this.icon);
  final String label;
  final IconData icon;

  static LogGroup of(Object? kind) => switch (kind) {
    'endParty' || 'endMatch' || 'resetTable' || 'clearLingering' => games,
    'sweep' || 'forgetUnnamed' => upkeep,
    'notice' || 'words' || 'register' || 'revokeMod' => admin,
    _ => people,
  };
}

/// A span a moderator picked, in words: "1 hour", "7 days", "until lifted".
String spanWords({int? hours, int? days}) {
  final h = hours ?? (days ?? 0) * 24;
  if (h <= 0) return 'until lifted';
  if (h < 24) return '$h ${h == 1 ? 'hour' : 'hours'}';
  final d = h ~/ 24;
  return '$d ${d == 1 ? 'day' : 'days'}';
}

/// A log entry in words: what was done (after the moderator's name), the
/// details under it, and its mark.
({String did, String detail, IconData icon, Color color}) logWords(Doc e) {
  final d = doc(e['detail']);
  final about = e['about'];
  final who = e['aboutName'] is String
      ? '${e['aboutName']}'
      : about != null
      ? short(about)
      : 'a player';
  String target() => '${e['target'] ?? ''}'
      .split(' ')
      .where((t) => t != about)
      .map((t) => t.contains(':') ? t : short(t))
      .join(' ');
  final left = [
    for (final l in (d['left'] as List?) ?? const []) '$l'.startsWith('party:') ? 'their party' : '$l',
  ];
  final gone = left.isEmpty ? '' : ' · out of ${left.join(' and ')}';
  return switch (e['kind']) {
    'suspend' => (
      did: 'suspended $who',
      detail: '${spanWords(hours: asInt(d['hours']))}$gone',
      icon: Icons.pause_circle_rounded,
      color: Toon.red,
    ),
    'unsuspend' => (
      did: 'lifted $who’s suspension',
      detail: '',
      icon: Icons.play_circle_rounded,
      color: Toon.green,
    ),
    'resetName' => (
      did: 'reset ${d['was'] ?? who}’s name',
      detail:
          'now ${d['name'] ?? '?'} · ${spanWords(days: asInt(d['days']))}'
          '${d['blocked'] == true ? ' · name blocked for everyone' : ''}$gone',
      icon: Icons.badge_rounded,
      color: Toon.orange,
    ),
    'unlockName' => (
      did: 'gave $who their name back',
      detail: '',
      icon: Icons.badge_rounded,
      color: Toon.green,
    ),
    'note' => (
      did: 'noted on $who',
      detail: '“${d['text'] ?? ''}”',
      icon: Icons.sticky_note_2_rounded,
      color: Toon.yellow,
    ),
    'dismissReports' => (
      did: 'dismissed ${(d['ids'] as List?)?.length ?? 0} of $who’s reports',
      detail: '',
      icon: Icons.flag_rounded,
      color: Toon.grey,
    ),
    'reopenReports' => (
      did: 'reopened $who’s reports',
      detail: '',
      icon: Icons.flag_rounded,
      color: Toon.orange,
    ),
    'words' => (
      did: 'changed the blocked words',
      detail: [
        for (final w in (d['block'] as List?) ?? const []) '+$w',
        for (final w in (d['unblock'] as List?) ?? const []) 'no longer $w',
        for (final w in (d['allow'] as List?) ?? const []) 'allow $w',
        for (final w in (d['unallow'] as List?) ?? const []) 'unallow $w',
      ].join(' · '),
      icon: Icons.spellcheck_rounded,
      color: Toon.teal,
    ),
    'wallet' => (
      did: 'changed $who’s pips',
      detail: '${chips(asInt(d['before']) ?? 0)} to ${chips(asInt(d['balance']) ?? 0)}',
      icon: Icons.savings_rounded,
      color: Toon.yellow,
    ),
    'kick' => (did: 'kicked $who', detail: 'party ${target()}', icon: Icons.logout_rounded, color: Toon.red),
    'standUp' => (did: 'stood $who up', detail: target(), icon: Icons.event_seat_rounded, color: Toon.orange),
    'forgetPlayer' => (did: 'removed $who', detail: '', icon: Icons.person_remove_rounded, color: Toon.red),
    'revokeMod' => (
      did: 'revoked $who as a moderator',
      detail: '',
      icon: Icons.shield_rounded,
      color: Toon.red,
    ),
    'register' => (did: 'became a moderator', detail: '', icon: Icons.shield_rounded, color: Toon.purple),
    'endParty' => (
      did: 'ended a party',
      detail: 'code ${d['code'] ?? '?'}${d['endedMatch'] != null ? ', its game ended' : ''}',
      icon: Icons.groups_rounded,
      color: Toon.red,
    ),
    'endMatch' => (
      did: 'ended a${d['game'] != null ? ' ${d['game']}' : ''} game',
      detail: target(),
      icon: Icons.sports_esports_rounded,
      color: Toon.red,
    ),
    'resetTable' => (
      did: 'reset a table',
      detail: '${target()} · ${(d['stoodUp'] as List?)?.length ?? 0} stood up',
      icon: Icons.table_bar_rounded,
      color: Toon.orange,
    ),
    'clearLingering' => (
      did: 'cleared idle games',
      detail: '${d['games'] ?? 0} games, ${d['parties'] ?? 0} parties · ${e['target'] ?? ''}',
      icon: Icons.cleaning_services_rounded,
      color: Toon.orange,
    ),
    'sweep' => (
      did: 'closed idle parties and games',
      detail: '${d['games'] ?? 0} games, ${d['parties'] ?? 0} parties',
      icon: Icons.cleaning_services_rounded,
      color: Toon.grey,
    ),
    'forgetUnnamed' => (
      did: 'removed unnamed players',
      detail: '${d['forgotten'] ?? 0} removed, ${d['kept'] ?? 0} kept',
      icon: Icons.person_off_rounded,
      color: Toon.orange,
    ),
    'notice' => (
      did: d['notice'] == null ? 'cleared the notice' : 'set the notice',
      detail: d['notice'] == null
          ? ''
          : '“${doc(d['notice'])['message']}”${doc(d['notice'])['paused'] == true ? ' · new games paused' : ''}',
      icon: Icons.campaign_rounded,
      color: Toon.blue,
    ),
    final k => (did: '$k', detail: target(), icon: Icons.bolt_rounded, color: Toon.grey),
  };
}

/// One log entry: who did what to whom, the details, why, and when. A tap
/// opens the player it was about.
class LogRow extends StatelessWidget {
  const LogRow({super.key, required this.entry, this.controller, this.byLine = true});

  final Doc entry;

  /// With it, a tap opens the player the entry is about.
  final ModController? controller;

  /// Whether to say who did it (a player's own history says it small).
  final bool byLine;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final w = logWords(e);
    final at = asInt(e['at']);
    final about = e['about'];
    final c = controller;
    return Padding(
      key: Key('mod log ${e['id']}'),
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: c == null || about is! String ? null : () => showPlayerSheet(context, c, about),
        child: ToonBox(
          shadow: 3,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 30,
                height: 30,
                margin: const EdgeInsets.only(top: 1),
                decoration: BoxDecoration(
                  color: w.color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Toon.ink, width: 2),
                ),
                child: Icon(w.icon, size: 17, color: Toon.on(w.color)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      byLine ? '${e['byName'] ?? 'Moderator'} ${w.did}' : _capital(w.did),
                      style: Toon.text(15, weight: FontWeight.w700),
                    ),
                    if (w.detail.isNotEmpty) Text(w.detail, style: Toon.text(13, weight: FontWeight.w500)),
                    if (e['reason'] != null)
                      Text('“${e['reason']}”', style: Toon.text(13, weight: FontWeight.w500)),
                    Text(
                      [
                        if (!byLine) 'by ${e['byName'] ?? 'Moderator'}',
                        if (at != null) '${day(at)} · ${ago(at)}',
                      ].join(' · '),
                      style: Toon.text(12, weight: FontWeight.w500, color: Toon.muted),
                    ),
                  ],
                ),
              ),
              if (c != null && about is String)
                Padding(
                  padding: const EdgeInsets.only(left: 4, top: 4),
                  child: Icon(Icons.chevron_right_rounded, color: Toon.muted),
                ),
            ],
          ),
        ),
      ).clickable,
    );
  }

  static String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// Every moderator action, newest first: filter by moderator, by kind, or
/// by a word (a name, an id, a code); 50 at a time.
class LogTab extends StatefulWidget {
  const LogTab({super.key, required this.controller});

  final ModController controller;

  @override
  State<LogTab> createState() => _LogTabState();
}

class _LogTabState extends State<LogTab> {
  final _field = TextEditingController();
  String? _by;
  LogGroup? _group;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  bool _shows(Doc e) {
    if (_by != null && e['byName'] != _by) return false;
    if (_group != null && LogGroup.of(e['kind']) != _group) return false;
    final q = _field.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    final w = logWords(e);
    return [
      e['byName'],
      e['aboutName'],
      e['about'],
      e['target'],
      e['reason'],
      w.did,
      w.detail,
    ].any((x) => x != null && '$x'.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final mods = {for (final e in c.log) '${e['byName'] ?? 'Moderator'}'}.toList()..sort();
    final shown = c.log.where(_shows).toList();
    final filtered = _by != null || _group != null || _field.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('mod log filter'),
          controller: _field,
          style: Toon.text(16),
          decoration: modInput('Filter: a name, an id, a code, a word', icon: Icons.filter_list_rounded),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        ModChoice<LogGroup?>(
          name: 'log kind',
          options: [('Everything', null), for (final g in LogGroup.values) (g.label, g)],
          value: _group,
          onChanged: (g) => setState(() => _group = g),
        ),
        if (mods.length > 1) ...[
          const SizedBox(height: 8),
          ModChoice<String?>(
            name: 'log by',
            options: [('Anyone', null), for (final m in mods) (m, m)],
            value: mods.contains(_by) ? _by : null,
            onChanged: (m) => setState(() => _by = m),
          ),
        ],
        ModHeading(
          'Log',
          note: filtered ? '${shown.length} of the ${c.log.length} loaded' : 'newest first · kept 90 days',
        ),
        if (shown.isEmpty && !c.loading.contains(ModTab.log))
          ModBlank(
            filtered ? 'Nothing matches' : 'Nothing logged yet',
            note: filtered
                ? (c.nextLog != null ? 'Only what’s loaded is searched: load more below.' : null)
                : 'Everything a moderator does shows up here.',
            icon: Icons.receipt_long_rounded,
          ),
        for (final e in shown)
          Appear(
            key: ValueKey(e['id']),
            child: LogRow(entry: e, controller: c),
          ),
        if (c.nextLog != null)
          Center(
            child: ToonButton(
              key: const Key('mod more log'),
              color: Toon.card,
              onPressed: () => unawaited(c.more(ModTab.log)),
              child: const Text('50 more'),
            ),
          ),
      ],
    );
  }
}
