import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/online/party.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';

/// Admin > Errors (1.13): what apps and the referee tripped over, the
/// same error from many devices as one row with a count (the referee's
/// `oops/`, kept 14 days past the last time seen). Newest first, or the
/// most seen; a tap shows the stack, the versions it was seen in and the
/// last lines of the app's log. Nothing here says whose device it was.
class ModOops extends StatefulWidget {
  const ModOops({super.key, required this.oops});

  final List<Doc> oops;

  @override
  State<ModOops> createState() => _ModOopsState();
}

class _ModOopsState extends State<ModOops> {
  var _byCount = false;

  static String _seenIn(Object? counts) {
    final m = doc(counts).entries.where((e) => e.key.isNotEmpty).toList()
      ..sort((a, b) => (asInt(b.value) ?? 0).compareTo(asInt(a.value) ?? 0));
    return m.map((e) => '${e.key} ×${e.value}').join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final list = [...widget.oops];
    if (_byCount) list.sort((a, b) => (asInt(b['count']) ?? 0).compareTo(asInt(a['count']) ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModHeading('Errors', note: list.isEmpty ? null : 'from apps and the referee, last 14 days'),
        if (list.isEmpty)
          const ModBlank(
            'No errors reported',
            key: Key('mod oops none'),
            icon: Icons.check_circle_rounded,
            note: 'Apps say here when something breaks.',
          )
        else ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToonButton(
                key: const Key('mod oops sort'),
                color: Toon.card,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                onPressed: () => setState(() => _byCount = !_byCount),
                child: Text(_byCount ? 'Most seen first' : 'Newest first', style: Toon.text(15)),
              ),
            ),
          ),
          for (final o in list)
            ModRow(
              key: Key('mod oops ${o['id']}'),
              title: '${o['error']}'.split('\n').first,
              leading: Icon(
                o['source'] == 'server' ? Icons.dns_rounded : Icons.bug_report_rounded,
                color: o['source'] == 'server' ? Toon.red : Toon.orange,
              ),
              lines: [
                '×${o['count'] ?? 1} · last ${ago(asInt(o['last']))} · first ${ago(asInt(o['first']))}',
                if (_seenIn(o['versions']).isNotEmpty) 'Seen in ${_seenIn(o['versions'])}',
              ],
              onTap: () => showToonSheet<void>(context, builder: (_) => _OopsDetail(o)),
            ),
        ],
      ],
    );
  }
}

class _OopsDetail extends StatelessWidget {
  const _OopsDetail(this.o);

  final Doc o;

  @override
  Widget build(BuildContext context) {
    final log = [for (final l in (o['log'] as List?) ?? const []) '$l'];
    final all = [
      '${o['error']}',
      '×${o['count']} · versions ${_ModOopsState._seenIn(o['versions'])} · '
          'on ${_ModOopsState._seenIn(o['platforms'])} · ${_ModOopsState._seenIn(o['screens'])}',
      '',
      '${o['stack']}',
      if (log.isNotEmpty) ...['', ...log],
    ].join('\n');
    return ListView(
      key: const Key('mod oops detail'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Text('${o['error']}', style: Toon.text(18, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final (label, value) in [
          ('Seen', '×${o['count'] ?? 1}, last ${ago(asInt(o['last']))}, first ${ago(asInt(o['first']))}'),
          ('From', o['source'] == 'server' ? 'the referee' : 'apps'),
          ('Seen in versions', _ModOopsState._seenIn(o['versions'])),
          ('On', _ModOopsState._seenIn(o['platforms'])),
          (o['source'] == 'server' ? 'Route' : 'Screens', _ModOopsState._seenIn(o['screens'])),
        ])
          if (value.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text.rich(
                TextSpan(
                  text: '$label  ',
                  style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                  children: [
                    TextSpan(
                      text: value,
                      style: Toon.text(14, weight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 12),
        Text('Stack', style: Toon.text(15, weight: FontWeight.w700)),
        SelectableText(
          '${o['stack']}',
          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
        ),
        if (log.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('The app’s last lines', style: Toon.text(15, weight: FontWeight.w700)),
          SelectableText(
            log.join('\n'),
            style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
          ),
        ],
        const SizedBox(height: 16),
        ToonButton(
          key: const Key('mod oops copy'),
          color: Toon.card,
          onPressed: () {
            Clipboard.setData(ClipboardData(text: all));
            toonSnack(context, 'Copied');
          },
          child: const Text('Copy'),
        ),
      ],
    );
  }
}
