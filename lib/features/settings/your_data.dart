import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/debug/diagnostics.dart';
import '../../core/debug/oops.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/online/social.dart';
import '../../core/theme/toon.dart';

/// Settings > Your data: what Duel keeps about you and the way to remove
/// all of it yourself ("Delete my data": Apple 5.1.1(v), Play's data
/// deletion). No email, no moderator: the referee deletes it on the spot.
class YourDataGroup extends StatelessWidget {
  const YourDataGroup({super.key, this.more = const []});

  /// Rows above the delete row (blocked players, error reports).
  final List<Widget> more;

  @override
  Widget build(BuildContext context) => SettingsGroup(
    title: 'Your data',
    children: [
      ...more,
      SettingsRow.toggle(
        key: const Key('send error reports'),
        switchKey: const Key('send error reports switch'),
        icon: Icons.bug_report_rounded,
        tint: Toon.teal,
        label: 'Send error reports',
        note: 'When Duel trips up, it says what broke. Never who you are.',
        value: Oops.enabled(AccountScope.of(context)),
        onChanged: (v) => Oops.enable(AccountScope.read(context), on: v),
      ),
      SettingsRow.link(
        key: const Key('delete my data'),
        icon: Icons.delete_forever_rounded,
        tint: Toon.red,
        label: 'Delete my data',
        note: 'Everything Duel keeps about you, for good.',
        onTap: () => unawaited(showDeleteMyData(context)),
      ),
    ],
  );
}

/// The word typed to go ahead.
const deleteWord = 'DELETE';

/// Asks, says exactly what goes, and deletes it: the server's copy first
/// (nothing here is touched if that fails), then this device's. Home is
/// the welcome screen again afterwards, as a new player.
Future<void> showDeleteMyData(BuildContext context) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final done = await showToonDialog<bool>(context: context, builder: (_) => const _DeleteDialog());
  if (done != true) return;
  // Settings (and whatever else is open) closes: home shows the welcome.
  navigator.popUntil((r) => r.isFirst);
  final here = navigator.context;
  if (here.mounted) {
    toonSnack(
      here,
      'Deleted. This ${ScreenKind.here.noun} starts afresh.',
      color: Toon.green,
      icon: Icons.check_circle_rounded,
    );
  }
}

class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog();

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final _typed = TextEditingController();
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  bool get _ready => _typed.text.trim().toUpperCase() == deleteWord;

  Future<void> _delete() async {
    if (!_ready || _busy) return;
    final social = Social.of(PartyScope.read(context));
    if (social == null) {
      setState(
        () => _error =
            "Duel isn't connected. Connect to the internet and try again, so the server's copy goes too.",
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await social.deleteMe();
    if (error == null) {
      Diagnostics.clear();
      Oops.forget();
    }
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _busy = false;
        _error = '$error Nothing was deleted.';
      });
      return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final goes = [
      'Your name and face',
      'Your friends, and you from their lists',
      'Your linked devices and their notification tokens',
      'Your ${account.currency.noun}, purchases, record and progress',
      'Your place in a party or at a table',
      'Players you blocked and reports you sent',
    ];
    return ToonDialog(
      key: const Key('delete dialog'),
      icon: Icons.delete_forever_rounded,
      tint: Toon.red,
      title: 'Delete my data?',
      body:
          'This removes everything Duel keeps about you, from the server and from this '
          '${ScreenKind.here.noun}. It can’t be undone.',
      actions: [
        ToonButton(
          key: const Key('delete cancel'),
          color: Toon.card,
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Keep it'),
        ),
        ToonButton(
          key: const Key('delete go'),
          color: Toon.red,
          onPressed: _ready && !_busy ? () => unawaited(_delete()) : null,
          child: Pending(on: _busy, child: const Text('Delete')),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in goes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 3),
                    child: Icon(Icons.remove_circle_rounded, size: 16, color: Toon.red),
                  ),
                  const SizedBox(width: Toon.gap8),
                  Expanded(
                    child: Text(line, style: Toon.text(15, weight: FontWeight.w500)),
                  ),
                ],
              ),
            ),
          const SizedBox(height: Toon.gap8),
          Text(
            'Your other devices start afresh too. A moderator’s pause, if you have one, runs to its end.',
            style: Toon.note,
          ),
          const SizedBox(height: Toon.gap12),
          Text('Type $deleteWord to go ahead.', style: Toon.text(15, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          ToonField(
            controller: _typed,
            fieldKey: const Key('delete typed'),
            hint: deleteWord,
            maxLength: 12,
            capitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => unawaited(_delete()),
          ),
          Fold(
            child: _error == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(top: Toon.gap8),
                    child: Text(
                      _error!,
                      key: const Key('delete error'),
                      style: Toon.text(14, weight: FontWeight.w600, color: Toon.red),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
