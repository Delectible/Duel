import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';

/// Admin > Switches: what the moderators can turn on or off without a
/// build (the referee's `config/features`): the shared tables, and the
/// versions behind "Update Duel". Each change asks first and is logged.
class ModFeatures extends StatefulWidget {
  const ModFeatures({super.key, required this.controller, required this.features});

  final ModController controller;
  final Doc features;

  @override
  State<ModFeatures> createState() => _ModFeaturesState();
}

class _ModFeaturesState extends State<ModFeatures> {
  late final _min = TextEditingController(text: '${widget.features['minVersion'] ?? ''}');
  late final _latest = TextEditingController(text: '${widget.features['latestVersion'] ?? ''}');

  @override
  void dispose() {
    _min.dispose();
    _latest.dispose();
    super.dispose();
  }

  bool get _open => widget.features['sharedTables'] == true;

  Future<void> _tables(bool on) async {
    final reason = await confirmAction(
      context,
      title: on ? 'Open the shared tables?' : 'Close the shared tables?',
      text: on
          ? 'Anyone can sit with strangers at the poker and blackjack tables. Only with someone '
                'watching the reports.'
          : 'The lobbies show each player their own tables against bots. People seated now finish '
                'and leave; nobody new sits down. Parties and home tables carry on.',
      go: on ? 'Open them' : 'Close them',
      icon: Icons.table_restaurant_rounded,
      color: on ? Toon.green : Toon.red,
    );
    if (reason == null || !mounted) return;
    await runAction(
      context,
      () => widget.controller.act({
        'kind': 'features',
        'sharedTables': on,
        if (reason.isNotEmpty) 'reason': reason,
      }),
      on ? 'Shared tables open' : 'Shared tables closed',
      undo: () => widget.controller.act({'kind': 'features', 'sharedTables': !on}),
    );
  }

  Future<void> _versions() async {
    final min = _min.text.trim(), latest = _latest.text.trim();
    final reason = await confirmAction(
      context,
      title: 'Save these versions?',
      text:
          '${min.isEmpty ? 'No version is forced to update.' : 'Apps older than $min can’t go on until they update.'} '
          '${latest.isEmpty ? 'Nobody is nudged.' : 'Apps older than $latest are nudged once a day.'}',
      go: 'Save',
      icon: Icons.system_update_rounded,
      color: min.isEmpty ? Toon.blue : Toon.red,
    );
    if (reason == null || !mounted) return;
    await runAction(
      context,
      () => widget.controller.act({
        'kind': 'features',
        'minVersion': min,
        'latestVersion': latest,
        if (reason.isNotEmpty) 'reason': reason,
      }),
      'Versions saved',
    );
  }

  Widget _field(String label, String note, TextEditingController c, Key key) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Toon.text(16, weight: FontWeight.w600)),
      Text(
        note,
        style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 6),
      TextField(
        key: key,
        controller: c,
        maxLength: 14,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: Toon.text(16),
        decoration: modInput('e.g. 2.0.0 (empty: none)').copyWith(counterText: ''),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ModHeading('Switches', note: _open ? 'shared tables open' : 'shared tables closed'),
      ToonBox(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_tables(!_open)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Shared tables', style: Toon.text(16, weight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(
                          'Poker and blackjack tables where strangers sit together',
                          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ModSwitch(
                    key: const Key('mod shared tables'),
                    value: _open,
                    onChanged: (v) => unawaited(_tables(v)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _field(
              'Must update below',
              'Older apps are stopped at an Update screen',
              _min,
              const Key('mod min version'),
            ),
            const SizedBox(height: 10),
            _field(
              'Nudge below',
              'Older apps see a gentle note, once a day',
              _latest,
              const Key('mod latest version'),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: ToonButton(
                key: const Key('mod versions save'),
                color: Toon.yellow,
                onPressed: () => unawaited(_versions()),
                child: const Text('Save versions'),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
