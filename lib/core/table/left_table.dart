import 'package:flutter/material.dart';

import '../account/account.dart';
import '../theme/toon.dart';

/// Stood up from a shared cash or Blackjack table for being away: the
/// referee does it once none of your devices has checked in for five
/// minutes (or you've sat out that long), and notes it on the table doc
/// (`idle`: uid -> {at, chips}) until you sit down again. The app says so
/// on launch (instead of reopening the table) and when it comes back to
/// the open table.
abstract final class LeftTable {
  /// The referee's note on table [doc] that [uid] was stood up for being
  /// away ({at, chips: what went back to your balance, once known}), or
  /// null.
  static Map<Object?, Object?>? noteOf(Map<String, Object?>? doc, String? uid) {
    final n = (doc?['idle'] as Map?)?[uid];
    return n is Map ? n : null;
  }
}

/// "You left the cash table: you were away for over 5 minutes, so your
/// chips went back to your balance." [cash]: a cash table (else
/// Blackjack); [note]: the referee's ([LeftTable.noteOf]).
Future<void> showLeftTable(BuildContext context, {required bool cash, Map<Object?, Object?>? note}) {
  final account = AccountScope.maybeRead(context) ?? Account();
  final chips = note?['chips'];
  final back = !cash
      ? 'so you were stood up. Any bet still out was settled as usual.'
      : chips is int && chips > 0
      ? 'so your ${account.money(chips)} in chips went back to your balance.'
      : 'so your chips went back to your ${account.currency.noun}.';
  return showToonDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      child: ToonBox(
        key: const Key('left table'),
        color: Toon.paper,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              cash ? 'You left the cash table' : 'You left the Blackjack table',
              textAlign: TextAlign.center,
              style: Toon.text(22, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'You were away for over 5 minutes, $back',
              textAlign: TextAlign.center,
              style: Toon.text(16, weight: FontWeight.w500),
            ),
            const SizedBox(height: 16),
            ToonButton(
              key: const Key('left table ok'),
              color: Toon.green,
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    ),
  );
}
