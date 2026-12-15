import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../account/account.dart';
import '../account/profile_merge.dart';
import '../session/away.dart';
import 'party.dart';

/// Keeps your account the same on every linked device: follows
/// `profiles/{uid}` (the referee keeps it; only you read it), merges what
/// arrives into the [Account] ([ProfileMerge]), and after changes here
/// saves the merged account back (a few seconds after things settle, and
/// at once when the app goes to the background). The save names the
/// version it merged with; if another device saved since, the referee
/// says so (409) and it merges again. Never in the way: offline, the
/// account just works here and catches up later. A player with nothing on
/// the server yet (the first sync) puts this device's account there.
class ProfileSync {
  ProfileSync(this.party, {this.settle = const Duration(seconds: 5)});

  final PartyService party;

  /// Changes are saved once things settle for this long.
  final Duration settle;

  Account get account => party.account;

  String? _uid;
  StreamSubscription<Doc?>? _sub;

  /// The server's version and data, as last heard (merged in here).
  var _version = 0;
  Map<String, Object?>? _heard;

  /// Heard from the server at least once (its profile, or that there's
  /// none): only then is anything saved.
  var _known = false;

  Timer? _soon, _retry;
  var _saving = false, _again = false, _applying = false, _started = false, _disposed = false;

  /// A broken listener listens again after [firstWait], doubling each
  /// time it breaks again soon after, up to [maxWait]; one that stayed up
  /// a while starts at [firstWait] again.
  static const firstWait = Duration(seconds: 10);
  static const maxWait = Duration(minutes: 5);
  var _wait = firstWait;
  DateTime? _brokeAt;

  /// Most saves in a minute.
  static const maxSaves = 12;
  final _saves = <DateTime>[];

  /// The version on the server, as last heard.
  int get version => _version;

  void start() {
    if (_started) return;
    _started = true;
    account.addListener(_changed);
    Away.notifier.addListener(_awayChanged);
    unawaited(_follow());
  }

  /// Signed in as someone else now (a linked device, a fresh start):
  /// follows that player's profile.
  Future<void> restart() async {
    _stop();
    await _follow();
  }

  void _stop() {
    unawaited(_sub?.cancel());
    _sub = null;
    _uid = null;
    _version = 0;
    _heard = null;
    _known = false;
    _soon?.cancel();
  }

  Future<void> _follow() async {
    if (_disposed || _sub != null) return;
    try {
      final uid = await party.signedIn();
      if (_disposed || _sub != null) return;
      _uid = uid;
      _sub = party.backend
          .watch('profiles/$uid')
          .listen(
            _heardDoc,
            onError: (Object _) {
              // The listener broke: ask, and listen again in a moment.
              unawaited(_sub?.cancel());
              _sub = null;
              _retry?.cancel();
              // Longer each time it breaks again soon after (10 s, 20 s…
              // 5 min), so a listener that can't stay up doesn't fetch
              // every 10 s all day.
              final broke = _brokeAt, now = DateTime.now();
              _brokeAt = now;
              _wait = broke == null || now.difference(broke) > maxWait * 2
                  ? firstWait
                  : (_wait * 2 > maxWait ? maxWait : _wait * 2);
              _retry = Timer(_wait, () => unawaited(_follow()));
              unawaited(_fetch());
            },
          );
    } on Object catch (e) {
      // Offline: tried again when the app comes back to the front.
      debugPrint('Profile: not following yet ($e)');
    }
  }

  void _heardDoc(Doc? d) {
    if (_disposed) return;
    if (d == null) {
      // Nothing on the server yet: this device's account goes up.
      if (!_known) {
        _known = true;
        _later(now: true);
      }
      return;
    }
    _known = true;
    _take(d);
  }

  /// The server's profile [d]: merged into the account; saved back if this
  /// device had something it didn't.
  void _take(Doc d) {
    final version = d['version'] as int? ?? 0;
    if (version < _version) return;
    _version = version;
    final data = _decode(d['data']);
    if (data == null) {
      _later(now: true);
      return;
    }
    _heard = data;
    final merged = ProfileMerge.merge(account.profile(), data);
    _applying = true;
    try {
      account.applyProfile(merged);
    } finally {
      _applying = false;
    }
    // Saved back if this device has something the server hasn't (as the
    // account keeps it: that's what a save sends).
    if (!ProfileMerge.same(account.profile(), data)) _later();
  }

  static Map<String, Object?>? _decode(Object? text) {
    if (text is! String) return null;
    try {
      final j = jsonDecode(text);
      return j is Map ? j.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  /// Asks the referee for the profile (a broken listener, a stale save).
  Future<void> _fetch() async {
    try {
      final d = await party.backend.call('/v1/profile/get');
      _known = true;
      if ((d['version'] as int? ?? 0) == 0) {
        _later(now: true);
      } else {
        _take(d);
      }
    } on Object {
      // Offline: later.
    }
  }

  void _changed() {
    if (_applying || !_known || _disposed) return;
    _later();
  }

  void _later({bool now = false}) {
    if (_disposed) return;
    _soon?.cancel();
    _soon = Timer(now ? Duration.zero : settle, () => unawaited(save()));
  }

  void _awayChanged() {
    if (Away.now) {
      // Going to the background: save now (the app may not get another
      // chance).
      unawaited(save());
    } else if (_sub == null) {
      _retry?.cancel();
      _brokeAt = null;
      unawaited(_follow());
    }
  }

  /// Saves this account's synced part if the server doesn't have it yet.
  Future<void> save() async {
    if (_disposed) return;
    if (_saving) {
      _again = true;
      return;
    }
    _soon?.cancel();
    if (_uid == null || !_known) return;
    // A safety net: never more than [maxSaves] a minute (two devices that
    // somehow disagree must not write all day).
    final now = DateTime.now();
    _saves.removeWhere((t) => now.difference(t) > const Duration(minutes: 1));
    if (_saves.length >= maxSaves) {
      _soon = Timer(const Duration(minutes: 1), () => unawaited(save()));
      return;
    }
    _saving = true;
    try {
      for (var i = 0; i < 3 && !_disposed; i++) {
        final mine = account.profile();
        if (_heard case final heard? when ProfileMerge.same(mine, heard)) return;
        final uid = _uid;
        try {
          _saves.add(now);
          final r = await party.backend.call('/v1/profile', {'data': jsonEncode(mine), 'version': _version});
          if (uid != _uid) return;
          _version = r['version'] as int? ?? _version + 1;
          _heard = mine;
          return;
        } on OnlineError catch (e) {
          // Another device saved first: merge with theirs and go again.
          if (e.status != 409) rethrow;
          final now = await party.backend.call('/v1/profile/get');
          if (uid != _uid) return;
          _version = 0;
          _take(now);
        }
      }
    } on Object catch (e) {
      // Offline: the next change, or the next time the app goes away.
      debugPrint('Profile save failed: $e');
    } finally {
      _saving = false;
      if (_again && !_disposed) {
        _again = false;
        unawaited(save());
      }
    }
  }

  void dispose() {
    _disposed = true;
    _stop();
    _retry?.cancel();
    account.removeListener(_changed);
    Away.notifier.removeListener(_awayChanged);
  }
}
