import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../account/account.dart';
import '../app_info.dart';
import '../online/party.dart';
import '../online/screen_kind.dart';
import 'diagnostics.dart';

/// Where reports wait between runs (tests: memory).
abstract class OopsStore {
  Future<List<String>> load();
  Future<void> save(List<String> reports);
}

class PrefsOopsStore implements OopsStore {
  static const key = 'oops.queue';

  @override
  Future<List<String>> load() async => (await SharedPreferences.getInstance()).getStringList(key) ?? const [];

  @override
  Future<void> save(List<String> reports) async =>
      (await SharedPreferences.getInstance()).setStringList(key, reports);
}

/// The error beacon (1.13): an error the app didn't expect (Flutter's,
/// the platform's, a referee call that failed in a way it shouldn't) is
/// sent to the referee (`POST /v1/oops`) so it can be fixed without
/// anyone having to write in. What goes: the error and a trimmed stack,
/// Duel's version, the platform and kind of screen, and the last
/// [logLines] lines of the app's own debug log with your name taken out.
/// No name, nothing typed, no id: the referee keeps none with it.
/// Settings > Your data > Send error reports turns it off.
///
/// It can't flood or loop: each different error once a run ([_seen]), at
/// most [perHour] an hour and [waiting] waiting, one try each time
/// something new is caught or the app starts, and nothing that goes wrong
/// while sending is ever reported.
abstract final class Oops {
  static const perHour = 5;
  static const waiting = 8;
  static const logLines = 20;
  static const _off = 'oops off';

  static PartyService? _party;
  static OopsStore _store = PrefsOopsStore();
  static final _queue = <String>[];
  static final _seen = <String>{};
  static final _times = <DateTime>[];
  static var _sending = false;
  static Timer? _soon;

  /// The clock and the wait before sending (tests).
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;
  @visibleForTesting
  static Duration settle = const Duration(seconds: 4);

  static bool enabled(Account a) => a.deviceNote(_off) == null;
  static void enable(Account a, {required bool on}) {
    a.setDeviceNote(_off, on ? null : '1');
    if (!on) forget();
  }

  /// Reports go through [party] from now on; what waited from the last
  /// run (a crash) goes first.
  static Future<void> attach(PartyService party, {OopsStore? store}) async {
    _party = party;
    if (store != null) _store = store;
    Diagnostics.onError = caught;
    try {
      final saved = await _store.load();
      _queue.insertAll(
        0,
        saved.where((s) => !_queue.contains(s)).take(waiting - _queue.length.clamp(0, waiting)),
      );
    } on Object {
      // Nothing saved.
    }
    if (_queue.isNotEmpty) _later();
  }

  @visibleForTesting
  static void reset() {
    _soon?.cancel();
    _soon = null;
    _party = null;
    _queue.clear();
    _seen.clear();
    _times.clear();
    _sending = false;
    Diagnostics.onError = null;
  }

  /// Drops what's waiting (reports turned off; "Delete my data").
  static void forget() {
    _queue.clear();
    _soon?.cancel();
    _soon = null;
    unawaited(_store.save(const []).catchError((Object _) {}));
  }

  @visibleForTesting
  static int get queued => _queue.length;

  static String _key(String error, String stack) {
    final what = error.split('\n').first.replaceAll(RegExp('[0-9]+'), '#');
    final top = stack.split('\n').where((l) => l.trim().isNotEmpty).take(6).join('\n');
    return '$what\n${top.replaceAll(RegExp('[:#]?[0-9]+'), '')}';
  }

  /// An error nobody handled. Safe to call from anywhere, any number of
  /// times.
  static void caught(String error, StackTrace? stack) {
    try {
      final party = _party;
      if (party == null || _sending || !enabled(party.account)) return;
      final trace = (stack?.toString() ?? '').split('\n').take(30).join('\n');
      if (!_seen.add(_key(error, trace)) || _queue.length >= waiting) return;
      final now = clock();
      _times.removeWhere((t) => now.difference(t) > const Duration(hours: 1));
      if (_times.length >= perHour) return;
      _times.add(now);
      final name = party.account.name;
      String clean(String s) => name.length < 3 ? s : s.replaceAll(name, '·');
      final lines = Diagnostics.lines.toList();
      _queue.add(
        jsonEncode({
          'error': clean(error.length > 300 ? error.substring(0, 300) : error),
          'stack': clean(trace.length > 4000 ? trace.substring(0, 4000) : trace),
          'version': AppInfo.version,
          'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
          'screen': ScreenKind.here.name,
          'log': [
            for (final l in lines.skip(lines.length > logLines ? lines.length - logLines : 0))
              clean(l.length > 240 ? l.substring(0, 240) : l),
          ],
        }),
      );
      unawaited(_store.save([..._queue]).catchError((Object _) {}));
      _later();
    } on Object {
      // Reporting never makes things worse.
    }
  }

  /// A referee call failed in a way that isn't the network or a plain
  /// "no": the server fell over (500), or the answer couldn't be read.
  static void callFailed(String path, Object e) {
    if (path == '/v1/oops') return;
    if (e is OnlineError ? e.status == 500 : e is FormatException || e is TypeError) {
      // Ids out of the path: the same route is the same error.
      final route = path.replaceAll(RegExp('/[A-Za-z0-9_-]{12,}'), '/…');
      caught('Call $route failed: ${e is OnlineError ? '500' : e.runtimeType}', StackTrace.fromString(route));
    }
  }

  static void _later() => _soon ??= Timer(settle, () {
    _soon = null;
    unawaited(_send());
  });

  static Future<void> _send() async {
    final party = _party;
    if (party == null || _sending || _queue.isEmpty) return;
    _sending = true;
    try {
      await party.signedIn();
      while (_queue.isNotEmpty) {
        await party.backend.call('/v1/oops', (jsonDecode(_queue.first) as Map).cast<String, Object?>());
        _queue.removeAt(0);
      }
    } on Object {
      // Offline, or the referee's down: it waits for the next start or
      // the next new error. Never reported, never retried on a timer.
    } finally {
      _sending = false;
      unawaited(_store.save([..._queue]).catchError((Object _) {}));
    }
  }
}
