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

/// The dashboard's tabs, most used first. Each is a `/v1/mod/<name>` call.
enum ModTab {
  overview('Overview'),
  numbers('Launch'),
  reports('Reports'),
  parties('Parties'),
  players('Players'),
  tables('Tables'),
  log('Log'),
  usage('Usage'),
  admin('Admin');

  const ModTab(this.label);
  final String label;
}

/// Whether there seems to be a person behind a player, as the referee
/// judges it (`who`, with its reasons in `signs`).
enum WhoIs {
  real('Players'),
  fresh('New'),
  bot('Likely a bot');

  const WhoIs(this.label);
  final String label;

  static WhoIs? of(Doc player) => values.where((w) => w.name == player['who']).firstOrNull;

  /// The reasons in words: "came back another day, has friends".
  static String why(Doc player) => [
    for (final s in (player['signs'] as List?) ?? const [])
      switch (s) {
        'back' => 'came back another day',
        'pips' => 'earned pips',
        'friends' => 'has friends',
        'party' => 'was in a party with someone',
        'game' => 'finished a party game',
        'device' => 'plays like a person (their device says ${player['human']}%)',
        'backup' => 'backed up',
        'devices' => 'has two devices',
        _ => '$s',
      },
  ].join(', ');
}

/// What the dashboard shows: each tab's last answer, fetched when the tab
/// opens, on pull-to-refresh and every [every] while the screen is open
/// (only the tab showing, and never while the app is in the background).
class ModController extends ChangeNotifier {
  ModController(this.api, {this.every = const Duration(seconds: 30)});

  final ModApi api;
  final Duration every;

  ModTab _tab = ModTab.overview;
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

  /// Players: the search and the pages so far; with a search, the
  /// parties it found too (by code or id).
  String query = '';
  final players = <Doc>[];

  /// Players: only these ([WhoIs]), on this kind of device (null: any), and
  /// how many players were looked through to find them.
  WhoIs? who;
  String? platform;
  int? looked;
  final foundParties = <Doc>[];
  Object? nextPlayers;

  /// Asked for from anywhere on the desk (the search button): the Players
  /// tab takes the keyboard when it next shows.
  var wantSearch = false;

  /// Reports waiting, as the overview or the reports tab last said.
  int get openReports =>
      (data[ModTab.reports]?['open'] ?? data[ModTab.overview]?['reportsOpen']) as int? ?? 0;

  /// When each tab's answer arrived here (this device's clock).
  final fetched = <ModTab, DateTime>{};

  /// Parties: what counts as lingering (idle).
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
    ModTab.players => {
      if (query.isNotEmpty) 'q': query else ...{'who': ?who?.name, 'platform': ?platform},
    },
    // The log has its own tab.
    ModTab.admin => {'lean': true},
    ModTab.parties => {'hours': hours},
    // Lean: the parties and games have their own tab now.
    ModTab.tables => {'hours': hours, 'lean': true},
    _ => const {},
  };

  Future<void> refresh([ModTab? which]) async {
    final t = which ?? _tab;
    if (loading.contains(t)) return;
    loading.add(t);
    _notify();
    var again = false;
    try {
      // A search also finds parties (by code or id).
      final asked = _playersAsked;
      final d = await api.call(t == ModTab.players && query.isNotEmpty ? 'search' : t.name, _bodyFor(t));
      // Searched or filtered again meanwhile: this isn't what's wanted.
      if (t == ModTab.players && asked != _playersAsked) {
        again = true;
        return;
      }
      data[t] = d;
      fetched[t] = DateTime.now();
      errors.remove(t);
      if (t == ModTab.players) {
        players
          ..clear()
          ..addAll(_docs(d['players']));
        foundParties
          ..clear()
          ..addAll(_docs(d['parties']));
        nextPlayers = d['next'];
        looked = d['looked'] as int?;
      }
      if (t == ModTab.log) {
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
    if (again && !_disposed) await refresh(t);
  }

  /// What the Players tab is asked for: a search, or filters.
  (String, WhoIs?, String?) get _playersAsked => (query, who, platform);

  static List<Doc> _docs(Object? list) => [
    for (final x in (list as List?) ?? const []) (x as Map).cast<String, Object?>(),
  ];

  /// The next 50 players (or log entries).
  Future<void> more(ModTab t) async {
    assert(t == ModTab.players || t == ModTab.log);
    final after = t == ModTab.players ? nextPlayers : nextLog;
    if (after == null || loading.contains(t)) return;
    loading.add(t);
    _notify();
    try {
      final asked = _playersAsked;
      final d = await api.call(t.name, {..._bodyFor(t), 'after': after});
      if (t == ModTab.players && asked != _playersAsked) return;
      if (t == ModTab.players) {
        players.addAll(_docs(d['players']));
        nextPlayers = d['next'];
        if (d['looked'] case final int n) looked = (looked ?? 0) + n;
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

  /// Shows only [who] on [platform] (null: any).
  void filterPlayers({required WhoIs? who, required String? platform}) {
    this.who = who;
    this.platform = platform;
    players.clear();
    nextPlayers = looked = null;
    unawaited(refresh(ModTab.players));
  }

  void search(String q) {
    query = q.trim();
    unawaited(refresh(ModTab.players));
  }

  void lingerHours(int h) {
    hours = h;
    unawaited(refresh(ModTab.parties));
  }

  /// One player's details.
  Future<Doc> player(String uid) => api.call('player', {'uid': uid});

  /// What [name] would show as, and why.
  Future<Doc> tryName(String name) => api.call('names', {'test': name});

  /// Does [body] (an action); then the tab showing is fetched again (and
  /// the overview, whose attention line and counts it may have changed).
  /// Returns the referee's answer; throws its refusal.
  Future<Doc> act(Doc body) async {
    final r = await api.call('action', body);
    unawaited(refresh());
    if (_tab != ModTab.overview && data.containsKey(ModTab.overview)) unawaited(refresh(ModTab.overview));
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
