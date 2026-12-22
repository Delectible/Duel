import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../account/account.dart';
import 'party.dart';

/// The moderators' switches as this app last heard them (the referee's
/// `config/features`, sent with every hello's answer and each lobby's):
/// whether the shared tables are open, and the versions behind the update
/// prompts. Remembered on the device, so the next start knows at once.
class Features extends ChangeNotifier {
  Features._(this._account) {
    try {
      final saved = _account.deviceNote(_note);
      if (saved != null) _take((jsonDecode(saved) as Map).cast<String, Object?>(), save: false);
    } on Object {
      // Unreadable: as if never heard.
    }
  }

  final Account _account;
  static const _note = 'features';
  static final _of = Expando<Features>();

  /// One for each [party] service (null: no online).
  static Features? of(PartyService? party) => party == null ? null : _of[party] ??= Features._(party.account);

  /// Null: not heard yet (lobbies ask and find out).
  bool? sharedTables;

  /// Apps older than this must update; older than [latestVersion] are nudged.
  String? minVersion, latestVersion;

  /// An answer from the referee: `features` (hello) or `shared` (a lobby).
  void heard(Doc answer) {
    final f = answer['features'];
    if (f is Map) {
      _take(f.cast<String, Object?>());
    } else if (answer['shared'] is bool && answer['shared'] != sharedTables) {
      _take({'sharedTables': answer['shared'], 'minVersion': minVersion, 'latestVersion': latestVersion});
    }
  }

  void _take(Doc f, {bool save = true}) {
    final shared = f['sharedTables'] as bool?;
    final min = f['minVersion'] as String?, latest = f['latestVersion'] as String?;
    if (shared == sharedTables && min == minVersion && latest == latestVersion) return;
    sharedTables = shared;
    minVersion = min;
    latestVersion = latest;
    if (save) {
      _account.setDeviceNote(
        _note,
        jsonEncode({'sharedTables': ?shared, 'minVersion': ?min, 'latestVersion': ?latest}),
      );
    }
    notifyListeners();
  }

  /// [a] is an older version than [b] ("1.12.1" < "2.0.0"; nonsense: no).
  static bool older(String a, String b) {
    List<int>? parts(String v) {
      final p = [for (final s in v.split('+').first.split('.')) int.tryParse(s)];
      return p.isEmpty || p.contains(null) ? null : p.cast<int>();
    }

    final x = parts(a), y = parts(b);
    if (x == null || y == null) return false;
    for (var i = 0; i < 3; i++) {
      final m = i < x.length ? x[i] : 0, n = i < y.length ? y[i] : 0;
      if (m != n) return m < n;
    }
    return false;
  }
}
