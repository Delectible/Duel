import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/online/party.dart';
import '../../core/session/away.dart';

/// The moderator's calls to the referee (`POST /v1/mod/<what>`); tests
/// answer with a fake.
abstract interface class ModApi {
  Future<Doc> call(String what, [Doc body = const {}]);
}

/// [ModApi] through the party's backend (signed in as this player).
class RefereeModApi implements ModApi {
  RefereeModApi(this.party);

  final PartyService party;

  @override
  Future<Doc> call(String what, [Doc body = const {}]) async {
    await party.signedIn().timeout(const Duration(seconds: 15));
    return party.backend.call('/v1/mod/$what', body);
  }
}

/// The dashboard's tabs.
enum ModTab {
  usage('Usage'),
  server('Server'),
  live('Live'),
  players('Players'),
  tables('Tables'),
  admin('Admin');

  const ModTab(this.label);
  final String label;
}

/// What the dashboard shows: each tab's last answer, fetched when the tab
/// opens, on pull-to-refresh and every [every] while the screen is open
/// (only the tab showing, and never while the app is in the background).
class ModController extends ChangeNotifier {
  ModController(this.api, {this.every = const Duration(seconds: 30)});

  final ModApi api;
  final Duration every;

  ModTab _tab = ModTab.usage;
  ModTab get tab => _tab;
  set tab(ModTab t) {
    if (t == _tab) return;
    _tab = t;
    notifyListeners();
    if (!data.containsKey(t)) unawaited(refresh(t));
  }

  final data = <ModTab, Doc>{};
  final errors = <ModTab, String>{};
  final loading = <ModTab>{};

  /// The referee said this player isn't a moderator (any more).
  var refused = false;

  /// Players: the search and the pages so far.
  String query = '';
  final players = <Doc>[];
  Object? nextPlayers;

  /// Tables: what counts as lingering.
  int hours = 6;

  /// The log so far (pages of 50).
  final log = <Doc>[];
  Object? nextLog;

  Timer? _timer;
  var _disposed = false;

  void start() {
    unawaited(refresh());
    _timer = Timer.periodic(every, (_) {
      if (!Away.now) unawaited(refresh());
    });
  }

  Doc _bodyFor(ModTab t) => switch (t) {
    ModTab.players => {if (query.isNotEmpty) 'q': query},
    ModTab.tables => {'hours': hours},
    _ => const {},
  };

  Future<void> refresh([ModTab? which]) async {
    final t = which ?? _tab;
    if (loading.contains(t)) return;
    loading.add(t);
    _notify();
    try {
      final d = await api.call(t.name, _bodyFor(t));
      data[t] = d;
      errors.remove(t);
      if (t == ModTab.players) {
        players
          ..clear()
          ..addAll(_docs(d['players']));
        nextPlayers = d['next'];
      }
      if (t == ModTab.admin) {
        log
          ..clear()
          ..addAll(_docs(d['log']));
        nextLog = d['next'];
      }
    } on Object catch (e) {
      errors[t] = '$e';
      if ('$e' == 'Moderators only') refused = true;
    } finally {
      loading.remove(t);
      _notify();
    }
  }

  static List<Doc> _docs(Object? list) => [
    for (final x in (list as List?) ?? const []) (x as Map).cast<String, Object?>(),
  ];

  /// The next 50 players (or log entries).
  Future<void> more(ModTab t) async {
    final after = t == ModTab.players ? nextPlayers : nextLog;
    if (after == null || loading.contains(t)) return;
    loading.add(t);
    _notify();
    try {
      final d = await api.call(t.name, {..._bodyFor(t), 'after': after});
      if (t == ModTab.players) {
        players.addAll(_docs(d['players']));
        nextPlayers = d['next'];
      } else {
        log.addAll(_docs(d['log']));
        nextLog = d['next'];
      }
    } on Object catch (e) {
      errors[t] = '$e';
    } finally {
      loading.remove(t);
      _notify();
    }
  }

  void search(String q) {
    query = q.trim();
    unawaited(refresh(ModTab.players));
  }

  void lingerHours(int h) {
    hours = h;
    unawaited(refresh(ModTab.tables));
  }

  /// One player's details.
  Future<Doc> player(String uid) => api.call('player', {'uid': uid});

  /// Does [body] (an action); then the tab showing is fetched again.
  /// Returns the referee's answer; throws its refusal.
  Future<Doc> act(Doc body) async {
    final r = await api.call('action', body);
    unawaited(refresh());
    return r;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
