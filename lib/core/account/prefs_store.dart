import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../session/away.dart';
import '../web/web_page.dart';
import 'account.dart';

/// Keeps the account in shared preferences on the phone. A burst of
/// changes (a volume slider dragged, a game's end paying out) is written
/// once, a moment after the last; going to the background writes at once.
class PrefsStore implements AccountStore {
  PrefsStore(this._prefs, {this.settle = const Duration(milliseconds: 250)}) {
    Away.notifier.addListener(_awayChanged);
  }

  static const _key = 'duel.account';
  final SharedPreferences _prefs;

  /// How long after the last change the account is written.
  final Duration settle;

  String? _pending;
  Timer? _soon;

  @override
  String? load() => _pending ?? _prefs.getString(_key);

  @override
  void save(String json) {
    _pending = json;
    if (Away.now) return flush();
    _soon?.cancel();
    _soon = Timer(settle, flush);
  }

  /// Writes a change still waiting, now.
  void flush() {
    _soon?.cancel();
    _soon = null;
    final json = _pending;
    _pending = null;
    // Duel is open in a newer tab of this browser: that one saves.
    if (WebPage.elsewhere.value) return;
    if (json != null) unawaited(_prefs.setString(_key, json));
  }

  void _awayChanged() {
    if (Away.now) flush();
  }
}
