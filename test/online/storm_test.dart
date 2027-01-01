import 'dart:io';

import 'package:duel/core/online/party.dart';
import 'package:flutter_test/flutter_test.dart';

import 'storm.dart';

/// A party never gets stuck: see [Storm]. A few evenings here; for a proper
/// look: `STORM=500 flutter test test/online/storm_test.dart` (`STORM_FROM`:
/// the first seed), and one evening told step by step with `STORM_SEED=n`.
void main() {
  final env = Platform.environment;
  final one = int.tryParse(env['STORM_SEED'] ?? '');
  final from = one ?? int.parse(env['STORM_FROM'] ?? '1');
  final many = one != null ? 1 : int.parse(env['STORM'] ?? '12');

  test('$many stormy evenings: nobody is ever stuck', () {
    PartyService.watchesLobby = true;
    addTearDown(() => PartyService.watchesLobby = false);
    final errors = <String, int>{}, seen = <String, int>{}, faults = <String, int>{};
    final bad = <String>[];
    for (var seed = from; seed < from + many; seed++) {
      final s = evening(seed, log: one != null);
      for (final e in s.errors.entries) {
        errors[e.key] = (errors[e.key] ?? 0) + e.value;
      }
      for (final e in s.seen.entries) {
        seen[e.key] = (seen[e.key] ?? 0) + e.value;
      }
      for (final m in s.store.matches.values) {
        final d = StormStore.decode(m);
        final k = 'games: ${d['game']} ${(d['result'] as Map?)?['reason'] ?? 'live'}';
        seen[k] = (seen[k] ?? 0) + 1;
      }
      if (s.wrong.isEmpty) continue;
      bad.add('seed $seed: ${s.wrong.join('\n         ')}');
      final kind = s.wrong.first.split(':').first;
      faults[kind] = (faults[kind] ?? 0) + 1;
    }
    List<String> sorted(Map<String, int> m) => [
      for (final e in (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
        '  ${e.value}  ${e.key}',
    ];
    if (many > 12 || one != null) {
      // ignore: avoid_print
      print(
        '${sorted(seen).join('\n')}\n-- said to players\n${sorted(errors).join('\n')}\n-- wrong\n${sorted(faults).join('\n')}',
      );
    }
    expect(bad, isEmpty, reason: '${bad.length} of $many evenings went wrong:\n${bad.join('\n')}');
  }, timeout: Timeout.none);
}
